# QueueForge Deployment

QueueForge is a three-service system fronted by a single reverse proxy. Only the
proxy is exposed to the outside world; every other service is reachable solely on
internal Docker networks, by service name.

## Architecture

```
                         Internet
                            |
                      :80 / :443
                            |
                   +------------------+
                   |      proxy       |   nginx
                   |  (edge network)  |
                   +--------+---------+
                       /           \
             /  ->  client     /api  ->  api
                   |                       |
          +----------------+      +------------------+
          |     client     |      |       api        |   Spring Boot
          | Angular :4000  |      |   :8080 (health  |
          | (edge)         |      |   /actuator)     |
          +----------------+      +---------+--------+
                                    (edge + backend)
                                            |
                 +--------------------------+--------------------------+
                 |                |                 |                  |
          +-------------+  +-------------+  +-------------+     +---------------+
          |  postgres   |  |    redis    |  |    kafka    |     |    worker     |
          |  :5432      |  |  :6379      |  |  :9092      |     |  Python :8000 |
          | (backend)   |  | (backend)   |  | (backend +  |     |  (backend)    |
          +-------------+  +-------------+  |   broker)   |     +---------------+
                                           +------+------+
                                                  |
                                           +-------------+
                                           | zookeeper   |
                                           |  :2181      |
                                           | (broker)    |
                                           +-------------+
```

## Services and ports

| Service   | Image                                              | Internal port | Published |
| --------- | -------------------------------------------------- | ------------- | --------- |
| proxy     | nginx                                              | 80 / 443      | 80, 443   |
| api       | built from `./Dockerfile` (`ghcr.io/.../queueforge`) | 8080        | none      |
| client    | `ghcr.io/imranfarooq-dev/queueforgeclient:latest`  | 4000          | none      |
| worker    | `ghcr.io/imranfarooq-dev/queueforgeworker:latest`  | 8000          | none      |
| postgres  | postgres                                           | 5432          | none      |
| redis     | redis                                              | 6379          | none      |
| kafka     | confluentinc/cp-kafka                              | 9092          | none      |
| zookeeper | confluentinc/cp-zookeeper                          | 2181          | none      |

## Network topology

Three bridge networks isolate traffic by concern:

| Network   | Members                                | Purpose                                   |
| --------- | -------------------------------------- | ----------------------------------------- |
| `edge`    | proxy, api, client                     | Public-facing HTTP, terminated at proxy   |
| `backend` | api, worker, postgres, redis, kafka    | Application-to-datastore traffic          |
| `broker`  | kafka, zookeeper                       | Kafka's internal coordination             |

### Internal communication

- The **proxy** is the only service that publishes ports (80/443). Everything
  else is unreachable from the host; there are no `5432`, `6379`, `9092` or `2181`
  mappings. This shrinks the attack surface to a single entry point.
- Services find each other by **service name** over the Docker networks:
  the api connects to `postgres:5432`, `redis:6379` and `kafka:9092`; the worker
  does the same; kafka reaches `zookeeper:2181`; the proxy forwards to
  `client:4000` and `api:8080`.
- The proxy routes `/` to the client and `/api/` to the api (stripping the `/api`
  prefix), and exposes `/healthz` for its own container health check. WebSocket
  upgrade headers are forwarded so the api's STOMP endpoint works through the proxy.
- `api` and `client` share the `edge` network so the proxy can reach both; `api`
  also sits on `backend` for its datastores. `kafka` bridges `backend` (so the api
  and worker can produce/consume) and `broker` (so it alone talks to zookeeper).
- Every service declares a health check, and dependants wait on
  `depends_on: condition: service_healthy`, so start-up ordering is correct:
  zookeeper → kafka → api/worker → proxy.

## Required GitHub secrets

### Publishing (`.github/workflows/docker-publish.yml`)

Runs on manual `workflow_dispatch` and on `v*` tags. Builds the api image and pushes
`ghcr.io/imranfarooq-dev/queueforge:latest` and `:<sha>` with the built-in
`GITHUB_TOKEN` — **no secret to add**. Confirm the repo has *Settings → Actions →
Workflow permissions → Read and write* enabled so the token may write packages.

To publish on every push to `main` instead, add a `push: branches: [main]` trigger
back to this workflow once the image build has been confirmed green (run
`docker build -t queueforge:ci .` locally, or trigger the workflow once by hand).

### Deploy (`.github/workflows/deploy.yml`)

Runs on push to `main` and on manual `workflow_dispatch`, on a **self-hosted
runner** on the target Mac — not over SSH. It logs in to GHCR with the built-in
`GITHUB_TOKEN`, then runs `docker compose pull && docker compose up -d` and prunes
dangling images, in the runner's working directory.

**No deploy secrets to add.** The job reuses `GITHUB_TOKEN` (needs
`packages: read`, already declared on the job). The only setup is registering the
runner — see `RUNNER-SETUP.md`. Until the runner is online, deploy jobs queue and
wait (and newer pushes cancel older waiting runs via `concurrency`); a waiting or
cancelled job never shows as a failure.

## Local commands

```bash
cp .env.example .env     # fill in DB_PASSWORD and friends
make build               # build the api image
make up                  # start the full stack (creates .env if missing)
make ps                  # service status
make logs                # follow logs
make down                # stop and remove containers
make deploy              # dispatch the gated production deploy (needs gh)
```

Equivalent compose commands:

```bash
docker compose config          # validate the compose file
docker compose build api       # build the api image
docker compose up -d           # start everything
docker compose pull            # pull client/worker/infra images
docker compose down            # tear down
```

The app is served at `http://localhost/` once the proxy and its dependencies
report healthy; the api is reachable at `http://localhost/api/` and its health
probe at `http://localhost/api/actuator/health`.

## TLS

The proxy publishes `443` to match the shared contract. Terminating TLS there
means mounting certificates into the proxy container and adding a `listen 443 ssl`
server block to `deploy/nginx/nginx.conf`; until then only port `80` serves
traffic.
