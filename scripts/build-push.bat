@echo off
setlocal enabledelayedexpansion

REM ResortsLite - Build and Push (Windows)
set "PROJECT_NAME=resortslite"
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "$n = 'resortslite'.ToLower() -replace '[^a-z0-9]','-'; $n = $n -replace '^-+',''; $n = $n -replace '-+$',''; $n"`) do set "IMAGE_NAME=%%A"

echo ======================================================
echo   ResortsLite - Build and Push
echo ======================================================
echo.
echo Select registry
echo   1) AWS ECR (EKS target platform)
echo   2) Docker Hub
echo.
set /p "REGISTRY_CHOICE=Enter your choice (1 or 2): "

if "!REGISTRY_CHOICE!"=="1" (
  echo --- AWS ECR registry details ---
  set /p "AWS_REGION=Enter AWS Region (e.g. us-east-1): "
  set /p "ECR_REPO=Enter ECR Repository name: "
  set /p "REGISTRY_URL=Enter ECR Registry URL: "
) else if "!REGISTRY_CHOICE!"=="2" (
  echo --- Docker Hub details ---
  set /p "DOCKER_USERNAME=Enter Docker Hub username: "
  set /p "DOCKER_PASSWORD=Enter Docker Hub password or token: "
) else (
  echo Invalid choice - please enter 1 or 2
  exit /b 1
)

set /p "IMAGE_TAG_RAW=Enter Image tag (or press Enter for latest): "
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "$t = '!IMAGE_TAG_RAW!'; if (-not $t) { 'latest' } else { $t = $t.ToLower() -replace '[^a-z0-9_.-]','-'; $t = $t -replace '^-+',''; $t = $t -replace '-+$',''; if (-not $t) { 'latest' } else { $t } }"`) do set "IMAGE_TAG=%%A"

if "!REGISTRY_CHOICE!"=="1" (
  echo.
  echo Building image from Dockerfile
  docker build -f Dockerfile -t "!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!" .
  if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
  )
  echo Logging in to ECR
  aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
  if !ERRORLEVEL! neq 0 (
    echo ECR login failed
    exit /b 1
  )
  aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
  if !ERRORLEVEL! neq 0 (
    echo Creating ECR repository
    aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!
    if !ERRORLEVEL! neq 0 (
      echo Failed to create ECR repository
      exit /b 1
    )
  )
  echo Pushing image
  docker push "!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!"
  if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
  )
  echo Build and push complete for repository !ECR_REPO!
) else (
  echo.
  echo Building image from Dockerfile
  docker build -f Dockerfile -t "!DOCKER_USERNAME!/!IMAGE_NAME!:!IMAGE_TAG!" .
  if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
  )
  echo Logging in to Docker Hub
  echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
  if !ERRORLEVEL! neq 0 (
    echo Docker Hub login failed
    exit /b 1
  )
  echo Pushing image
  docker push "!DOCKER_USERNAME!/!IMAGE_NAME!:!IMAGE_TAG!"
  if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
  )
  echo Build and push complete for image !IMAGE_NAME!
)
