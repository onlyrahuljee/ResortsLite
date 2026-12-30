# ResortsLite — Deployment Guide (AWS EKS)

This document covers building, pushing and deploying the **ResortsLite** Spring Boot
application (Java 8, Maven, Spring Boot 2.7.x) to an Amazon **EKS** cluster, together with
local development via Docker Compose.

---

## Table of contents

- [Prerequisites and system requirements](#prerequisites-and-system-requirements)
- [Local setup with Docker Compose](#local-setup-with-docker-compose)
- [Building and pushing the image](#building-and-pushing-the-image)
- [AWS EKS cluster setup and kubectl configuration](#aws-eks-cluster-setup-and-kubectl-configuration)
- [Kubernetes deployment walkthrough](#kubernetes-deployment-walkthrough)
- [Configuration management and environment variables](#configuration-management-and-environment-variables)
- [Security considerations and best practices](#security-considerations-and-best-practices)
- [Troubleshooting](#troubleshooting)
- [Scaling and management](#scaling-and-management)
- [Java notes](#java-notes)

---

## Prerequisites and system requirements

**Required tooling**

- **Docker** (or Docker Desktop) — for building and pushing the image.
- **AWS CLI** — configured with credentials that can reach the ECR repository and the EKS cluster (`aws configure` or an IAM role + profile). See [AWS EKS cluster setup](#aws-eks-cluster-setup-and-kubectl-configuration) for the IAM permissions.
- **kubectl** — configured to reach the target cluster (the deploy script performs the configuration for you).
- **eksctl** (or **AWS Management Console**) — for creating the EKS cluster.
- **AWS Account** — billing enabled; permissions to create ECR repositories and EKS clusters.

**Required permissions (IAM)**

- `ecr:CreateRepository`, `ecr:DescribeRepositories`, `ecr:GetAuthorizationToken`, `ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage` — for build-push.
- `eks:DescribeCluster`, `eks:DescribeUpdate`, `eks:UpdateKubeconfig`, `eks:ListNodeGroups` — for kubectl access to the cluster.
- `sts:GetCallerIdentity` — for identity checks.
- For the application pods: a Kubernetes ServiceAccount with an IAM role (IRSA) if the app is extended — not needed for the current deployment.

**System requirements**

- A Linux/macOS workstation with ~2 GB of free disk space for the image build.
- A running EKS cluster with at least 2 nodes (the default deployment runs 2 replicas).
- The **AWS Load Balancer Controller** installed in the cluster and an internet-facing subnet reachable from the cluster (for the ingress).

---

## Local setup with Docker Compose

The `docker-compose.yml` in the repository root defines **exactly one service** — the
`resortslite` application container — and starts it with the ports and environment variables
it needs.

```bash
# Export the required values (only the credential is mandatory)
export REDIS_PASSWORD="your-redis-auth-token"

# Build and start
docker compose up --build
```

The application is then available on `http://localhost:8080` (health check: `http://localhost:8080/actuator/health`).

**Environment variables used by the compose stack**

| Variable | Default | Required | Purpose |
|---|---|---|---|
| `REDIS_HOST` | `localhost` | no | Redis host for the session store |
| `REDIS_PORT` | `6379` | no | Redis port |
| `REDIS_PASSWORD` | — | **yes** | Redis AUTH token (taken from the shell env, never written to the file) |
| `SERVER_PORT` | `8080` | no | Port shown in the application's own responses |
| `REPORT_PATH` | `/app/reports/` | no | Where reports are written (volume-mounted) |
| `BACKUP_PATH` | `/app/backups/` | no | Where backups are written (volume-mounted) |
| `PAYMENT_API` | `http://localhost:9090/payments/charge` | no | Payment service endpoint |

The compose stack declares the reports and backups volumes; no database, Kafka, Redis or
other infrastructure service is included — every external service is reached through the
environment variables above.

> Note: the container image and compose file are for the **application** only. The session
> store backing (Redis) is expected to be provided separately.

---

## Building and pushing the image

### `scripts/build-push.sh` (Linux / macOS)

```bash
./scripts/build-push.sh
```

The script:

1. Asks for the registry — `1) AWS ECR` (the EKS target platform) or `2) Docker Hub`.
2. Asks for only the chosen one's details: AWS region, repository name and registry URL for ECR; username/password for Docker Hub.
3. Asks for the image tag (default: `latest`).
4. Builds the image with `docker build -f Dockerfile -t <registry>/<repo>:<tag> .` (build context: repository root).
5. Logs in and pushes:
   - **ECR**: `aws ecr get-login-password --region <region> | docker login --username AWS --password-stdin <registry-url>`, then creates the repository when it is missing.
   - **Docker Hub**: `echo <password> | docker login --username <username> --password-stdin`.

### `scripts/build-push.bat` (Windows)

```bat
scripts\build-push.bat
```

Same flow, with Windows-native syntax (`set /p` prompts, `!VAR!` inside `if` blocks, `!ERRORLEVEL!` error checks, tag sanitized via PowerShell, `docker push` error handling).

**Requirements**: Docker, and for ECR the AWS CLI with the permissions listed above.

---

## AWS EKS cluster setup and kubectl configuration

### Creating the cluster

```bash
# Create an EKS cluster with eksctl (example)
export CLUSTER_NAME=resortslite-cluster
export AWS_REGION=us-east-1

exsctl create cluster \
  --name "$CLUSTER_NAME" \
  --region "$AWS_REGION" \
  --nodegroup-name ng-1 \
  --node-type t3.medium \
  --nodes 2 \
  --nodes-min 2 \
  --nodes-max 4 \
  --managed \
  --with-oidc \
  --alb-ingress-access
```

**Cluster requirements**

- A Kubernetes version compatible with the app (1.28+).
- At least two nodes — the default manifest ships with `replicas: 2`.
- An internet-facing load balancer provisioner: the **AWS Load Balancer Controller**
  installed with permissions to create ALBs and subnets (the ingress annotations target it).
- OIDC provider support if IRSA is used for any extension of the app (not required for the
  current manifests, which use session-store environment variables instead).

### Configuring kubectl

```bash
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME
kubectl cluster-info   # verifies connectivity (the deploy script also checks this)
```

### Installing the AWS Load Balancer Controller

The ingress (`kubernetes/ingress.yaml`) depends on the AWS Load Balancer Controller.
Install it with:

```bash
# Create the controller service account and IAM policy (see the AWS documentation)
kubectl apply -k "github.com/aws/eks-charts/stable/aws-load-balancer-controller/crds?ref=stable"
# then install the controller with the official Helm chart or the AWS documentation's
# kubectl manifest — see the README of the AWS Load Balancer Controller for the exact
# commands for your environment.
```

(or use the official Helm chart — the README of the AWS Load Balancer Controller has the
exact commands for your environment).

---

## Kubernetes deployment walkthrough

### Steps

1. **Build and push** the image (see above).
2. **Deploy**:
   ```bash
   ./scripts/deploy-image.sh
   ```
   The script asks for: the AWS region and cluster name, the full image URI, each
   environment variable the application's configuration needs (with Enter to skip → uses
   the baked-in default), and the credentials (`REDIS_PASSWORD`) **without echoing them**.
3. The script:
   - configures kubectl for the cluster (`aws eks update-kubeconfig`),
   - verifies connectivity with `kubectl cluster-info`,
   - applies `kubernetes/namespace.yaml`,
   - creates the `resortslite-secrets` Secret (`REDIS_PASSWORD`),
   - substitutes the `{{...}}` placeholders in `kubernetes/deployment.yaml`,
   - applies the deployment, then the service, then the ingress (in that order),
   - waits with `kubectl rollout status`, and
   - prints `kubectl get pods,svc,ingress -n resortslite` and the application URL.

### Manifests

| File | Kind | Purpose |
|---|---|---|
| `kubernetes/namespace.yaml` | Namespace | `resortslite`, holds all the app resources |
| `kubernetes/deployment.yaml` | Deployment | `resortslite` in namespace `resortslite`; 2 replicas; container `resortslite` on port 8080; resources requests **250m CPU / 512Mi memory**, limits **500m CPU / 1Gi memory**; liveness/readiness probes on `/actuator/health`; `REDIS_PASSWORD` from the Secret |
| `kubernetes/service.yaml` | Service | `resortslite-service`; ClusterIP; port **80** → container port **8080** |
| `kubernetes/ingress.yaml` | Ingress | `resortslite-ingress`; host `resortslite.example.com` → `resortslite-service:80`; annotated for the AWS Load Balancer Controller (`alb`, internet-facing) |

### Troubleshooting / rollback

```bash
# Pod failure — describe, logs, and events
kubectl get pods -n resortslite
kubectl describe pod <pod-name> -n resortslite
kubectl logs <pod-name> -n resortslite

# Service problem — check selector and endpoints
kubectl get svc -n resortslite
kubectl describe svc resortslite-service -n resortslite

# Ingress problem — check the ALB target group and the ingress status
kubectl get ingress -n resortslite
kubectl describe ingress resortslite-ingress -n resortslite

# Rollback (any failure)
kubectl rollout undo deployment/resortslite -n resortslite
```

---

## Configuration management and environment variables

The application reads its configuration from environment variables (12-factor):

| Variable | Source | Purpose |
|---|---|---|
| `SERVER_PORT` | `System.getenv` | Port shown in the app's own responses (default `8080`) |
| `REPORT_PATH` | `System.getenv` | Report output directory (default `/app/reports/`) |
| `BACKUP_PATH` | `System.getenv` | Backup directory (default `/app/backups/`) |
| `PAYMENT_API` | `System.getenv` | Payment service endpoint |
| `REDIS_HOST` | `spring.data.redis.host` | Session store host |
| `REDIS_PORT` | `spring.data.redis.port` | Session store port |
| `REDIS_PASSWORD` | `spring.data.redis.password` | Session store AUTH token — **Secret only** |
| `SPRING_PROFILES_ACTIVE` | Spring Boot | Active profile (`prod`) |

**Secrets**: the `resortslite-secrets` Kubernetes Secret stores `REDIS_PASSWORD`. Deploy the
Secret once (the deploy script creates it) and it is referenced by `valueFrom.secretKeyRef`
in the Deployment — the password is never written into the image or manifests.

**No database**: the application uses an in-memory H2 database (by design, `jdbc:h2:mem:resortdb`).
No database credentials are stored. No database, Kafka, Redis or other infrastructure is
created by the deployment — every external service is reached through the environment
variables above; provide the Redis session store separately.

---

## Security considerations and best practices

- **Credentials**: never baked into the image, the Dockerfile, the manifests, or the docs.
  `REDIS_PASSWORD` lives in the Kubernetes Secret (`resortslite-secrets`) and is passed via
  `valueFrom.secretKeyRef`. The deploy script prompts for it with `read -s` (and it is
  stored in the Secret, never in the repository).
- **Non-root container**: the runtime stage runs as a dedicated `appuser` (no root); the
  container filesystem under `/app` is owned by that user.
- **Least privilege**: the application stores no persistent state except generated reports
  and backups (the volume-mounted `/app/reports` and `/app/backups`); keep those writable.
- **Health probes**: liveness/readiness probes hit `/actuator/health` — they check the
  application process, not the session store, so a slow Redis does not restart healthy pods.
  The Redis health indicator is disabled (`management.health.redis.enabled=false`); re-enable
  it in production once Redis is guaranteed to be provisioned.
- **HTTPS**: terminate TLS at the AWS Load Balancer (the internet-facing ingress); the app
  serves plain HTTP on port 8080 — internal services (payment API, inventory) must be
  provided with TLS in the target environment.
- **Images**: built with a non-writable, pinned toolchain; use a minimal runtime base
  (Amazon Corretto 8) with no package manager installed.

---

## Troubleshooting

**Pod crash-loops on startup**

```bash
kubectl logs <pod-name> -n resortslite --previous
kubectl describe pod <pod-name> -n resortslite
```
Common causes:
- The container starts but `/actuator/health` never becomes ready: the JVM is still
  warming up (allow 30–40 s) — check `livenessProbe.initialDelaySeconds`.
- Sessions failing: Redis is unreachable — verify `REDIS_HOST`/`REDIS_PORT`/`REDIS_PASSWORD`
  in the Secret and that the Redis instance accepts connections from the pod VPC.

**Service has no endpoints**

```bash
kubectl describe svc resortslite-service -n resortslite
kubectl get endpoints -n resortslite
```
Check the Service selector matches the pod labels (`app: resortslite`) and that the pods
are ready.

**Ingress returns 503 / no load balancer**

- Check the ingress controller: `kubectl get deployment -n kube-system | grep alb`.
- Check the ingress: `kubectl describe ingress resortslite-ingress -n resortslite` —
  the `ALB` target group must exist and the pods must be registered.

---

## Scaling and management

**Horizontal Pod Autoscaler (HPA)**

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: resortslite-hpa
  namespace: resortslite
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: resortslite
  minReplicas: 2
  maxReplicas: 6
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 60
```

**Rolling updates**

The Deployment uses the default rolling-update strategy. After pushing a new image tag:

```bash
kubectl set image deployment/resortslite resortslite=<new-image-uri> -n resortslite
kubectl rollout status deployment/resortslite -n resortslite
```

**Rollback**

```bash
kubectl rollout undo deployment/resortslite -n resortslite
kubectl rollout history deployment/resortslite -n resortslite
```

---

## Java notes

**JVM settings** — set in the Dockerfile via `JAVA_OPTS`:

```
-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0
```

- `-Xmx512m` / `-Xms256m`: a 512 MB heap budget that fits comfortably within the container
  memory limit (1 GiB) alongside the native heap and the JVM metaspace.
- `-XX:+UseContainerSupport` and `-XX:MaxRAMPercentage=75.0`: the JVM sees the
  container's memory limit, not the host's — so the heap track 75% of the **limit**.
- Tune to the recommended starting point for the workload: memory headroom grows with
  concurrency and load; raise `-Xmx` only if the pod is never restart-limited by memory.

**Spring Boot profiles** — `SPRING_PROFILES_ACTIVE=prod` is set in the image; the project
currently defines no profile-specific files (`application-dev.yml`, `application-prod.yml`),
so the `prod` profile has no effect today. Add a profile-specific properties file here
at deployment time if one is ever introduced.

**Actuator / health endpoints** — the application exposes:

- `GET /actuator/health` — the health endpoint the probes check (`livenessProbe` and
  `readinessProbe`). Exposed through the web on port 8080. Only `/actuator/health` is
  exposed (`management.endpoints.web.exposure.include=health`).

No other actuator endpoints are exposed. The Redis health indicator is disabled
(`management.health.redis.enabled=false`) so that a slow session store does not fail the
probe. Re-enable it when Redis is guaranteed to be provisioned.
