@echo off
setlocal enabledelayedexpansion

rem No for /f loops anywhere: they break the pipes and the commands below
rem No colons in a variable assignment or an echo line
rem The application has no credential-backed environment variables right now
rem (no credential exists in any tracked configuration file)

echo =============================================
echo Deploying ResortsLite to AWS EKS
echo =============================================

set /p AWS_REGION="Enter AWS region: "
set /p CLUSTER_NAME="Enter EKS cluster name: "

echo.
echo Configuring kubectl for cluster !CLUSTER_NAME! in region !AWS_REGION!...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
  echo kubectl configuration failed
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

echo Checking cluster access...
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
  echo Cannot reach the cluster. Check credentials and network access.
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

set /p IMAGE_URI="Enter the image URI (full path with registry and tag): "

set /p REPORT_BASE_PATH="Enter value for REPORT_BASE_PATH (or press Enter to skip): "
set /p BACKUP_PATH="Enter value for BACKUP_PATH (or press Enter to skip): "
set /p PAYMENT_ENDPOINT="Enter value for PAYMENT_ENDPOINT (or press Enter to skip): "
set /p INVENTORY_ENDPOINT="Enter value for INVENTORY_ENDPOINT (or press Enter to skip): "
set /p NOTIFICATION_ENDPOINT="Enter value for NOTIFICATION_ENDPOINT (or press Enter to skip): "

set "IMAGE_URI_VALUE=!IMAGE_URI!"
set "NAMESPACE_VALUE=resortslite"
set "REPORT_BASE_PATH_DEPLOY_VALUE=!REPORT_BASE_PATH!"
set "BACKUP_PATH_DEPLOY_VALUE=!BACKUP_PATH!"
set "PAYMENT_ENDPOINT_DEPLOY_VALUE=!PAYMENT_ENDPOINT!"
set "INVENTORY_ENDPOINT_DEPLOY_VALUE=!INVENTORY_ENDPOINT!"
set "NOTIFICATION_ENDPOINT_DEPLOY_VALUE=!NOTIFICATION_ENDPOINT!"

rem replace the placeholders in the Kubernetes manifests. A skipped value
rem removes the matching env entry so the application uses its defaults.
powershell -NoProfile -Command "$f = 'kubernetes/deployment.yaml'; $c = Get-Content $f -Raw; foreach ($kv in @(@('REPORT_BASE_PATH','REPORT_BASE_PATH'), @('BACKUP_PATH','BACKUP_PATH'), @('PAYMENT_ENDPOINT','APP_PAYMENT_ENDPOINT'), @('INVENTORY_ENDPOINT','APP_INVENTORY_ENDPOINT'), @('NOTIFICATION_ENDPOINT','APP_NOTIFICATION_ENDPOINT'))) { $k = $kv[0]; $en = $kv[1]; $v = [Environment]::GetEnvironmentVariable($k + '_DEPLOY_VALUE'); if ([string]::IsNullOrEmpty($v)) { $c = $c -replace ('(?s)[ \t]*- name: ' + $en + '[ \t]*\r?\n[ \t]*value:[^\r\n]*\r?\n'), '' } else { $c = $c.Replace('{{' + $k + '}}', $v) } }; $c = $c.Replace('{{IMAGE_URI}}', $env:IMAGE_URI_VALUE); $c = $c.Replace('{{NAMESPACE}}', $env:NAMESPACE_VALUE); foreach ($nf in @('kubernetes/namespace.yaml','kubernetes/service.yaml','kubernetes/ingress.yaml')) { $nc = Get-Content $nf -Raw; $nc = $nc.Replace('{{NAMESPACE}}', $env:NAMESPACE_VALUE); [System.IO.File]::WriteAllText($nf, $nc, [System.Text.UTF8Encoding]::new($false)) }; [System.IO.File]::WriteAllText($f, $c, [System.Text.UTF8Encoding]::new($false))"
if !ERRORLEVEL! neq 0 (
  echo Placeholder replacement failed
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

echo.
echo Applying namespace...
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply namespace
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

rem The application has no credential-backed environment variables right now
rem (no credential exists in any tracked configuration file). If credentials
rem are added in the future, create the resortslite-secrets Secret with
rem kubectl create secret generic resortslite-secrets -n resortslite -o yaml | kubectl apply -f -

echo Applying deployment...
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply deployment
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

echo Applying service...
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply service
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

echo Applying ingress...
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply ingress
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

echo.
echo Waiting for rollout...
kubectl rollout status deployment/resortslite -n resortslite
if !ERRORLEVEL! neq 0 (
  echo Rollout did not complete
  echo To roll back use kubectl rollout undo deployment resortslite -n resortslite
  exit /b 1
)

echo.
echo Deployment status
kubectl get pods,svc,ingress -n resortslite

kubectl get ingress resortslite-ingress -n resortslite -o "jsonpath={.status.loadBalancer.ingress[0].hostname}" > "%TEMP%\resortslite-ingress.tmp" 2>nul
set /p INGRESS_HOSTNAME=<"%TEMP%\resortslite-ingress.tmp"
del "%TEMP%\resortslite-ingress.tmp"

if "!INGRESS_HOSTNAME!"=="" (
  echo Ingress is still provisioning. Check later with kubectl get ingress resortslite-ingress -n resortslite
) else (
  echo Application URL http://!INGRESS_HOSTNAME!
)

echo.
echo Deployment complete.
