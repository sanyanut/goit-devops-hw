# goit-devops-hw

## lesson-4: Django + PostgreSQL + Nginx in Docker

```
.
├── app/                 # Django project (config/) + app (core/)
│   ├── Dockerfile       # python:3.12-slim, installs requirements.txt, runs Django server
│   ├── entrypoint.sh    # runs migrations + collectstatic before the server starts
│   └── requirements.txt
├── nginx/nginx.conf     # reverse proxy -> http://django:8000
└── docker-compose.yml   # services: web, db, nginx
```

### Run

```bash
cp .env.example .env   # optional, defaults are built into docker-compose.yml
docker compose up -d --build
```

Open http://localhost — the page shows the PostgreSQL version, which confirms
the Django -> PostgreSQL connection works. Requests go through Nginx (port 80)
to the `web` service, reachable inside the network under the alias `django`.

### Stop

```bash
docker compose down        # keep DB data
docker compose down -v     # also remove the postgres_data volume
```

## final-project

Фінальний проєкт (AWS, Terraform, EKS, RDS, Jenkins, Argo CD, Prometheus, Grafana) — у каталозі [Project](Project/README.md).
