#!/usr/bin/env bash
set -euo pipefail

IMAGE_NAME="fish-audio-s2:rocm7.2"
CONTAINER_NAME="fish-audio-s2"
PORT="${PORT:-8095}"
CHECKPOINTS_DIR="${CHECKPOINTS_DIR:-${HOME}/Secondary/Models/fish-audio-s2-pro}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REFERENCES_DIR="${REFERENCES_DIR:-${SCRIPT_DIR}/references}"

mkdir -p "${REFERENCES_DIR}"

if [ ! -d "${CHECKPOINTS_DIR}" ]; then
    echo "ERROR: Checkpoints not found at ${CHECKPOINTS_DIR}"
    echo "Download them first:"
    echo "  huggingface-cli download fishaudio/s2-pro --local-dir ${CHECKPOINTS_DIR}"
    exit 1
fi

echo "Starting ${CONTAINER_NAME} on port ${PORT}..."
echo "  Checkpoints: ${CHECKPOINTS_DIR}"
echo "  References:  ${REFERENCES_DIR}"

exec podman run --rm \
    --name "${CONTAINER_NAME}" \
    --device /dev/dri \
    --device /dev/kfd \
    --group-add video \
    --group-add render \
    --security-opt seccomp=unconfined \
    --ipc=host \
    -e HSA_ENABLE_SDMA=0 \
    -e TORCH_ROCM_AOTRITON_ENABLE_EXPERIMENTAL=1 \
    -v "${CHECKPOINTS_DIR}:/app/checkpoints/s2-pro:ro,z" \
    -v "${REFERENCES_DIR}:/app/references:z" \
    -p "${PORT}:${PORT}" \
    "${IMAGE_NAME}" \
    --listen "0.0.0.0:${PORT}" \
    --half \
    --compile \
    --llama-checkpoint-path checkpoints/s2-pro \
    --decoder-checkpoint-path checkpoints/s2-pro/codec.pth
