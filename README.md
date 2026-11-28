# Server Template

A set of Docker Compose stacks for setting up common server services: a reverse proxy, databases, object storage, and monitoring. Each service lives in its own folder and is started separately, so you only run what a given server needs.

## Contents

| Folder | Service | Image | Ports |
|---|---|---|---|
| [nginx/](nginx/) | Nginx reverse proxy / web server | `nginx:alpine` | 80, 443 |
| [db/postgres/](db/postgres/) | PostgreSQL 10 with tuned config and a backup script | `bitnami/postgresql:10` | 5432 |
| [db/redis/](db/redis/) | Redis with password auth | `redis:alpine3.19` | 6379 |
| [file/](file/) | MinIO S3-compatible object storage | `quay.io/minio/minio` | 9000 (API), 9090 (console) |
| [monitor/elk/](monitor/elk/) | Elasticsearch, Kibana, APM Server, Logstash (7.9.0) | `docker.elastic.co/*` | 9200, 9300, 5601, 8200, 5000 |
| [monitor/grafana/](monitor/grafana/) | Portainer, Prometheus, Grafana | `portainer-ce`, `prom/prometheus`, `grafana/grafana` | 91, 9090, 3000 |

## Requirements

- Docker Engine
- Docker Compose (v2 `docker compose` or v1 `docker-compose`)

## Quick start

1. Clone the repository onto the server.
2. Some stacks (`nginx`, `file`) join an external network named `devel_network`. Create it once:

   ```bash
   docker network create devel_network
   ```

3. Change the default credentials (see [Credentials](#credentials)).
4. Start the stack you need from its folder:

   ```bash
   cd db/postgres
   docker compose up -d
   ```

Data is stored in bind mounts under each stack's folder (for example `db/postgres/data/`), so it survives container restarts and re-creation.

## Services

### Nginx

[nginx/docker-compose.yml](nginx/docker-compose.yml) runs Nginx on ports 80 and 443 on the `devel_network` network, so it can proxy to other containers on that network by container name (for example `http://minio:9000`).

To use a custom config, create `nginx/nginx.conf` and uncomment the volume line:

```yaml
volumes:
  - ./nginx.conf:/etc/nginx/nginx.conf
```

> With every volume line commented out, the empty `volumes:` key makes Compose fail to parse the file. Either uncomment a volume or remove the `volumes:` key.

### PostgreSQL

[db/postgres/docker-compose.yml](db/postgres/docker-compose.yml) runs PostgreSQL 10 (Bitnami image). Data is stored in `db/postgres/data/pgsql`.

[pg_custom.conf](db/postgres/pg_custom.conf) is mounted into the server's `conf.d` and overrides the defaults. Notable settings:

| Setting | Value |
|---|---|
| `max_connections` | 800 |
| `shared_buffers` | 2000MB |
| `effective_cache_size` | 1536MB |
| `work_mem` | 1747kB |
| `statement_timeout` | 10s |

The header says the values were generated for a 2 GB RAM / 1 CPU machine, but `shared_buffers` and `max_connections` are set higher than that profile suggests. Review them against the real server's memory before going to production.

**Backups.** [backup.sh](db/postgres/backup.sh) runs `pg_dump` inside the `pgsql` container and writes `backup_data/<database>_<timestamp>.sql`.

1. Edit `username`, `database_name`, and `password` at the top of the script.
2. Create the output folder and run it from `db/postgres/`:

   ```bash
   mkdir -p backup_data
   bash backup.sh
   ```

The script uses `docker exec -it`, which needs a terminal. To run it from cron, change `-it` to `-i`.

### Redis

[db/redis/docker-compose.yml](db/redis/docker-compose.yml) runs Redis with data persisted in `db/redis/data`. The password is set by `requirepass` in [redis.conf](db/redis/redis.conf).

> The container starts Redis with `/usr/local/etc/redis/redis.conf`, but the volume that mounts that file is commented out. Uncomment it, or Redis will not start:
>
> ```yaml
> volumes:
>   - ./data:/data
>   - ./redis.conf:/usr/local/etc/redis/redis.conf
> ```

### MinIO

[file/docker-compose.yml](file/docker-compose.yml) runs MinIO on the `devel_network` network.

- S3 API: `http://<host>:9000`
- Web console: `http://<host>:9090`
- Data: `file/data`

### ELK stack

[monitor/elk/docker-compose.yml](monitor/elk/docker-compose.yml) runs a single-node Elastic 7.9.0 stack:

| Service | Port | Purpose |
|---|---|---|
| Elasticsearch | 9200, 9300 | Search and storage, 4 GB heap |
| Kibana | 5601 | UI |
| APM Server | 8200 | Application performance monitoring |
| Logstash | 5000 (TCP) | Log ingestion |

[logstash.conf](monitor/elk/logstash.conf) accepts logs over TCP on port 5000 and writes them to daily `logs-YYYY.MM.dd` indices.

Elasticsearch needs at least 4 GB of free memory for its heap (set by `ES_JAVA_OPTS`). On Linux hosts it also usually needs:

```bash
sudo sysctl -w vm.max_map_count=262144
```

Disk watermarks are set to 85% / 90% / 95%. At 95% disk usage Elasticsearch makes indices read-only, so watch free space on log servers.

### Grafana, Prometheus, Portainer

[monitor/grafana/docker-compse.yml](monitor/grafana/docker-compse.yml) (note the filename spelling) runs:

| Service | Port | Notes |
|---|---|---|
| Portainer | 91 | Docker management UI, mounts the Docker socket |
| Prometheus | `10.10.0.6:9090` | Bound to a private IP; change it to your server's IP. Keeps 60 days of metrics |
| Grafana | 3000 | Sign-up disabled. SMTP options are commented out in the file |

Because of the filename, start it with `-f`:

```bash
cd monitor/grafana
docker compose -f docker-compse.yml up -d
```

Before starting:

- Create `data/prometheus/config/prometheus.yml`; Prometheus will not start without it.
- Prometheus links to `cadvisor` and `node-exporter`, which are not defined in this file. Add those services or remove the `links:` entries.

## Credentials

Every stack ships with placeholder or default credentials. Change all of them before deploying, and avoid committing real values to the repository.

| File | What to change |
|---|---|
| [db/postgres/docker-compose.yml](db/postgres/docker-compose.yml) | `POSTGRESQL_USERNAME`, `POSTGRESQL_PASSWORD` |
| [db/postgres/backup.sh](db/postgres/backup.sh) | `username`, `database_name`, `password` |
| [db/redis/redis.conf](db/redis/redis.conf) | `requirepass` |
| [file/docker-compose.yml](file/docker-compose.yml) | `MINIO_ROOT_USER`, `MINIO_ROOT_PASSWORD` |
| [monitor/grafana/docker-compse.yml](monitor/grafana/docker-compse.yml) | `GF_SECURITY_ADMIN_PASSWORD` |

The ELK stack has no authentication configured. Do not expose ports 9200, 5601, 8200, or 5000 to the public internet; restrict them with a firewall or put them behind the Nginx proxy.

## Repository layout

```
.
├── db/
│   ├── postgres/   docker-compose.yml, pg_custom.conf, backup.sh
│   └── redis/      docker-compose.yml, redis.conf
├── file/           docker-compose.yml (MinIO)
├── monitor/
│   ├── elk/        docker-compose.yml, logstash.conf
│   └── grafana/    docker-compse.yml
└── nginx/          docker-compose.yml
```
