#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="fish-audio-s2"
IMAGE_TAG="rocm7.2"

echo "Building ${IMAGE_NAME}:${IMAGE_TAG}..."
podman build \
    -f "${SCRIPT_DIR}/Containerfile" \
    -t "${IMAGE_NAME}:${IMAGE_TAG}" \
    "${SCRIPT_DIR}"

echo "Done. Image: ${IMAGE_NAME}:${IMAGE_TAG}"
