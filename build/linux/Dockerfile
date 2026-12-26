# The Linux-host build's baseline: ubuntu 22.04 (glibc 2.35, so images need at most libcxx22's GLIBC_2.34
# symbols; build/check-images-linux.sh enforces it). Only what build-linux.sh needs: cmake, ninja and
# python3 for LLVM; gcc for the crt files and libgcc (clang22 has no Linux compiler-rt); shipyard's Linux
# prerequisites (curl, git, tar, gzip, cpio, xz, python3-yaml, CA certificates); gpg for the source
# signature; patch for apply_patches.sh; file for the gate. The base is pinned by digest; apt packages are not, until shipyard owns the
# family's Linux baseline image (coordinator, 2026-12-25).
ARG BASE_IMAGE=ubuntu:26.04@sha256:59ece4bf6b7ecc5850550e13c2703fd252715fa4b0108bddb402651f68274c4c
FROM ${BASE_IMAGE}
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl git gnupg tar gzip cpio xz-utils file patch make cmake ninja-build \
      python3 python3-yaml gcc libc6-dev && \
    rm -rf /var/lib/apt/lists/*
