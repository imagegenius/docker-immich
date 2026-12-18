# syntax=docker/dockerfile:1
# check=skip=InvalidDefaultArgInFrom

ARG UV_IMAGE
ARG MISE_IMAGE
ARG RESTIC_IMAGE
ARG RESTIC_PROXY_IMAGE

FROM ${UV_IMAGE} AS uv
FROM ${MISE_IMAGE} AS mise
FROM ${RESTIC_IMAGE} AS restic
FROM ${RESTIC_PROXY_IMAGE} AS restic-proxy

# =============================================================================
# source: download once, independently of native media and application builds
# =============================================================================
FROM --platform=$BUILDPLATFORM ghcr.io/linuxserver/baseimage-ubuntu:resolute AS source

ARG IMMICH_VERSION

WORKDIR /tmp/immich

RUN \
  curl -fL -o /tmp/immich.tar.gz \
    "https://github.com/immich-app/immich/archive/${IMMICH_VERSION}.tar.gz" && \
  tar xf /tmp/immich.tar.gz -C /tmp/immich --strip-components=1 && \
  rm /tmp/immich.tar.gz

# =============================================================================
# media-deps: Immich media/runtime dependencies
# =============================================================================
FROM ghcr.io/linuxserver/baseimage-ubuntu:resolute AS media-deps

ARG IMMICH_BASE_IMAGES_VERSION
ARG IMMICH_MEDIA_BUILD_JOBS=4
ARG TARGETARCH

ENV \
  LD_LIBRARY_PATH="/usr/local/lib:/usr/lib/jellyfin-ffmpeg/lib:/usr/lib/wsl/lib" \
  LD_RUN_PATH="/usr/local/lib"

# Keep setup, source builds, and cleanup in one layer so temporary build inputs do not persist.
# hadolint ignore=DL3003
RUN \
  echo "**** setup media dependency build ****" && \
  mkdir -p \
    /app/immich/data/geodata \
    /tmp/immich-dependencies && \
  curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --dearmor > /usr/share/keyrings/pgdg-archive-keyring.gpg && \
  echo "deb [signed-by=/usr/share/keyrings/pgdg-archive-keyring.gpg] https://apt.postgresql.org/pub/repos/apt resolute-pgdg main" > /etc/apt/sources.list.d/pgdg.list && \
  apt-get update && \
  echo "**** install media build packages ****" && \
  apt-get install --no-install-recommends -y \
    autoconf \
    automake \
    aom-tools \
    bc \
    build-essential \
    ca-certificates \
    cmake \
    git \
    jq \
    libaom-dev \
    libbrotli-dev \
    libdav1d-dev \
    libde265-dev \
    libexif-dev \
    libexpat1-dev \
    libglib2.0-dev \
    libgsf-1-dev \
    libhwy-dev \
    libjpeg-dev \
    liblcms2-dev \
    libopenjp2-7-dev \
    libltdl-dev \
    librsvg2-dev \
    libsharpyuv-dev \
    libspng-dev \
    libtiff-dev \
    libtool \
    libwebm-dev \
    libwebp-dev \
    libyuv-dev \
    make \
    meson \
    ninja-build \
    pkg-config \
    postgresql-client-14 \
    postgresql-client-15 \
    postgresql-client-16 \
    postgresql-client-17 \
    postgresql-client-18 \
    postgresql-client-19 \
    unzip && \
  echo "**** install media runtime packages ****" && \
  apt-get install --no-install-recommends -y \
    libaom3 \
    libdav1d7 \
    libde265-0 \
    libexif12 \
    libexpat1 \
    libgcc-s1 \
    libglib2.0-0 \
    libgomp1 \
    libgsf-1-114 \
    libhwy1t64 \
    libio-compress-brotli-perl \
    liblcms2-2 \
    liblqr-1-0 \
    libltdl7 \
    libmimalloc3 \
    libopenexr-3-1-30 \
    libopenjp2-7 \
    libpng16-16 \
    librsvg2-2 \
    libspng0 \
    libtiff6 \
    libwebp7 \
    libwebpdemux2 \
    libwebpmux3 \
    libwebm1 \
    libyuv0 \
    mesa-utils \
    mesa-va-drivers \
    mesa-vulkan-drivers \
    ocl-icd-libopencl1 \
    perl \
    zlib1g && \
  apt-mark manual \
    libaom3 \
    libwebm1 \
    libyuv0 && \
  if [ "${TARGETARCH:-$(dpkg --print-architecture)}" = "amd64" ]; then \
    echo "**** install intel opencl runtime ****" && \
    apt-get install --no-install-recommends -y \
      intel-media-va-driver-non-free && \
    mkdir -p /tmp/intel && \
    curl -fsSL --remote-name-all --output-dir /tmp/intel \
      "https://github.com/intel/intel-graphics-compiler/releases/download/igc-1.0.17537.24/intel-igc-core_1.0.17537.24_amd64.deb" \
      "https://github.com/intel/intel-graphics-compiler/releases/download/igc-1.0.17537.24/intel-igc-opencl_1.0.17537.24_amd64.deb" \
      "https://github.com/intel/compute-runtime/releases/download/24.35.30872.36/intel-opencl-icd-legacy1_24.35.30872.36_amd64.deb" \
      "https://github.com/intel/intel-graphics-compiler/releases/download/v2.41.5/intel-igc-core-2_2.41.5+22716_amd64.deb" \
      "https://github.com/intel/intel-graphics-compiler/releases/download/v2.41.5/intel-igc-opencl-2_2.41.5+22716_amd64.deb" \
      "https://github.com/intel/compute-runtime/releases/download/26.35.39758.10/intel-opencl-icd_26.35.39758.10-0_amd64.deb" \
      "https://github.com/intel/compute-runtime/releases/download/26.35.39758.10/libigdgmm12_22.10.0_amd64.deb" && \
    dpkg -i /tmp/intel/*.deb; \
  fi && \
  echo "**** download upstream immich base-image scripts ****" && \
  curl -o \
    /tmp/immich-dependencies.tar.gz -L \
    "https://github.com/immich-app/base-images/archive/${IMMICH_BASE_IMAGES_VERSION}.tar.gz" && \
  tar xf \
    /tmp/immich-dependencies.tar.gz -C \
    /tmp/immich-dependencies --strip-components=1 && \
  echo "**** build upstream media dependencies ****" && \
  cd /tmp/immich-dependencies/server/sources && \
  FFMPEG_ARCH="${TARGETARCH:-$(dpkg --print-architecture)}" && \
  FFMPEG_DEBIAN_RELEASE="resolute" && \
  FFMPEG_VERSION=$(jq -cr '.version' /tmp/immich-dependencies/server/packages/ffmpeg.json) && \
  FFMPEG_ASSET="jellyfin-ffmpeg${FFMPEG_VERSION%%.*}_${FFMPEG_VERSION}-${FFMPEG_DEBIAN_RELEASE}_${FFMPEG_ARCH}.deb" && \
  curl -f -o \
    /tmp/ffmpeg.deb -L \
    "https://github.com/jellyfin/jellyfin-ffmpeg/releases/download/v${FFMPEG_VERSION}/${FFMPEG_ASSET}" && \
  apt-get install --no-install-recommends -y -f \
    /tmp/ffmpeg.deb && \
  ldconfig /usr/lib/jellyfin-ffmpeg/lib && \
  ln -s \
    /usr/lib/jellyfin-ffmpeg/ffmpeg \
    /usr/bin && \
  ln -s \
    /usr/lib/jellyfin-ffmpeg/ffprobe \
    /usr/bin && \
  mkdir -p /tmp/media-build-bin && \
  printf "#!/bin/sh\nprintf \"%%s\\\\n\" \"\${IMMICH_MEDIA_BUILD_JOBS:-4}\"\n" > /tmp/media-build-bin/nproc && \
  chmod +x /tmp/media-build-bin/nproc && \
  PATH="/tmp/media-build-bin:${PATH}" && \
  ./jpegli.sh \
    --JPEGLI_LIBJPEG_LIBRARY_SOVERSION 8 \
    --JPEGLI_LIBJPEG_LIBRARY_VERSION 8.2.2 && \
  ./libjxl.sh && \
  ./libultrahdr.sh && \
  ./libheif.sh && \
  ./libraw.sh && \
  ./imagemagick.sh && \
  ./libvips.sh && \
  jq -s '.' /tmp/immich-dependencies/server/packages/*.json > /tmp/packages.json && \
  jq -s '.' /tmp/immich-dependencies/server/sources/*.json > /tmp/sources.json && \
  jq -n \
    --slurpfile sources /tmp/sources.json \
    --slurpfile packages /tmp/packages.json \
    '{sources: $sources[0], packages: $packages[0]}' \
    > /app/immich/data/build-lock.json && \
  mkdir -p /etc/ImageMagick && \
  cp /tmp/immich-dependencies/server/policy.xml /etc/ImageMagick/policy.xml && \
  echo "**** download geocoding data ****" && \
  curl -o \
    /tmp/cities500.zip -L \
    "https://download.geonames.org/export/dump/cities500.zip" && \
  curl -o \
    /app/immich/data/geodata/admin1CodesASCII.txt -L \
    "https://download.geonames.org/export/dump/admin1CodesASCII.txt" && \
  curl -o \
    /app/immich/data/geodata/admin2Codes.txt -L \
    "https://download.geonames.org/export/dump/admin2Codes.txt" && \
  curl -o \
    /app/immich/data/geodata/ne_10m_admin_0_countries.geojson -L \
    "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/ne_10m_admin_0_countries.geojson" && \
  curl -fL -o /app/immich/data/geodata/countryInfo.txt \
    "https://download.geonames.org/export/dump/countryInfo.txt" && \
  unzip \
    /tmp/cities500.zip -d \
    /app/immich/data/geodata && \
  date --iso-8601=seconds | tr -d "\n" > /app/immich/data/geodata/geodata-date.txt && \
  echo "**** cleanup media dependency build ****" && \
  apt-get remove -y --purge \
    autoconf \
    automake \
    aom-tools \
    bc \
    build-essential \
    cmake \
    git \
    libaom-dev \
    libbrotli-dev \
    libdav1d-dev \
    libde265-dev \
    libexif-dev \
    libexpat1-dev \
    libglib2.0-dev \
    libgsf-1-dev \
    libheif-dev \
    libhwy-dev \
    libjpeg-dev \
    liblcms2-dev \
    libopenjp2-7-dev \
    libltdl-dev \
    librsvg2-dev \
    libsharpyuv-dev \
    libspng-dev \
    libtiff-dev \
    libtool \
    libwebm-dev \
    libwebp-dev \
    libyuv-dev \
    make \
    meson \
    ninja-build \
    pkg-config \
    unzip && \
  apt-get autoremove -y --purge && \
  apt-get clean && \
  rm -rf \
    /etc/apt/sources.list.d/pgdg.list \
    /tmp/* \
    /usr/share/keyrings/pgdg-archive-keyring.gpg \
    /var/lib/apt/lists/* \
    /var/log/* \
    /var/tmp/* && \
  ldconfig /usr/local/lib

# =============================================================================
# build: install build deps, pnpm build server/web/cli/plugins
# =============================================================================
FROM media-deps AS build

ARG NODEJS_VERSION

COPY --from=mise /usr/local/bin/mise /usr/local/bin/mise
COPY --from=source /tmp/immich /tmp/immich

ENV \
  IMMICH_BUILD_DATA="/app/immich/data" \
  IMMICH_ENV="production" \
  IMMICH_MACHINE_LEARNING_URL="http://127.0.0.1:3003" \
  IMMICH_MEDIA_LOCATION="/photos" \
  MACHINE_LEARNING_CACHE_FOLDER="/config/machine-learning/models" \
  NVIDIA_DRIVER_CAPABILITIES="compute,video,utility" \
  TRANSFORMERS_CACHE="/config/machine-learning/models" \
  MISE_TRUSTED_CONFIG_PATHS="/tmp/immich/mise.toml:/tmp/immich/native/mise.toml" \
  MISE_DATA_DIR="/buildcache/mise" \
  MISE_DISABLE_TOOLS="flutter,rust" \
  NODE_OPTIONS="--max-old-space-size=8192" \
  RUSTUP_HOME="/usr/local/rustup" \
  CARGO_HOME="/usr/local/cargo" \
  PATH="/usr/local/cargo/bin:${PATH}"

WORKDIR /tmp/immich

RUN \
  NODEJS_MAJOR_VERSION=$(echo "${NODEJS_VERSION}" | cut -d '.' -f 1) && \
  NODEJS_VERSION="${NODEJS_VERSION}-1nodesource1" && \
  echo "**** setup repos ****" && \
  echo "deb [signed-by=/usr/share/keyrings/nodesource-repo.gpg] https://deb.nodesource.com/node_${NODEJS_MAJOR_VERSION}.x nodistro main" > /etc/apt/sources.list.d/node.list && \
  curl -s \
    "https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key" | \
    gpg --dearmor | tee /usr/share/keyrings/nodesource-repo.gpg >/dev/null && \
  echo "**** install packages ****" && \
  apt-get update && \
  apt-get install --no-install-recommends -y \
    build-essential \
    git \
    libcairo2-dev \
    libexif-dev \
    libexpat1-dev \
    libfontconfig-dev \
    libglib2.0-dev \
    libhwy-dev \
    libjpeg-dev \
    liblcms2-dev \
    libopenjp2-7-dev \
    libpango1.0-dev \
    libpng-dev \
    librsvg2-dev \
    libspng-dev \
    libwebp-dev \
    nasm \
    pkg-config \
    python3 && \
  apt-get install --no-install-recommends -y \
    nodejs="${NODEJS_VERSION}" && \
  echo "**** setup pnpm ****" && \
  npm install --global corepack@latest && \
  corepack enable pnpm && \
  echo "**** build plugins (mise) ****" && \
  mise install --locked && \
  mise //:plugins && \
  echo "**** build native core ****" && \
  MISE_DISABLE_TOOLS="flutter" mise --cd /tmp/immich/native install --locked rust && \
  cat /proc/sys/kernel/random/uuid | tr -d - > /etc/machine-id && \
  pnpm \
    --filter @immich/native-core \
    --frozen-lockfile \
    install && \
  pnpm \
    --filter @immich/native-core \
    build && \
  echo "**** build server ****" && \
  pnpm \
    --filter @immich/sdk \
    --filter @immich/plugin-sdk \
    --filter immich \
    --frozen-lockfile \
    install && \
  pnpm \
    --filter @immich/sdk \
    --filter @immich/plugin-sdk \
    --filter immich \
    build && \
  pnpm \
    --filter immich \
    --prod \
    --no-optional \
    deploy /app/immich/server && \
  echo "**** build web ****" && \
  pnpm \
    --filter @immich/sdk \
    --filter immich-web \
    --frozen-lockfile \
    --force install && \
  pnpm \
    --filter @immich/sdk \
    --filter immich-web \
    build && \
  echo "**** build CLI ****" && \
  pnpm \
    --filter @immich/sdk \
    --filter @immich/cli \
    --frozen-lockfile \
    install && \
  pnpm \
    --filter @immich/sdk \
    --filter @immich/cli \
    build && \
  pnpm \
    --filter @immich/cli \
    --prod \
    --no-optional \
    deploy /app/immich/cli && \
  echo "**** install core plugins ****" && \
  mkdir -p \
    /app/immich/data/plugins/immich-plugin-core \
    /app/immich/data/www && \
  cp -a \
    /tmp/immich/packages/plugin-core/dist \
    /app/immich/data/plugins/immich-plugin-core/dist && \
  cp -a \
    /tmp/immich/packages/plugin-core/manifest.json \
    /app/immich/data/plugins/immich-plugin-core/manifest.json && \
  cp -a \
    /tmp/immich/web/build/. \
    /app/immich/data/www && \
  echo "**** copy scripts ****" && \
  mkdir -p \
    /app/immich/machine-learning \
    /app/immich/server/bin && \
  cp -a \
    /tmp/immich/server/bin/get-cpus.sh \
    /tmp/immich/server/bin/immich-healthcheck \
    /tmp/immich/server/bin/start.sh \
    /app/immich/server/bin && \
  ln -s \
    ../../cli/bin/immich \
    /app/immich/server/bin/immich && \
  apt-get clean && \
  rm -rf \
    /etc/apt/sources.list.d/node.list \
    /usr/share/keyrings/nodesource-repo.gpg \
    /var/lib/apt/lists/*

# =============================================================================
# ml-python: shared Python environment for CPU and OpenVINO
# =============================================================================
FROM python:3.13-slim-trixie AS ml-python

ENV \
  VIRTUAL_ENV=/lsiopy \
  PATH="/lsiopy/bin:$PATH"

RUN \
  apt-get update && \
  apt-get install --no-install-recommends -y \
    g++ \
    git && \
  apt-get clean && \
  rm -rf \
    /var/lib/apt/lists/*

COPY --from=uv /uv /uvx /usr/local/bin/
WORKDIR /tmp/immich/machine-learning

RUN python3 -m venv --without-pip "${VIRTUAL_ENV}"

FROM ml-python AS ml-base
COPY --from=source /tmp/immich/machine-learning ./

# =============================================================================
# ml-base-cuda: upstream CUDA Python base
# =============================================================================
FROM python:3.13-slim-bookworm AS ml-base-cuda

ENV \
  VIRTUAL_ENV=/lsiopy \
  PATH="/lsiopy/bin:$PATH"

RUN \
  apt-get update && \
  apt-get install --no-install-recommends -y \
    g++ \
    git && \
  apt-get clean && \
  rm -rf \
    /var/lib/apt/lists/*

COPY --from=uv /uv /uvx /usr/local/bin/
WORKDIR /tmp/immich/machine-learning

RUN python3 -m venv --without-pip "${VIRTUAL_ENV}"
COPY --from=source /tmp/immich/machine-learning ./

# =============================================================================
# OpenVINO: build the ONNX Runtime wheel from its resolved dependencies
# =============================================================================
FROM ml-python AS openvino-requirements

COPY --from=source /tmp/immich/machine-learning/pyproject.toml /tmp/immich/machine-learning/uv.lock ./
# Exclude Immich's own version so app releases can reuse the compiled wheel.
RUN uv export --frozen --extra openvino --group onnxruntime-openvino-build \
    --no-dev --no-emit-project --no-header --format pylock.toml --output-file /pylock.toml --quiet

FROM ml-python AS openvino-wheel

ARG ONNXRUNTIME_VERSION
ARG IMMICH_MEDIA_BUILD_JOBS=4
ENV OpenVINO_DIR=${VIRTUAL_ENV}/lib/python3.13/site-packages/openvino/cmake \
    CCACHE_DIR=/ccache

COPY --from=openvino-requirements /pylock.toml /tmp/pylock.toml
RUN apt-get update && \
  apt-get install -y --no-install-recommends make patch cmake ccache patchelf && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/* && \
  git clone --depth 1 --branch "${ONNXRUNTIME_VERSION}" https://github.com/microsoft/onnxruntime /code/onnxruntime && \
  uv pip sync --no-progress /tmp/pylock.toml

WORKDIR /code/onnxruntime
RUN --mount=type=cache,target=/ccache \
    python tools/ci_build/build.py \
    --allow_running_as_root \
    --build_dir build \
    --config Release \
    --build_wheel \
    --update \
    --build \
    --parallel "${IMMICH_MEDIA_BUILD_JOBS}" \
    --cmake_extra_defines onnxruntime_BUILD_UNIT_TESTS=OFF \
    --skip_tests \
    --use_openvino CPU \
    --use_cache \
    --compile_no_warning_as_error \
    --no_telemetry

# Bundle OpenVINO beside its ONNX execution provider.
WORKDIR /code/onnxruntime/build/Release/dist
# hadolint ignore=SC2016
RUN wheel unpack onnxruntime_openvino-*.whl && \
    capi=$(echo onnxruntime_openvino-*/onnxruntime/capi) && \
    cp "${VIRTUAL_ENV}"/lib/python3.13/site-packages/openvino/libs/* "$capi" && \
    mv "$capi"/libopenvino_c.so.* "$capi/libopenvino_c.so" && \
    patchelf --set-rpath '$ORIGIN' --force-rpath "$capi/libonnxruntime_providers_openvino.so" && \
    wheel pack onnxruntime_openvino-*/ -d /opt

# =============================================================================
# ml-cpu: uv sync with cpu extras
# =============================================================================
FROM ml-base AS ml-cpu

RUN uv sync \
    --active \
    --frozen \
    --extra cpu \
    --no-dev \
    --no-editable \
    --no-install-project \
    --compile-bytecode \
    --no-progress

# =============================================================================
# runtime-base: shared final scaffolding for all variants
# =============================================================================
FROM media-deps AS runtime-base

ARG NODEJS_VERSION

LABEL org.opencontainers.image.authors="hydazz, martabal"

ENV \
  HOME="/config" \
  IMMICH_BUILD_DATA="/app/immich/data" \
  IMMICH_ENV="production" \
  IMMICH_MEDIA_LOCATION="/photos" \
  NODE_ENV="production" \
  NODE_OPTIONS="--max-old-space-size=8192" \
  PATH="${PATH}:/app/immich/server/bin" \
  XDG_CACHE_HOME="/tmp" \
  XDG_DATA_DIRS="/usr/lib/jellyfin-ffmpeg/share:/usr/local/share:/usr/share" \
  MAGICK_CONFIGURE_PATH="/etc/ImageMagick"

COPY --from=build /app/immich /app/immich
COPY --from=restic /usr/bin/restic /usr/local/bin/restic
COPY --from=restic-proxy /usr/local/bin/restic-proxy /usr/local/bin/restic-proxy

RUN \
  NODEJS_MAJOR_VERSION=$(echo "${NODEJS_VERSION}" | cut -d '.' -f 1) && \
  NODEJS_VERSION="${NODEJS_VERSION}-1nodesource1" && \
  echo "deb [signed-by=/usr/share/keyrings/nodesource-repo.gpg] https://deb.nodesource.com/node_${NODEJS_MAJOR_VERSION}.x nodistro main" \
    >/etc/apt/sources.list.d/node.list && \
  curl -s \
    "https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key" | \
    gpg --dearmor | tee /usr/share/keyrings/nodesource-repo.gpg >/dev/null && \
  apt-get update && \
  apt-get install --no-install-recommends -y \
    nodejs="${NODEJS_VERSION}" \
    pigz && \
  apt-get clean && \
  rm -rf \
    /etc/apt/sources.list.d/node.list \
    /usr/share/keyrings/nodesource-repo.gpg \
    /var/lib/apt/lists/*

RUN \
  echo "**** prevent core dumps ****" && \
  echo "hard core 0" >> /etc/security/limits.conf && \
  echo "fs.suid_dumpable 0" >> /etc/sysctl.conf && \
  echo 'ulimit -S -c 0 > /dev/null 2>&1' >> /etc/profile

COPY root/ /

EXPOSE 8080
VOLUME /config /photos /libraries

# =============================================================================
# runtime-ml: common ML environment without a backend or Python installation
# =============================================================================
FROM runtime-base AS runtime-ml

RUN apt-get update && \
  apt-get install --no-install-recommends -y ccache && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/*

ENV \
  IMMICH_MACHINE_LEARNING_URL="http://127.0.0.1:3003" \
  MACHINE_LEARNING_CACHE_FOLDER="/config/machine-learning/models" \
  MACHINE_LEARNING_MODEL_ARENA="false" \
  MACHINE_LEARNING_MODEL_REVISION="v2" \
  NVIDIA_DRIVER_CAPABILITIES="compute,video,utility" \
  PYTHONDONTWRITEBYTECODE="1" \
  PYTHONPATH="/app/immich/machine-learning" \
  PYTHONUNBUFFERED="1" \
  TRANSFORMERS_CACHE="/config/machine-learning/models" \
  CUDA_CACHE_PATH="/config/machine-learning/models/jit/cuda" \
  NEO_CACHE_DIR="/config/machine-learning/models/jit/neo"

# =============================================================================
# final-main: Ubuntu + ML (CPU)
# =============================================================================
FROM runtime-ml AS final-main

ENV DEVICE="cpu"

COPY --from=ml-cpu /usr/local/bin/python3 /usr/local/bin/python3
COPY --from=ml-cpu /usr/local/bin/python3.13 /usr/local/bin/python3.13
COPY --from=ml-cpu /usr/local/lib/python3.13 /usr/local/lib/python3.13
COPY --from=ml-cpu /usr/local/lib/libpython3.13.so /usr/local/lib/libpython3.13.so
COPY --from=ml-cpu /usr/local/lib/libpython3.13.so.1.0 /usr/local/lib/libpython3.13.so.1.0
COPY --from=ml-cpu /lsiopy /lsiopy
COPY --from=ml-cpu /tmp/immich/machine-learning /app/immich/machine-learning

RUN ldconfig /usr/local/lib

# =============================================================================
# final-noml: Ubuntu, no ML — drop s6 ML service
# =============================================================================
FROM runtime-base AS final-noml

ENV \
  IMMICH_MACHINE_LEARNING_ENABLED="false"

RUN rm -rf \
      /etc/s6-overlay/s6-rc.d/svc-machine-learning \
      /etc/s6-overlay/s6-rc.d/user/contents.d/svc-machine-learning \
      /etc/s6-overlay/s6-rc.d/svc-microservices/dependencies.d/svc-machine-learning

# =============================================================================
# ml-cuda: uv sync with cuda extras
# =============================================================================
FROM ml-base-cuda AS ml-cuda

RUN uv sync \
    --active \
    --frozen \
    --extra cuda \
    --no-dev \
    --no-editable \
    --no-install-project \
    --compile-bytecode \
    --no-progress

# =============================================================================
# final-cuda: Ubuntu + CUDA ML and runtime libs
# =============================================================================
FROM runtime-ml AS final-cuda

ENV \
  NVIDIA_VISIBLE_DEVICES="all" \
  DEVICE="cuda"

COPY --from=ml-cuda /usr/local/bin/python3 /usr/local/bin/python3
COPY --from=ml-cuda /usr/local/bin/python3.13 /usr/local/bin/python3.13
COPY --from=ml-cuda /usr/local/lib/python3.13 /usr/local/lib/python3.13
COPY --from=ml-cuda /usr/local/lib/libpython3.13.so /usr/local/lib/libpython3.13.so
COPY --from=ml-cuda /usr/local/lib/libpython3.13.so.1.0 /usr/local/lib/libpython3.13.so.1.0
COPY --from=ml-cuda /lsiopy /lsiopy
COPY --from=ml-cuda /tmp/immich/machine-learning /app/immich/machine-learning

RUN \
  echo "deb [signed-by=/usr/share/keyrings/cuda-archive-keyring.gpg] https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2204/x86_64/ /" \
    >/etc/apt/sources.list.d/cuda.list && \
  curl -s \
    "https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2204/x86_64/3bf863cc.pub" | \
    gpg --dearmor | tee /usr/share/keyrings/cuda-archive-keyring.gpg >/dev/null && \
  printf "Package: *\nPin: release l=NVIDIA CUDA\nPin-Priority: 600\n" \
    >/etc/apt/preferences.d/cuda && \
  apt-get update && \
  apt-get install --no-install-recommends -y \
    cuda-libraries-12-2=12.2.2-1 \
    cuda-nvtx-12-2=12.2.140-1 \
    libnccl2=2.19.3-1+cuda12.2 \
    libcudnn9-cuda-12=9.10.2.21-1 && \
  echo /usr/local/cuda-12.2/targets/x86_64-linux/lib > /etc/ld.so.conf.d/cuda.conf && \
  ldconfig && \
  apt-get clean && \
  rm -rf \
    /etc/apt/preferences.d/cuda \
    /etc/apt/sources.list.d/cuda.list \
    /usr/share/keyrings/cuda-archive-keyring.gpg \
    /var/lib/apt/lists/*

# =============================================================================
# ml-openvino: uv sync with openvino extras
# =============================================================================
FROM ml-base AS ml-openvino

COPY --from=openvino-wheel /opt/onnxruntime_openvino-*.whl /opt/

RUN uv sync \
    --active \
    --frozen \
    --extra openvino \
    --no-dev \
    --no-editable \
    --no-install-project \
    --compile-bytecode \
    --no-progress && \
  uv pip install --no-deps /opt/onnxruntime_openvino-*.whl

# =============================================================================
# final-openvino: Ubuntu + OpenVINO ML and Python 3.13
# =============================================================================
FROM runtime-ml AS final-openvino

ENV \
  DEVICE="openvino" \
  MACHINE_LEARNING_MODEL_ARENA="true"

COPY --from=ml-openvino /lsiopy /lsiopy
COPY --from=ml-openvino /usr/local/bin/python3 /usr/local/bin/python3
COPY --from=ml-openvino /usr/local/bin/python3.13 /usr/local/bin/python3.13
COPY --from=ml-openvino /usr/local/lib/python3.13 /usr/local/lib/python3.13
COPY --from=ml-openvino /usr/local/lib/libpython3.13.so /usr/local/lib/libpython3.13.so
COPY --from=ml-openvino /usr/local/lib/libpython3.13.so.1.0 /usr/local/lib/libpython3.13.so.1.0
COPY --from=ml-openvino /tmp/immich/machine-learning /app/immich/machine-learning

RUN ldconfig /usr/local/lib
