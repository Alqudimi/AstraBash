# docker — Docker Operations

The `docker` module provides high-level wrappers around Docker CLI commands for container lifecycle management, image operations, network management, and Compose workflows.

```bash
ab::import docker
```

**Requires:** `docker` in `$PATH` and Docker daemon running.

---

## Prerequisites

```bash
# Check Docker is available
ab::docker::available || ab::log::fatal "Docker not found or daemon not running"

ab::log::info "Docker version: $(ab::docker::version)"
ab::log::info "API version: $(ab::docker::api_version)"
```

---

## Container Lifecycle

### `ab::docker::run IMAGE [OPTIONS] [CMD...]`

Run a container.

```bash
ab::docker::run nginx
ab::docker::run ubuntu:22.04 --rm bash -c "echo hello"
ab::docker::run myapp:latest \
  --name myapp-1 \
  --port 8080:80 \
  --env APP_ENV=production \
  --volume /data:/app/data \
  --detach
```

**Options:**
- `--name NAME` — container name
- `--port HOST:CONTAINER` — port mapping
- `--env KEY=VALUE` — environment variable
- `--volume SRC:DST` — volume mount
- `--detach` — run in background (returns container ID)
- `--rm` — remove container on exit
- `--network NETWORK` — connect to network
- `--memory LIMIT` — memory limit (e.g. `512m`)
- `--cpus NUM` — CPU limit

### `ab::docker::start NAME_OR_ID`

Start a stopped container.

```bash
ab::docker::start myapp-1
```

### `ab::docker::stop NAME_OR_ID [TIMEOUT]`

Stop a container gracefully. Default timeout: 10s.

```bash
ab::docker::stop myapp-1
ab::docker::stop myapp-1 30   # wait up to 30s
```

### `ab::docker::restart NAME_OR_ID`

Restart a container.

```bash
ab::docker::restart myapp-1
```

### `ab::docker::rm NAME_OR_ID [--force]`

Remove a container.

```bash
ab::docker::rm myapp-1
ab::docker::rm myapp-1 --force   # kill and remove
```

### `ab::docker::kill NAME_OR_ID [SIGNAL]`

Send a signal to a container. Default: SIGTERM.

```bash
ab::docker::kill myapp-1
ab::docker::kill myapp-1 SIGHUP
```

---

## Container Queries

### `ab::docker::exists NAME_OR_ID`

Exit 0 if container exists (any state).

```bash
ab::docker::exists myapp-1 || ab::log::fatal "Container not found"
```

### `ab::docker::is_running NAME_OR_ID`

Exit 0 if container is running.

```bash
if ! ab::docker::is_running myapp-1; then
  ab::log::warn "Container not running — starting"
  ab::docker::start myapp-1
fi
```

### `ab::docker::status NAME_OR_ID`

Print container status: `running`, `stopped`, `exited`, `paused`, etc.

```bash
STATUS="$(ab::docker::status myapp-1)"
```

### `ab::docker::id NAME`

Print the container ID for a named container.

```bash
CID="$(ab::docker::id myapp-1)"
```

### `ab::docker::ip NAME_OR_ID [NETWORK]`

Print the container's IP address.

```bash
IP="$(ab::docker::ip myapp-1)"
```

### `ab::docker::port NAME_OR_ID [CONTAINER_PORT]`

Print port mappings.

```bash
ab::docker::port myapp-1          # all mappings
ab::docker::port myapp-1 80       # mapping for container port 80
```

### `ab::docker::list [--all] [--filter FILTER]`

List containers.

```bash
ab::docker::list                         # running containers
ab::docker::list --all                   # all containers
ab::docker::list --filter "name=myapp"
```

---

## Logs & Exec

### `ab::docker::logs NAME_OR_ID [OPTIONS]`

Fetch container logs.

```bash
ab::docker::logs myapp-1
ab::docker::logs myapp-1 --tail 100
ab::docker::logs myapp-1 --follow
ab::docker::logs myapp-1 --since 1h
```

### `ab::docker::exec NAME_OR_ID CMD [ARGS...]`

Execute a command in a running container.

```bash
ab::docker::exec myapp-1 ls /app
ab::docker::exec myapp-1 bash -c "cat /etc/hostname"
```

### `ab::docker::exec_interactive NAME_OR_ID CMD [ARGS...]`

Execute an interactive command (allocates TTY).

```bash
ab::docker::exec_interactive myapp-1 bash
```

### `ab::docker::copy SRC DEST`

Copy files between host and container.

```bash
# Host → container
ab::docker::copy /local/config.yml "myapp-1:/app/config.yml"

# Container → host
ab::docker::copy "myapp-1:/app/data" /local/backup/
```

---

## Image Management

### `ab::docker::pull IMAGE [TAG]`

Pull an image.

```bash
ab::docker::pull nginx
ab::docker::pull ubuntu 22.04
```

### `ab::docker::build PATH [OPTIONS]`

Build an image.

```bash
ab::docker::build .
ab::docker::build . --tag myapp:latest --tag myapp:1.0.0
ab::docker::build . --file Dockerfile.prod --no-cache
```

### `ab::docker::push IMAGE [TAG]`

Push an image to a registry.

```bash
ab::docker::push myapp:latest
ab::docker::push registry.example.com/myapp:v1.0.0
```

### `ab::docker::tag SRC_IMAGE DEST_IMAGE`

Tag an image.

```bash
ab::docker::tag myapp:latest registry.example.com/myapp:v1.0.0
```

### `ab::docker::image_exists IMAGE [TAG]`

Exit 0 if image exists locally.

```bash
ab::docker::image_exists myapp:latest || ab::docker::pull myapp latest
```

### `ab::docker::rmi IMAGE [--force]`

Remove an image.

```bash
ab::docker::rmi myapp:old
```

### `ab::docker::images [FILTER]`

List images.

```bash
ab::docker::images
ab::docker::images "myapp"
```

---

## Docker Compose

### `ab::docker::compose_up [OPTIONS]`

Start services defined in `docker-compose.yml`.

```bash
ab::docker::compose_up
ab::docker::compose_up --detach
ab::docker::compose_up --build
ab::docker::compose_up --scale web=3
```

### `ab::docker::compose_down [OPTIONS]`

Stop and remove services.

```bash
ab::docker::compose_down
ab::docker::compose_down --volumes   # also remove volumes
```

### `ab::docker::compose_logs [SERVICE] [OPTIONS]`

View Compose service logs.

```bash
ab::docker::compose_logs
ab::docker::compose_logs web --tail 100
```

### `ab::docker::compose_exec SERVICE CMD [ARGS...]`

Execute in a Compose service container.

```bash
ab::docker::compose_exec web npm run migrate
ab::docker::compose_exec db psql -U postgres
```

---

## Networks & Volumes

### `ab::docker::network_create NAME [OPTIONS]`

Create a network.

```bash
ab::docker::network_create myapp-net
ab::docker::network_create myapp-net --driver overlay
```

### `ab::docker::network_rm NAME`

Remove a network.

### `ab::docker::volume_create NAME`

Create a volume.

```bash
ab::docker::volume_create app-data
```

### `ab::docker::volume_rm NAME`

Remove a volume.

---

## Cleanup

### `ab::docker::prune [--all]`

Remove stopped containers and dangling images.

```bash
ab::docker::prune
ab::docker::prune --all   # also remove unused images
```

### `ab::docker::system_prune [--volumes]`

Remove everything unused.

```bash
ab::docker::system_prune --volumes
```

---

## Production Example: Zero-Downtime Deployment

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import docker log retry

SERVICE="myapp"
IMAGE="registry.example.com/myapp"
TAG="${1:-latest}"
HEALTH_URL="http://localhost:8080/health"

ab::log::section "Deploying ${SERVICE}:${TAG}"

# Build and push
ab::log::info "Building image..."
ab::docker::build . --tag "${IMAGE}:${TAG}" --no-cache
ab::docker::push "${IMAGE}:${TAG}"

# Pull on target (would be a remote command in real scenario)
ab::docker::pull "${IMAGE}" "${TAG}"

# Stop old container
if ab::docker::is_running "${SERVICE}"; then
  ab::log::info "Stopping old container..."
  ab::docker::stop "${SERVICE}" 30
  ab::docker::rm "${SERVICE}"
fi

# Start new container
ab::log::info "Starting new container..."
ab::docker::run "${IMAGE}:${TAG}" \
  --name "${SERVICE}" \
  --port 8080:80 \
  --env APP_ENV=production \
  --detach

# Wait for health check
ab::log::info "Waiting for health check..."
ab::retry::run --max 20 --delay 3 ab::http::get "${HEALTH_URL}"

ab::log::success "Deployment complete: ${SERVICE}:${TAG}"
```

---

## See Also

- [http module](../index.md#http) — health check calls
- [retry module](retry.md) — retry logic for container startup
- [log module](../index.md#log) — deployment logging
