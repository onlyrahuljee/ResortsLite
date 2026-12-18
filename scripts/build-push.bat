@echo off
setlocal enabledelayedexpansion

rem No for /f loop: it would break the pipes and the docker login below
set "PROJECT_NAME=ResortsLite"
set "RAW_NAME=!PROJECT_NAME!"

rem sanitize the project name for use as the image prefix
powershell -NoProfile -Command "($env:RAW_NAME.ToLower() -replace '[^a-z0-9]+','-' -replace '^-+','' -replace '-+$','')" > "%TEMP%\resortslite-image-name.tmp"
set /p IMAGE_NAME=<"%TEMP%\resortslite-image-name.tmp"
del "%TEMP%\resortslite-image-name.tmp"

echo =============================================
echo Building and pushing the Containerr image
echo =============================================

echo Select the registry
echo 1 for AWS ECR
echo 2 for Docker Hub
set /p REGISTRY_CHOICE="Enter choice (1 or 2): "

if "%REGISTRY_CHOICE%"=="1" (
  set /p AWS_REGION="Enter AWS region (e.g. us-east-1): "
  set /p ECR_REPO="Enter ECR repository name: "
  set /p REGISTRY_URL="Enter ECR registry URL (account.dkr.ecr.region.amazonaws.com): "
)

if "%REGISTRY_CHOICE%"=="2" (
  set /p DOCKER_USERNAME="Enter Docker Hub username: "
  set /p DOCKER_PASSWORD="Enter Docker Hub password or access token: "
  set /p DOCKER_REPO="Enter Docker Hub repository name: "
  set "REGISTRY_URL=docker.io"
)

if not "%REGISTRY_CHOICE%"=="1" if not "%REGISTRY_CHOICE%"=="2" (
  echo Invalid choice
  exit /b 1
)

set /p IMAGE_TAG_INPUT="Enter image tag: "
set "RAW_TAG=!IMAGE_TAG_INPUT!"

if "!RAW_TAG!"=="" (
  set "IMAGE_TAG=latest"
) else (
  powershell -NoProfile -Command "$t = $env:RAW_TAG.ToLower() -replace '[^a-z0-9._-]+','-'; $t = $t -replace '^[^a-z0-9_]+',''; $t = $t -replace '[^a-z0-9_]+$',''; Write-Output $t" > "%TEMP%\resortslite-image-tag.tmp"
  set /p IMAGE_TAG=<"%TEMP%\resortslite-image-tag.tmp"
  del "%TEMP%\resortslite-image-tag.tmp"
  if "!IMAGE_TAG!"=="" (
    set "IMAGE_TAG=latest"
  )
)

if "%REGISTRY_CHOICE%"=="1" (
  set "TARGET_IMAGE=!REGISTRY_URL!/!ECR_REPO!"
) else (
  set "TARGET_IMAGE=!REGISTRY_URL!/!DOCKER_USERNAME!/!DOCKER_REPO!"
)

echo.
echo Building image
docker build -f Dockerfile -t "!TARGET_IMAGE!:!IMAGE_TAG!" .
if !ERRORLEVEL! neq 0 (
  echo Docker build failed
  exit /b 1
)

if "%REGISTRY_CHOICE%"=="1" (
  echo Logging in to AWS ECR
  aws ecr get-login-password --region !AWS_REGION! ^| docker login --username AWS --password-stdin !REGISTRY_URL!
  if !ERRORLEVEL! neq 0 (
    echo ECR login failed
    exit /b 1
  )
  aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
  if !ERRORLEVEL! neq 0 (
    echo Creating ECR repository
    aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!
  )
)

if "%REGISTRY_CHOICE%"=="2" (
  echo Logging in to Docker Hub
  echo !DOCKER_PASSWORD! ^| docker login --username !DOCKER_USERNAME! --password-stdin
  if !ERRORLEVEL! neq 0 (
    echo Docker Hub login failed
    exit /b 1
  )
)

echo Pushing image
docker push "!TARGET_IMAGE!:!IMAGE_TAG!"
if !ERRORLEVEL! neq 0 (
  echo Docker push failed
  exit /b 1
)

echo Done
