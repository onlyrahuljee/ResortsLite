# ResortsLite — Deployment Guide

ResortsLite is a **Java 8 / Spring Boot 2.7.18** resort-booking application,
built with **Maven**, packaged as a runnable Spring Boot JAR, with an H2
in-memory database (no external database service), deployed on
**AWS EKS** with kubectl.

---

## Table of Contents

1. [Prerequisites and System Requirements](#1-prerequisites-and-system-requirements)
2. [Local Setup with Docker Compose](#2-local-setup-with-docker-compose)
3. [Building and Pushing the Image](#3-building-and-pushing-the-image)
4. [AWS EKS Cluster Setup](#4-aws-eks-cluster-setup)
5. [Kubernetes Deployment](#5-kubernetes-deployment)
   - [Manifest Overview](#manifest-overview)
   - [Walkthrough](#walkthrough)
6. [Configuration Management](#6-configuration-management)
7. [Troubleshooting](#7-troubleshooting)
8. [Scaling and Management](#8-scaling-and-management)
9. [Security Considerations](#9-security-considerations)
10. [Java Notes](#10-java-notes)

---

## 1. Prerequisites and System Requirements

| Tool | Purpose | Minimum version |
|---|---|---|
| Java | Build and (locally) run the application | JDK 8 |
| Maven | Build (do **not** use the wrapper — use `mvn`) | 3.6+ |
| Docker | Build and run the container image | 20.10+ |
| AWS CLI | ECR login, repository creation, kubeconfig | 2.x |
| kubectl | Apply manifests, roll out, and manage deployments | 1.27+ |
| eksctl | Creating the EKS cluster (or use the AWS Console) | 0.100+ |

### AWS credentials / IAM permissions

The AWS CLI must be authenticated with an identity allowed to:

- **ECR**: `ecr:GetAuthorizationToken`, `ecr:CreateRepository`,
  `ecr:DescribeRepositories`, `ecr:GetLifecyclePolicy` / push access for the
  repository (`ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`,
  `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`,
  `ecr:PutImage`),
- **EKS**: `eks:DescribeCluster`, `eks:ListClusters`,
  `eks:UpdateKubeconfig` (via `aws eks update-kubeconfig`),
- **IAM**: `iam:GetUser` (used by `aws eks update-kubeconfig`).

During the deployment scripts you will be prompted for the AWS region and the
EKS cluster name; the AWS CLI uses the default credential chain (environment
variables, `AWS_PROFILE`, IAM role, etc.).

System requirements for the cluster: an EKS-managed node group with at least
2 nodes (or one node group sized so 2 pod replicas + one node can coexist),
the **AWS Load Balancer Controller** running in the cluster (it provisions the
ALB backing the Ingress), and a public subnet / route53 record if you want a
real host name.

## 2. Local Setup with Docker Compose

The compose file runs exactly one service: the application. The external
services named in the application's configuration (payment, inventory and
notification endpoints) are not containerised here — they are reached through
environment variables.

```bash
# build the image first (or let compose pull it)
./scripts/build-push.sh   # choose option 2 (Docker Hub), or skip the push

# required environment for the shell that runs compose (none are set by default)
export REPORT_BASE_PATH=/app/reports/
export BACKUP_PATH=/app/backups/nightly/

docker compose up --build
```

The application listens on **port 8080** (see `application.properties`,
`server.port=8080`). Reports and backups are written under `REPORT_BASE_PATH`
and `BACKUP_PATH`, which are mounted as named volumes (`app-reports`,
`app-backups`).

Health check: `GET /actuator/health` (Spring Boot Actuator). It is served on
the same port as the application.

## 3. Building and Pushing the Image

Two scripts are provided, one per platform:

- `scripts/build-push.sh` — Linux / macOS.
- `scripts/build-push.bat` — Windows.

Both run from the repository root and never change directory. They:

1. Ask for the registry: **1) AWS ECR** (the target platform) or **2) Docker Hub**.
2. Ask only for the chosen registry's details (region, repository name and
   registry URL for ECR; username, password/token and repository name for
   Docker Hub).
3. Ask for the image tag (`IMAGE_TAG`), then build
   `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`
4. Log in and push.

Required environment (do not commit credentials):

```bash
# AWS CLI signed in and AWS_REGION exported
export AWS_REGION=us-east-1
export ECR_REPO=resortslite
export REGISTRY_URL=<account>.dkr.ecr.us-east-1.amazonaws.com
```

For AWS ECR, the script logs in with:

```bash
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY_URL
```

and creates the repository when it is missing:

```bash
aws ecr describe-repositories --repository-names $ECR_REPO --region $AWS_REGION >/dev/null 2>&1 \
  || aws ecr create-repository --repository-name $ECR_REPO --region $AWS_REGION
```

The image tag is sanitised (lowercased, non-`[a-z0-9._-]` characters collapsed
to `-`, leading/trailing non-`[a-z0-9_]` removed); an empty tag becomes
`latest`. `.sh` names (`resortslite`, `resortslite:latest`) follow the same
sanitization as the project name.

## 4. AWS EKS Cluster Setup

### Create the cluster

With `eksctl` (or the console):

```bash
export AWS_REGION=us-east-1
export CLUSTER_NAME=resortslite-eks

eksctl create cluster --name $CLUSTER_NAME --region $AWS_REGION \
  --version 1.29 --nodegroup-name standard-workers --nodes 2 \
  --node-type t3.large --managed
```

Install the **AWS Load Balancer Controller** (required for the Ingress to
provision an internet-facing ALB):

```bash
# see the official docs for the exact manifest; simplified:
helm repo add eks https://aws.github.io/eks-charts
helm repo update
helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system --set clusterName=$CLUSTER_NAME
```

### Configure kubectl

```bash
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME
kubectl cluster-info    # should print the cluster endpoint
```

## 5. Kubernetes Deployment

### Manifest overview

| File | Kind | Purpose |
|---|---|---|
| `kubernetes/namespace.yaml` | `Namespace` | Dedicated namespace `resortslite` with the label `name: resortslite`. |
| `kubernetes/deployment.yaml` | `Deployment` | 2 replicas of the `resortslite` container behind a `matchLabels: app=resortslite` selector. Placeholders: `{{IMAGE_URI}}`, `{{REPORT_BASE_PATH}}`, `{{BACKUP_PATH}}`, `{{PAYMENT_ENDPOINT}}`, `{{INVENTORY_ENDPOINT}}`, `{{NOTIFICATION_ENDPOINT}}`. |
| `kubernetes/service.yaml` | `Service` | `ClusterIP` named `resortslite-service`, port 80 → container port 8080, selector `app: resortslite`. |
| `kubernetes/ingress.yaml` | `Ingress` | `resortslite-ingress` with the AWS Load Balancer Controller annotations (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`), host `resortslite.example.com` → port 80. |

### Walkthrough

Run:

```bash
./scripts/deploy-image.sh        # Linux / macOS
./scripts/deploy-image.bat       # Windows
```

The script:

1. Asks for the AWS region and EKS cluster name, then configures kubectl
   with `aws eks update-kubeconfig --region <region> --name <cluster>`.
2. Verifies access with `kubectl cluster-info` (errors out otherwise).
3. Asks for the image URI (full path with image registry and tag) and for
   each environment variable the application needs. Environment variables can
   be left empty to fall back to the application's container defaults.
4. Replaces `{{IMAGE_URI}}` and every `{{VARIABLE}}` placeholder in the
   manifests (via `sed -i.bak` with a pipe delimiter; `.bak` copies are
   removed).
5. Applies `kubernetes/namespace.yaml`, then `kubernetes/deployment.yaml`,
   `kubernetes/service.yaml`, then `kubernetes/ingress.yaml` (in that order).
6. Waits with `kubectl rollout status deployment/resortslite -n resortslite`.
7. Prints `kubectl get pods,svc,ingress -n resortslite` and the application
   URL parsed from the ingress's load balancer address.
8. Prints rollback instructions on failure:
   `kubectl rollout undo deployment/resortslite -n resortslite`.

No credentials are injected: the tracked configuration files contain no
credential values, so the deployment uses the application's in-memory H2
datasource with empty credentials and no Secret is created. If the
application ever gains a credential-backed environment variable, the
deployment scripts and the manifests extend the same pattern: the script
asks for the credential value (without echoing it where the shell can) and
creates `resortslite-secrets`, with one key per credential, referenced from
the container by `valueFrom.secretKeyRef`.

## 6. Configuration Management

| Variable | Reads as | Source | Purpose |
|---|---|---|---|
| `REPORT_BASE_PATH` | `System.getenv("REPORT_BASE_PATH")` | ConfigMap / env var | Where reports are written (`/app/reports/` default). |
| `BACKUP_PATH` | `System.getenv("BACKUP_PATH")` | ConfigMap / env var | Where backups are written (`/app/backups/nightly/` default). |
| `APP_PAYMENT_ENDPOINT` | `app.payment.endpoint` | env var (Spring relaxed binding) | Payment service endpoint, `application.properties`. |
| `APP_INVENTORY_ENDPOINT` | `app.inventory.endpoint` | env var (Spring relaxed binding) | Inventory service endpoint, `application.properties`. |
| `APP_NOTIFICATION_ENDPOINT` | `app.notification.endpoint` | env var (Spring relaxed binding) | Notification service endpoint, `application.properties`. |
| `server.port` | `server.port` | `application.properties` | HTTP port (default 8080 — no env override; the manifests map port 8080). |
| `SPRING_PROFILES_ACTIVE` | `spring.profiles.active` | image env | Set to `prod` in the image. |

The paths (`REPORT_BASE_PATH`, `BACKUP_PATH`) are what the application
reads at run time and are injected as environment variables in the Pod spec
(a ConfigMap is the usual container-side source). The
`APP_*` values are the endpoints the application's configuration names; the
default paths are container-safe fallbacks baked into the code.

The deployment scripts prompt for each of the five variables (press Enter to
skip). A skipped variable removes its `env` entry from the manifest so the
application falls back to its own container defaults; a provided variable is
substituted into the manifest. Credentials never appear in the file — no
credential is currently required, and no plain credential value is present
in any tracked configuration file (the H2 datasource password is empty and
the username is the in-memory default `sa`).

## 7. Troubleshooting

**Pods stuck in `Pending`**
Check `kubectl get pods -n resortslite -o wide` and
`kubectl describe pod <pod> -n resortslite` for scheduling or image pull
errors. Common causes:

- Image pull failure — verify the image URI (and that ECR is reachable from
  the node via the in-cluster IAM or workload identity setup).

**Pods crash-looping / failing probes**
`kubectl logs <pod> -n resortslite`. The liveness/readiness probes hit
`/actuator/health` on port 8080. The health endpoint needs the application
to boot, so a failing datasource will make `/actuator/health` report
`DOWN` — in this app the datasource is in-memory H2, so a failing probe
almost always indicates a start-up exception, not connectivity.

**Service / ingress issues**
- `kubectl get svc resortslite-service -n resortslite` — port 80, selector
  `app=resortslite`. Check that at least one pod has label `app=resortslite`.
- `kubectl get ingress resortslite-ingress -n resortslite` — a host that
  resolves through the ALB or no `HOST` is pending in the ingress status.
  Verify the AWS Load Balancer Controller is running and that ingress
  class `alb` is registered (`kubectl get ingressclass`).
- `kubectl describe ingress resortslite-ingress -n resortslite` — look for
  ingress controller events and the ALB hostname.

**Rollback**

```bash
kubectl rollout undo deployment/resortslite -n resortslite
```

## 8. Scaling and Management

**Horizontal Pod Autoscaler (HPA)** — scale replicas by CPU:

```bash
kubectl autoscale deployment resortslite -n resortslite --min=2 --max=6 --cpu-percent=50
```

**Rolling updates** — `kubectl rollout status deployment/resortslite -n resortslite`
after any change; the Deployment uses the default rolling update strategy.

**Rollback** — `kubectl rollout undo deployment/resortslite -n resortslite`
(the deploy script prints this on failure).

**Redeploy** — re-run `./scripts/deploy-image.sh` and enter the new image URI;
the manifests are re-applied and the rollout proceeds.

## 9. Security Considerations

- The image runs as a non-root user (`app`) and the application jar is the
  only file the application owns.
- Probes and the ingress use HTTP inside the cluster; terminate TLS at the
  ALB/ingress (the `internet-facing` ALB in front of the Ingress is expected
  to terminate TLS) and add an HTTPS listener/certificate on the ALB for
  production.
- No credentials are present in any tracked configuration file; the H2
  in-memory datasource uses the well-known default `sa` with an empty
  password. The application still ships hardcoded database credentials inside
  Java source code (not in any configuration file) — this is a known issue
  and a follow-up remediation, since fixing it is outside this containerisation
  task. Do **not** paste those values into manifests, scripts, comments or
  docs; the external fix is environment variables / a secrets store.
- Container image tags pinned to a release (`v1.0.0` instead of `latest`)
  prevent accidental re-deploys of a different build.
- The application binds port 8080; do not expose it outside the cluster
  except through the ALB ingress.

## 10. Java Notes

**JVM settings** — the image sets:

```
JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"
```

With the deployment's memory limit of `1Gi`, `-Xmx512m` plus
`MaxRAMPercentage=75.0` (heap ≤ 75% of the container limit) gives the
application headroom for native memory. Tune `-Xmx` down or up to fit your
node pool: the `512Mi` request and `1Gi` limit were chosen for the default
Java 8 heap-friendly profile; Java 8 does not natively obey container limits
before 8u191, so the `UseContainerSupport` flag is mandatory.

**Spring profiles** — the image sets `SPRING_PROFILES_ACTIVE=prod`. The
application has no profile-specific configuration file; `prod` is the
intended default profile name and is inert.

**Health endpoint** — `/actuator/health` (Spring Boot Actuator), exposed over
HTTP on the application port. The platform's liveness/readiness probes use it.
It answers from start-up for as long as the process runs and includes the
in-memory H2 datasource health (`db` indicator) and the disk space indicator.
`/actuator/health` is the only actuator endpoint exposed by defaults; do not
expose more (e.g., `/actuator/env`) without a reason, since those can leak
configuration values.

**Graceful start-up / shutdown** — the container's entrypoint is
`exec java $JAVA_OPTS -jar /app/app.jar` so the JVM is PID 1 and receives
SIGTERM. Spring Boot handles container-orchestrator signals through
`spring.lifecycle.timeout-per-shutdown-phase` (default 30 s); do not add
`-Dspring.lifecycle.timeout-per-shutdown-phase` unless you need a different
shutdown grace period.
