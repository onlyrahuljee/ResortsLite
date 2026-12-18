#!/bin/bash
# Builds and pushes the Containerr / ResortsLite image.
# Run from the repository root: ./scripts/build-push.sh
set -e
set -o pipefail

PROJECT_NAME="ResortsLite"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "=========================================="
echo "  Building and pushing the Containerr image"
echo "=========================================="
echo ""
echo "Select the registry:"
echo "  1) AWS ECR"
echo "  2) Docker Hub"
read -rp "Enter choice (1 or 2): " REGISTRY_CHOICE

AWS_REGION=""
ECR_REPO=""
REGISTRY_URL=""
DOCKER_USERNAME=""
DOCKER_PASSWORD=""
DOCKER_REPO=""

if [[ "$REGISTRY_CHOICE" == "1" ]]; then
  read -rp "Enter AWS region (e.g. us-east-1): " AWS_REGION
  read -rp "Enter ECR repository name: " ECR_REPO
  read -rp "Enter ECR registry URL (e.g. <account>.dkr.ecr.<region>.amazonaws.com): " REGISTRY_URL
elif [[ "$REGISTRY_CHOICE" == "2" ]]; then
  read -rp "Enter Docker Hub username: " DOCKER_USERNAME
  read -rsp "Enter Docker Hub password or access token: " DOCKER_PASSWORD
  echo
  read -rp "Enter Docker Hub repository name: " DOCKER_REPO
  REGISTRY_URL="docker.io"
else
  echo "Invalid choice: $REGISTRY_CHOICE (expected 1 or 2)" >&2
  exit 1
fi

read -rp "Enter image tag: " IMAGE_TAG

# sanitize the tag; empty or unusable tags fall back to latest
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^[^a-z0-9_]*//;s/[^a-z0-9_]*$//')
if [[ -z "$IMAGE_TAG" ]]; then
  IMAGE_TAG="latest"
fi

if [[ "$REGISTRY_CHOICE" == "1" ]]; then
  FULL_IMAGE_NAME="$REGISTRY_URL/$ECR_REPO:$IMAGE_TAG"
else
  FULL_IMAGE_NAME="$REGISTRY_URL/$DOCKER_USERNAME/$DOCKER_REPO:$IMAGE_TAG"
fi

echo ""
echo "Building image: $FULL_IMAGE_NAME"
if ! docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .; then
  echo "Docker build failed" >&2
  exit 1
fi

if [[ "$REGISTRY_CHOICE" == "1" ]]; then
  echo "Logging in to AWS ECR..."
  if ! aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"; then
    echo "ECR login failed" >&2
    exit 1
  fi

  echo "Ensuring ECR repository exists..."
  if ! aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1; then
    echo "Creating ECR repository $ECR_REPO..."
    aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"
  fi
else
  echo "Logging in to Docker Hub..."
  if ! echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin "$REGISTRY_URL"; then
    echo "Docker Hub login failed" >&2
    exit 1
  fi
fi

echo "Pushing image: $FULL_IMAGE_NAME"
if ! docker push "$FULL_IMAGE_NAME"; then
  echo "Docker push failed" >&2
  exit 1
fi

echo ""
echo "Done. Image pushed: $FULL_IMAGE_NAME"
