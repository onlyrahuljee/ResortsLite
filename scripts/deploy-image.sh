#!/bin/bash
set -e
set -o pipefail

PROJECT_NAME="resortslite"
NAMESPACE="resortslite"
SECRETS_NAME="${PROJECT_NAME}-secrets"
DEPLOY_FILE="kubernetes/deployment.yaml"

echo "======================================================"
echo "  ResortsLite - Deploy to AWS EKS"
echo "======================================================"

# 1. Cluster details and image URI
echo
echo "--- Cluster details ---"
read -p "AWS Region (e.g. us-east-1): " AWS_REGION
read -p "EKS Cluster name: " CLUSTER_NAME
read -p "Image URI (full path with registry and tag): " IMAGE_URI

# 2. Environment variables the application's configuration needs
echo
echo "--- Environment variables ---"
read -p "Enter value for REDIS_HOST (or press Enter to skip): " REDIS_HOST
read -p "Enter value for REDIS_PORT (or press Enter to skip): " REDIS_PORT
read -p "Enter value for PAYMENT_API (or press Enter to skip): " PAYMENT_API
read -p "Enter value for SERVER_PORT (or press Enter to skip): " SERVER_PORT
read -p "Enter value for REPORT_PATH (or press Enter to skip): " REPORT_PATH
read -p "Enter value for BACKUP_PATH (or press Enter to skip): " BACKUP_PATH

# 3. Credentials (never logged in, stored in the Kubernetes secret)
echo
echo "--- Credentials ---"
read -sp "Enter value for REDIS_PASSWORD: " REDIS_PASSWORD
echo
if [ -z "$REDIS_PASSWORD" ]; then
  echo "Error: REDIS_PASSWORD is required. Aborting."
  exit 1
fi

# Defaults for skipped non-credential variables
REDIS_HOST="${REDIS_HOST:-localhost}"
REDIS_PORT="${REDIS_PORT:-6379}"
PAYMENT_API="${PAYMENT_API:-http://localhost:9090/payments/charge}"
SERVER_PORT="${SERVER_PORT:-8080}"
REPORT_PATH="${REPORT_PATH:-/app/reports/}"
BACKUP_PATH="${BACKUP_PATH:-/app/backups/}"

# 4. Configure kubectl for the EKS cluster
echo
echo "Configuring kubectl for EKS cluster '${CLUSTER_NAME}' ..."
if ! aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"; then
  echo "Error: failed to configure kubectl for EKS cluster '${CLUSTER_NAME}'. Aborting."
  exit 1
fi

echo "Checking cluster connectivity ..."
if ! kubectl cluster-info; then
  echo "Error: could not reach the cluster. Aborting."
  exit 1
fi

# 5. Apply the namespace
echo "Applying namespace '${NAMESPACE}' ..."
if ! kubectl apply -f kubernetes/namespace.yaml; then
  echo "Error: failed to apply namespace. Aborting."
  exit 1
fi

# 6. Create the secret (before the deployment, after the namespace)
echo "Creating Kubernetes secret '${SECRETS_NAME}' ..."
kubectl create secret generic "$SECRETS_NAME" -n "$NAMESPACE" \
  --from-literal=REDIS_PASSWORD="$REDIS_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f - || {
    echo "Error: failed to create secret '${SECRETS_NAME}'. Aborting."
    exit 1
  }

# 7. Replace every placeholder in the deployment manifest
echo "Substituting placeholders in deployment.yaml ..."
sed -i.bak "s|{{IMAGE_URI}}|${IMAGE_URI}|g" "$DEPLOY_FILE"
sed -i.bak "s|{{REDIS_HOST}}|${REDIS_HOST}|g" "$DEPLOY_FILE"
sed -i.bak "s|{{REDIS_PORT}}|${REDIS_PORT}|g" "$DEPLOY_FILE"
sed -i.bak "s|{{PAYMENT_API}}|${PAYMENT_API}|g" "$DEPLOY_FILE"
sed -i.bak "s|{{SERVER_PORT}}|${SERVER_PORT}|g" "$DEPLOY_FILE"
sed -i.bak "s|{{REPORT_PATH}}|${REPORT_PATH}|g" "$DEPLOY_FILE"
sed -i.bak "s|{{BACKUP_PATH}}|${BACKUP_PATH}|g" "$DEPLOY_FILE"
rm -f "${DEPLOY_FILE}.bak"

# 8. Apply the deployment, service and ingress (in that order)
echo "Applying deployment '${PROJECT_NAME}' ..."
if ! kubectl apply -f "$DEPLOY_FILE"; then
  echo "Error: failed to apply deployment. Aborting."
  exit 1
fi

echo "Applying service ..."
if ! kubectl apply -f kubernetes/service.yaml; then
  echo "Error: failed to apply service. Aborting."
  exit 1
fi

echo "Applying ingress ..."
if ! kubectl apply -f kubernetes/ingress.yaml; then
  echo "Error: failed to apply ingress. Aborting."
  exit 1
fi

# 9. Wait for the rollout
echo "Waiting for the rollout to complete ..."
if ! kubectl rollout status deployment/"$PROJECT_NAME" -n "$NAMESPACE"; then
  echo "Error: the deployment failed to roll out."
  echo "Rollback: kubectl rollout undo deployment/${PROJECT_NAME} -n ${NAMESPACE}"
  exit 1
fi

# 10. Show status and the application's URL
echo
echo "--- Pods / Services / Ingress ---"
kubectl get pods,svc,ingress -n "$NAMESPACE"

APP_URL=$(kubectl get ingress "${PROJECT_NAME}-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$APP_URL" ]; then
  echo
  echo "Application URL: http://${APP_URL}"
else
  echo
  echo "Application URL is not available yet (the ingress may still be provisioning)."
  echo "Check: kubectl get ingress ${PROJECT_NAME}-ingress -n ${NAMESPACE}"
fi

echo
echo "Deployment complete."
echo "To roll back: kubectl rollout undo deployment/${PROJECT_NAME} -n ${NAMESPACE}"
