FROM docker.io/kyuz0/amd-strix-halo-toolboxes:rocm-7.2

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN dnf install -y --setopt=install_weak_deps=False \
    python3.12 \
    python3.12-devel \
    sox-devel \
    ffmpeg-free \
    portaudio-devel \
    gcc \
    gcc-c++ \
    cmake \
    alsa-lib-devel \
    git \
    miopen-hip \
    hipfft \
    hipsparse \
    hipsparselt \
    hipsolver \
    hiprand \
    rccl \
    rocm-clang-libs \
    rocrand \
    rocsparse \
    rocsolver \
    rocfft \
    --skip-unavailable \
    && dnf clean all

ENV LD_LIBRARY_PATH=/opt/rocm/lib \
    HSA_ENABLE_SDMA=0 \
    TORCH_ROCM_AOTRITON_ENABLE_EXPERIMENTAL=1

COPY --from=ghcr.io/astral-sh/uv:0.8.15 /uv /uvx /bin/

WORKDIR /app

RUN git clone --depth 1 https://github.com/fishaudio/fish-speech.git .

RUN uv sync --python 3.12 --extra cpu --frozen

RUN uv pip install \
    https://repo.radeon.com/rocm/manylinux/rocm-rel-7.2/torch-2.8.0%2Brocm7.2.0.lw.gitbf943426-cp312-cp312-linux_x86_64.whl \
    https://repo.radeon.com/rocm/manylinux/rocm-rel-7.2/torchaudio-2.8.0%2Brocm7.2.0.git6e1c7fe9-cp312-cp312-linux_x86_64.whl \
    https://repo.radeon.com/rocm/manylinux/rocm-rel-7.2/triton-3.4.0%2Brocm7.2.0.git0cace8d2-cp312-cp312-linux_x86_64.whl

RUN mkdir -p /app/references

EXPOSE 8095

ENTRYPOINT ["uv", "run", "tools/api_server.py"]
CMD ["--listen", "0.0.0.0:8095", "--half", "--compile", \
     "--llama-checkpoint-path", "checkpoints/s2-pro", \
     "--decoder-checkpoint-path", "checkpoints/s2-pro/codec.pth"]
