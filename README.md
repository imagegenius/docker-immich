# [imagegenius/immich](https://github.com/imagegenius/docker-immich)

[![GitHub Release](https://img.shields.io/github/release/imagegenius/docker-immich.svg?color=007EC6&labelColor=555555&logoColor=ffffff&style=for-the-badge&logo=github)](https://github.com/imagegenius/docker-immich/releases)
[![GitHub Package Repository](https://shields.io/badge/GitHub%20Package-blue?logo=github&logoColor=ffffff&style=for-the-badge)](https://github.com/imagegenius/docker-immich/packages)

Immich is a high performance self-hosted photo and video backup solution.

[![immich](https://raw.githubusercontent.com/immich-app/immich/main/design/immich-logo-inline-dark.png)](https://immich.app/)

## Variants

| Tag        | Description                         | Platforms    |
| ---------- | ----------------------------------- | ------------ |
| `latest`   | Ubuntu + ML (CPU)                   | amd64, arm64 |
| `noml`     | Ubuntu, ML disabled (smaller image) | amd64, arm64 |
| `cuda`     | Ubuntu + ML with NVIDIA CUDA        | amd64        |
| `openvino` | Ubuntu + ML with Intel OpenVINO     | amd64        |

Pin a specific upstream Immich release with the semver tag, optionally with the variant suffix:

```
ghcr.io/imagegenius/immich:4.0.0
ghcr.io/imagegenius/immich:4.0.0-cuda
```

## Requirements

- PostgreSQL 14-19 with [VectorChord](https://github.com/tensorchord/VectorChord). The [Immich PostgreSQL image](https://github.com/immich-app/base-images/pkgs/container/postgres) includes the extension.
- **Valkey/Redis**: External or via docker mod (see below). SSL Postgres via `DB_URL`.

### Docker Mod for Redis

- Set `DOCKER_MODS=imagegenius/mods:universal-redis`
- Set `REDIS_HOSTNAME=localhost`

## Usage

### Docker Compose

This example uses PostgreSQL 19 for new installations. Existing databases can stay on their current major version. Follow the [Immich migration guide](https://immich.app/blog/v4-migration) before changing PostgreSQL versions.

```yaml
---
services:
  immich:
    image: ghcr.io/imagegenius/immich:latest
    container_name: immich
    environment:
      - PUID=1000
      - PGID=1000
      - TZ=Etc/UTC
      - DB_HOSTNAME=postgres
      - DB_USERNAME=postgres
      - DB_PASSWORD=postgres
      - DB_DATABASE_NAME=immich
      - REDIS_HOSTNAME=valkey
      - DB_PORT=5432 #optional
      - REDIS_PORT=6379 #optional
      - REDIS_PASSWORD= #optional
      - SERVER_HOST=0.0.0.0 #optional
      - SERVER_PORT=8080 #optional
      - MACHINE_LEARNING_HOST=0.0.0.0 #optional
      - MACHINE_LEARNING_PORT=3003 #optional
      - MACHINE_LEARNING_WORKERS=1 #optional
      - MACHINE_LEARNING_WORKER_TIMEOUT=120 #optional
    volumes:
      - ./appdata:/config
      - ./cache:/cache #optional
      - ./photos:/photos
      - ./libraries:/libraries #optional
    ports:
      - 8080:8080
    restart: unless-stopped

  valkey:
    image: valkey/valkey:8-bookworm
    container_name: valkey

  postgres:
    image: ghcr.io/immich-app/postgres:19-vectorchord1.5.0
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: immich
      # Uncomment if not on SSDs:
      # DB_STORAGE_TYPE: 'HDD'
    volumes:
      - postgres:/var/lib/postgresql

volumes:
  postgres:
```

## Parameters

| Parameter                                | Function                                                                                     |
| ---------------------------------------- | -------------------------------------------------------------------------------------------- |
| `-p 8080`                                | WebUI Port                                                                                   |
| `-e PUID=1000`                           | UID for permissions — see below                                                              |
| `-e PGID=1000`                           | GID for permissions — see below                                                              |
| `-e TZ=Etc/UTC`                          | Timezone, see [this list](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones#List) |
| `-e DB_HOSTNAME=postgres`                | PostgreSQL host                                                                              |
| `-e DB_USERNAME=postgres`                | PostgreSQL username                                                                          |
| `-e DB_PASSWORD=postgres`                | PostgreSQL password                                                                          |
| `-e DB_DATABASE_NAME=immich`             | PostgreSQL database                                                                          |
| `-e REDIS_HOSTNAME=valkey`               | Redis/Valkey host                                                                            |
| `-e DB_PORT=5432`                        | PostgreSQL port                                                                              |
| `-e REDIS_PORT=6379`                     | Redis port                                                                                   |
| `-e REDIS_PASSWORD=`                     | Redis password                                                                               |
| `-e SERVER_HOST=0.0.0.0`                 | Immich server bind host                                                                      |
| `-e SERVER_PORT=8080`                    | Immich server port                                                                           |
| `-e MACHINE_LEARNING_HOST=0.0.0.0`       | ML server bind host                                                                          |
| `-e MACHINE_LEARNING_PORT=3003`          | ML server port                                                                               |
| `-e MACHINE_LEARNING_WORKERS=1`          | ML worker count                                                                              |
| `-e MACHINE_LEARNING_WORKER_TIMEOUT=120` | ML worker timeout                                                                            |
| `-v /config`                             | App config; ML model cache (~1.5GB with defaults)                                            |
| `-v /cache`                              | Optional server cache on fast local storage                                                  |
| `-v /photos`                             | Immich photo library                                                                         |
| `-v /libraries`                          | External libraries to track                                                                  |

## Machine learning

Set `IMMICH_CONFIG_MACHINE_LEARNING_ENABLED=false` to disable ML. To use remote ML, set `IMMICH_CONFIG_MACHINE_LEARNING_URLS` to a comma-separated list of endpoints. The bundled service runs only when the list includes its local URL (default `http://127.0.0.1:3003`). With `noml`, also set `IMMICH_CONFIG_MACHINE_LEARNING_ENABLED=true` to enable remote ML.

## Hardware Acceleration

### Intel (QSV / OpenVINO)

- Mount `/dev/dri` into the container (`--device=/dev/dri:/dev/dri`).
- For OpenVINO, verify [CPU support](https://docs.openvino.ai/2024/about-openvino/system-requirements.html); also add `--device-cgroup-rule='c 189:* rmw' -v /dev/bus/usb:/dev/bus/usb`.

### NVIDIA (CUDA)

1. Install the [NVIDIA container toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html).
2. Run with `--runtime=nvidia -e NVIDIA_VISIBLE_DEVICES=all` or `--gpus=all`.

## Existing Libraries

- Mount the library folder at `/libraries` (or `/libraries/<user>` for multi-user).
- In Immich admin settings, register `/libraries` (or per-user) as an external path.
- In account settings, add a library pointing to `/libraries` or `/libraries/<user>`.

## User / Group IDs & umask

Set `PUID=1000` `PGID=1000` to match volume ownership on the host (`id user` to find yours). Optionally `UMASK=022` (works subtractively, not additively).

## Updating

```bash
docker pull ghcr.io/imagegenius/immich:latest
docker stop immich && docker rm immich
# recreate with the same docker run parameters
docker image prune  # optional: remove dangling images
```

Or with compose: `docker compose pull && docker compose up -d`.

## Support

- Issues: <https://github.com/imagegenius/docker-immich/issues>
- Immich: <https://immich.app>

## How this image is built

This repo is built with GitHub Actions, based on the workflow shape from [home-operations/containers](https://github.com/home-operations/containers).

- The container starts from [linuxserver/docker-baseimage-ubuntu](https://github.com/linuxserver/docker-baseimage-ubuntu).
- Immich's upstream media dependency scripts run in this Dockerfile, then the app and variant stages build on top.
- Variants are selected by [`docker-bake.hcl`](docker-bake.hcl).
- s6-overlay bits live under [`root/`](root).
- Renovate tracks the Immich version. [Build inputs](.github/scripts/upstream-inputs.sh) are read from that release at build time.
