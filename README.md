# Outline on AWS ECS Fargate

Deploying [Outline](https://github.com/outline/outline), an open-source team knowledge base, to AWS ECS Fargate using Docker, Terraform and GitHub Actions.

## Project overview

TODO: what gets deployed, the main AWS services used, and the link to the live app.

## Demo

TODO: screenshot or recording of the app running over HTTPS on the custom domain.

## Architecture

TODO: diagram showing the VPC, subnets, ALB, ECS, ECR, ACM and how they connect.

## Local setup

> **Local development only.** The root `docker-compose.yml` runs Outline and its dependencies on your machine so the app can be explored before it is deployed. It is not used on AWS.

### Prerequisites

- Docker with Compose v2 (Docker Desktop on Windows/macOS, or Docker Engine on Linux)
- `openssl`, to generate secrets

### What runs

| Service | Image | Purpose | Host URL |
|---|---|---|---|
| outline | `outlinewiki/outline` | The app | http://localhost:3000 |
| postgres | `postgres:18.7-alpine3.24` | Database | not published |
| valkey | `valkey/valkey:9.1.4-alpine3.24` | Cache and queues (Redis-compatible) | not published |
| mailpit | `axllent/mailpit:v1.34` | Catches sign-in emails | http://localhost:8025 |

Images are pinned by digest in `docker-compose.yml`.

### Steps

1. Create your env file from the template:

   ```bash
   cp docker.env.example docker.env
   ```

2. Generate the two secrets and paste each into `docker.env` (`SECRET_KEY` and `UTILS_SECRET`):

   ```bash
   openssl rand -hex 32
   ```

   `docker.env` is gitignored. Never commit it.

3. Start the stack:

   ```bash
   docker compose up -d
   docker compose ps
   ```

4. Check the app is healthy:

   ```bash
   curl -i http://localhost:3000/_health   # expect HTTP 200
   ```

5. Open http://localhost:3000 and create the workspace. To sign in later, enter your email address and open the sign-in link from the Mailpit inbox at http://localhost:8025.

### How local differs from AWS

| | Local | AWS |
|---|---|---|
| File storage | Local disk (`FILE_STORAGE=local`, named volume) | S3 |
| Sign-in | Email magic link, caught by Mailpit | Cognito (OIDC) |
| HTTPS | None, plain HTTP on port 3000 | ALB with an ACM certificate |
| Database and cache | Containers | Managed services |
| Secrets | `docker.env` file | Secrets Manager |

### Troubleshooting

| Symptom | Check |
|---|---|
| Outline container exits | `docker compose ps -a outline` and `docker compose logs outline`. An invalid `SECRET_KEY` (must be 64 hex characters) is the usual cause. |
| Port already in use | Another program holds 3000 or 8025. On Windows: `netstat.exe -ano \| grep ':3000 '` |
| No email in Mailpit | `docker compose logs outline \| grep -i mail`. `SMTP_HOST` and `SMTP_FROM_EMAIL` must both be set. |
| Changes to `docker.env` ignored | Env files are read when a container is created. Run `docker compose up -d` again. |

### Stop and clean up

```bash
docker compose down        # stop and remove containers, keep data
docker compose down -v     # also delete the database and uploaded files
```

## Project structure

```
app/                  Outline source, as provided (not modified)
docker-compose.yml    Local development stack
docker.env.example    Template for local environment variables
```

TODO: add `Dockerfile`, `bootstrap/`, `infra/` and `.github/workflows/` as they are built.

## CI/CD

TODO: pipeline overview and screenshots of each workflow passing.
