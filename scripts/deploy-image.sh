#!/bin/bash
# Deploys the Containerr / ResortsLite image to AWS EKS.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

PROJECT_NAME="ResortsLite"
NAMESPACE="resortslite"

rollback_instructions() {
  echo "" >&2
  echo "Deployment failed. To roll back, run:" >&2
  echo "  kubectl rollout undo deployment/$NAMESPACE -n $NAMESPACE" >&2
}
trap 'rollback_instructions' ERR

# escape a value for safe use as a sed replacement (pipe delimiter)
sed_escape() {
  local value="$1"
  value="${value//&/\\&}"
  value="${value//|/\\|}"
  echo "$value"
}

echo "==========================================="
echo "  Deploying ResortsLite to AWS EKS"
echo "==========================================="

read -rp "Enter AWS region: " AWS_REGION
read -rp "Enter EKS cluster name: " CLUSTER_NAME

echo ""
echo "Configuring kubectl for cluster '$CLUSTER_NAME' (region $AWS_REGION)..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"

echo "Checking cluster access..."
if ! kubectl cluster-info; then
  echo "ERROR: kubectl cannot reach the cluster." >&2
  rollback_instructions
  exit 1
fi

read -rp "Enter the image URI (full path with registry and tag): " IMAGE_URI

# Resolve the environment variables the application needs; a skipped one
# removes the app-env entry so the application falls back to its defaults
replace_env() {
  local env_name="$1" placeholder="$2" value="$3"
  if [[ -z "$value" ]]; then
    sed -i.bak "/- name: ${env_name}/,+1d" kubernetes/deployment.yaml
    rm -f kubernetes/deployment.yaml.bak
  else
    local escaped
    escaped=$(sed_escape "$value")
    sed -i.bak "s|{{${placeholder}}}|${escaped}|g" kubernetes/deployment.yaml
    rm -f kubernetes/deployment.yaml.bak
  fi
}

read -rp "Enter value for REPORT_BASE_PATH (or press Enter to skip): " REPORT_BASE_PATH
replace_env "REPORT_BASE_PATH" "REPORT_BASE_PATH" "$REPORT_BASE_PATH"

read -rp "Enter value for BACKUP_PATH (or press Enter to skip): " BACKUP_PATH
replace_env "BACKUP_PATH" "BACKUP_PATH" "$BACKUP_PATH"

read -rp "Enter value for PAYMENT_ENDPOINT (or press Enter to skip): " PAYMENT_ENDPOINT
replace_env "APP_PAYMENT_ENDPOINT" "PAYMENT_ENDPOINT" "$PAYMENT_ENDPOINT"

read -rp "Enter value for INVENTORY_ENDPOINT (or press Enter to skip): " INVENTORY_ENDPOINT
replace_env "APP_INVENTORY_ENDPOINT" "INVENTORY_ENDPOINT" "$INVENTORY_ENDPOINT"

read -rp "Enter value for NOTIFICATION_ENDPOINT (or press Enter to skip): " NOTIFICATION_ENDPOINT
replace_env "APP_NOTIFICATION_ENDPOINT" "NOTIFICATION_ENDPOINT" "$NOTIFICATION_ENDPOINT"

# substitute the image URI and namespace placeholder across all manifests
IMAGE_URI_ESCAPED=$(sed_escape "$IMAGE_URI")
sed -i.bak "s|{{IMAGE_URI}}|${IMAGE_URI_ESCAPED}|g" kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak
sed -i.bak "s|{{NAMESPACE}}|${NAMESPACE}|g" kubernetes/deployment.yaml kubernetes/namespace.yaml kubernetes/service.yaml kubernetes/ingress.yaml
rm -f kubernetes/deployment.yaml.bak kubernetes/namespace.yaml.bak kubernetes/service.yaml.bak kubernetes/ingress.yaml.bak

echo ""
echo "Applying namespace..."
kubectl apply -f kubernetes/namespace.yaml

# The application has no credential-backed environment variables right now
# (no credential exists in any tracked configuration file). If credentials
# are added in the future, ask for each with read -s here and create the
# Secret resortslite-secrets before applying the deployment.

echo "Applying deployment..."
kubectl apply -f kubernetes/deployment.yaml

echo "Applying service..."
kubectl apply -f kubernetes/service.yaml

echo "Applying ingress..."
kubectl apply -f kubernetes/ingress.yaml

echo ""
echo "Waiting for rollout..."
kubectl rollout status deployment/$NAMESPACE -n $NAMESPACE

echo ""
echo "Deployment status:"
kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOSTNAME=$(kubectl get ingress resortslite-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [[ -n "$INGRESS_HOSTNAME" ]]; then
  echo ""
  echo "Application URL: http://$INGRESS_HOSTNAME"
else
  echo ""
  echo "Ingress is still provisioning. Check later with:"
  echo "  kubectl get ingress resortslite-ingress -n $NAMESPACE"
fi

echo ""
echo "Deployment complete."
