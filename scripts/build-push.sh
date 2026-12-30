#!/bin/bash
set -e
set -o pipefail

PROJECT_NAME="resortslite"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "======================================================"
echo "  ResortsLite - Build and Push"
echo "======================================================"
echo

# 1. Registry choice: 1) the target platform's (AWS ECR), 2) Docker Hub
echo "Select registry:"
echo "  1) AWS ECR (EKS target platform)"
echo "  2) Docker Hub"
read -p "Enter your choice (1 or 2): " REGISTRY_CHOICE

case "$REGISTRY_CHOICE" in
  1)
    echo
    echo "--- AWS ECR registry details ---"
    read -p "AWS Region (e.g. us-east-1): " AWS_REGION
    read -p "ECR Repository name: " ECR_REPO
    read -p "ECR Registry URL (e.g. 123456789012.dkr.ecr.us-east-1.amazonaws.com): " REGISTRY_URL
    read -p "Image tag (or press Enter for latest): " IMAGE_TAG
    IMAGE_TAG=$(echo "${IMAGE_TAG:-latest}" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9_.-' '-' | sed 's/^-*//;s/-*$//')
    if [ -z "$IMAGE_TAG" ]; then
      IMAGE_TAG="latest"
    fi
    FULL_IMAGE_NAME="${REGISTRY_URL}/${ECR_REPO}:${IMAGE_TAG}"

    echo
    echo "Building ${FULL_IMAGE_NAME} ..."
    docker build -f Dockerfile -t "${FULL_IMAGE_NAME}" .

    echo "Logging in to ECR ..."
    aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"

    echo "Ensuring ECR repository '${ECR_REPO}' exists ..."
    aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1 || \
      aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"

    echo "Pushing ${FULL_IMAGE_NAME} ..."
    docker push "${FULL_IMAGE_NAME}"
    echo
    echo "Build and push complete: ${FULL_IMAGE_NAME}"
    ;;
  2)
    echo
    echo "--- Docker Hub details ---"
    read -p "Docker Hub username: " DOCKER_USERNAME
    read -sp "Docker Hub password or token: " DOCKER_PASSWORD
    echo
    read -p "Image tag (or press Enter for latest): " IMAGE_TAG
    IMAGE_TAG=$(echo "${IMAGE_TAG:-latest}" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9_.-' '-' | sed 's/^-*//;s/-*$//')
    if [ -z "$IMAGE_TAG" ]; then
      IMAGE_TAG="latest"
    fi
    FULL_IMAGE_NAME="${DOCKER_USERNAME}/${IMAGE_NAME}:${IMAGE_TAG}"

    echo
    echo "Building ${FULL_IMAGE_NAME} ..."
    docker build -f Dockerfile -t "${FULL_IMAGE_NAME}" .

    echo "Logging in to Docker Hub ..."
    echo "${DOCKER_PASSWORD}" | docker login --username "${DOCKER_USERNAME}" --password-stdin

    echo "Pushing ${FULL_IMAGE_NAME} ..."
    docker push "${FULL_IMAGE_NAME}"
    echo
    echo "Build and push complete: ${FULL_IMAGE_NAME}"
    ;;
  *)
    echo
    echo "Invalid choice. Please enter 1 (AWS ECR) or 2 (Docker Hub)."
    exit 1
    ;;
esac
