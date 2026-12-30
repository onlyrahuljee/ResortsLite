@echo off
setlocal enabledelayedexpansion

REM ResortsLite - Deploy to AWS EKS (Windows)
set "PROJECT_NAME=resortslite"
set "NAMESPACE=resortslite"
set "SECRETS_NAME=resortslite-secrets"
set "DEPLOY_FILE=kubernetes/deployment.yaml"

echo ======================================================
echo   ResortsLite - Deploy to AWS EKS
echo ======================================================

set /p "AWS_REGION=Enter AWS Region (e.g. us-east-1): "
set /p "CLUSTER_NAME=Enter EKS Cluster name: "
set /p "IMAGE_URI=Enter Image URI (full path with registry and tag): "

set /p "REDIS_HOST=Enter value for REDIS_HOST (or press Enter to skip): "
set /p "REDIS_PORT=Enter value for REDIS_PORT (or press Enter to skip): "
set /p "PAYMENT_API=Enter value for PAYMENT_API (or press Enter to skip): "
set /p "SERVER_PORT=Enter value for SERVER_PORT (or press Enter to skip): "
set /p "REPORT_PATH=Enter value for REPORT_PATH (or press Enter to skip): "
set /p "BACKUP_PATH=Enter value for BACKUP_PATH (or press Enter to skip): "

set /p "REDIS_PASSWORD=Enter value for REDIS_PASSWORD: "

if not defined REDIS_PASSWORD (
  echo Error - REDIS_PASSWORD is required
  exit /b 1
)

echo.
echo Configuring kubectl for EKS cluster !CLUSTER_NAME!
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
  echo Error - failed to configure kubectl for a cluster
  exit /b 1
)

echo Checking cluster connectivity
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
  echo Error - could not reach the cluster
  exit /b 1
)

echo Applying namespace !NAMESPACE!
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (
  echo Error - failed to apply namespace
  exit /b 1
)

echo Creating Kubernetes secret !SECRETS_NAME!
kubectl create secret generic !SECRETS_NAME! -n !NAMESPACE! --from-literal=REDIS_PASSWORD="!REDIS_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
  echo Error - failed to create secret !SECRETS_NAME!
  exit /b 1
)

echo Substituting placeholders in deployment.yaml
powershell -NoProfile -Command "$d = Get-Content -Raw kubernetes/deployment.yaml; $h = '!REDIS_HOST!'; if (-not $h) { $h = 'localhost' }; $p = '!REDIS_PORT!'; if (-not $p) { $p = '6379' }; $pay = '!PAYMENT_API!'; if (-not $pay) { $pay = 'http://localhost:9090/payments/charge' }; $sp = '!SERVER_PORT!'; if (-not $sp) { $sp = '8080' }; $rp = '!REPORT_PATH!'; if (-not $rp) { $rp = '/app/reports/' }; $bp = '!BACKUP_PATH!'; if (-not $bp) { $bp = '/app/backups/' }; $d = $d.Replace('{{IMAGE_URI}}', '!IMAGE_URI!').Replace('{{REDIS_HOST}}', $h).Replace('{{REDIS_PORT}}', $p).Replace('{{PAYMENT_API}}', $pay).Replace('{{SERVER_PORT}}', $sp).Replace('{{REPORT_PATH}}', $rp).Replace('{{BACKUP_PATH}}', $bp); Set-Content -Path kubernetes/deployment.yaml -Value $d -NoNewline -Encoding Ascii"
if !ERRORLEVEL! neq 0 (
  echo Error - failed to substitute placeholders
  exit /b 1
)

echo Applying deployment !PROJECT_NAME!
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (
  echo Error - failed to apply deployment
  exit /b 1
)

echo Applying service
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (
  echo Error - failed to apply service
  exit /b 1
)

echo Applying ingress
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (
  echo Error - failed to apply ingress
  exit /b 1
)

echo Waiting for the rollout to complete
kubectl rollout status deployment/!PROJECT_NAME! -n !NAMESPACE!
if !ERRORLEVEL! neq 0 (
  echo Error - the deployment failed to roll out
  echo Rollback - kubectl rollout undo deployment/!PROJECT_NAME! -n !NAMESPACE!
  exit /b 1
)

echo.
echo --- Pods / Services / Ingress ---
kubectl get pods,svc,ingress -n !NAMESPACE!

echo.
for /f "usebackq delims=" %%U in (`kubectl get ingress !PROJECT_NAME!-ingress -n !NAMESPACE! -o jsonpath={.status.loadBalancer.ingress[0].hostname}`) do set "APP_URL=%%U"
if defined APP_URL (
  echo Application URL host - !APP_URL!
) else (
  echo Application URL is not available yet - the ingress may still be provisioning
  echo Check - kubectl get ingress !PROJECT_NAME!-ingress -n !NAMESPACE!
)

echo.
echo Deployment complete
echo To roll back - kubectl rollout undo deployment/!PROJECT_NAME! -n !NAMESPACE!
