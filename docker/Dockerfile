FROM debian:bookworm-slim

ARG BUILDROOT_VERSION=2026.02.3
ARG BUILDROOT_SHA256=5a59e7501b0b4ec52c41f4bfa79412320e0b37eae5f719605a258e8d0c6fc7fb
ARG UID=1000
ARG GID=1000

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    bc \
    binutils \
    bison \
    bzip2 \
    ca-certificates \
    cpio \
    curl \
    file \
    flex \
    g++ \
    gcc \
    git \
    gzip \
    libelf-dev \
    libncurses-dev \
    libssl-dev \
    lz4 \
    make \
    patch \
    perl \
    python3 \
    rsync \
    sed \
    tar \
    unzip \
    wget \
    xz-utils \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /opt/buildroot \
    && curl -fsSL "https://buildroot.org/downloads/buildroot-${BUILDROOT_VERSION}.tar.xz" -o /tmp/buildroot.tar.xz \
    && echo "${BUILDROOT_SHA256}  /tmp/buildroot.tar.xz" | sha256sum -c - \
    && tar -xJf /tmp/buildroot.tar.xz --strip-components=1 -C /opt/buildroot \
    && rm -f /tmp/buildroot.tar.xz

RUN groupadd -g ${GID} builder || true \
    && useradd -m -u ${UID} -g ${GID} -s /bin/bash builder || true \
    && chown -R ${UID}:${GID} /opt/buildroot

USER ${UID}:${GID}
WORKDIR /work
