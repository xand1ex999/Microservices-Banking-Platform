# Distributed Banking Microservices Platform
![Java](https://img.shields.io/badge/Java-21-orange)
![Spring Boot](https://img.shields.io/badge/Spring_Boot-3.3.5-green)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-blue)
![Apache Kafka](https://img.shields.io/badge/Apache_Kafka-black)
![Resilience4j](https://img.shields.io/badge/Resilience4j-red)
![Micrometer](https://img.shields.io/badge/Micrometer-orange)
![OpenTelemetry](https://img.shields.io/badge/OpenTelemetry-blue)
![Jaeger](https://img.shields.io/badge/Jaeger-66C2A5)
![Prometheus](https://img.shields.io/badge/Prometheus-orange)
![Grafana](https://img.shields.io/badge/Grafana-F46800)
![Docker](https://img.shields.io/badge/Docker-2496ED)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-2088FF)
![AWS](https://img.shields.io/badge/AWS-EC2_%C2%B7_ALB_%C2%B7_RDS_%C2%B7_ECR-FF9900)
![Terraform](https://img.shields.io/badge/Terraform-844FFF)
![Swagger](https://img.shields.io/badge/Swagger-OpenAPI-85EA2D)

A banking microservices platform deployed end to end on AWS. Terraform provisions a multi-AZ VPC with an Application Load Balancer, EC2 servers in private subnets, RDS PostgreSQL, and Kafka; GitHub Actions ships SHA-tagged images to ECR through OIDC and rolls them out one server at a time with zero downtime. It demonstrates distributed systems, event-driven communication, observability, and infrastructure as code.

## Architecture

```mermaid
flowchart TB
    Client["Client / Internet"]
    GH["GitHub Actions<br/>test → build → rolling deploy"]
    ECR[("Amazon ECR<br/>images tagged by commit SHA")]
    SSM["SSM Parameter Store<br/>DB password · JWT secret · live image tag"]
    State[("S3<br/>Terraform state")]

    subgraph AWS["AWS · eu-west-2 · provisioned with Terraform"]
        subgraph VPC["VPC 10.0.0.0/16 · 2 Availability Zones"]
            subgraph Public["Public subnets · AZ a + AZ b"]
                ALB["Application Load Balancer<br/>HTTP :80 · health check /actuator/health"]
                NAT["NAT Gateway<br/>outbound only"]
            end
            subgraph Private["Private subnets · AZ a + AZ b · no public IPs"]
                Web1["EC2 web-1 · AZ a<br/>Docker Compose:<br/>Gateway :8000 · Auth · Banking · Notification"]
                Web2["EC2 web-2 · AZ b<br/>Docker Compose:<br/>Gateway :8000 · Auth · Banking · Notification"]
                Kafka["EC2 Kafka · KRaft<br/>:9092"]
                RDS[("RDS PostgreSQL 16<br/>auth_db · banking_db · notifications_db")]
            end
        end
    end

    Client -->|"HTTP"| ALB
    ALB -->|"round robin :8000"| Web1
    ALB -->|"round robin :8000"| Web2
    Web1 -->|":5432"| RDS
    Web2 -->|":5432"| RDS
    Web1 -->|"user.registered"| Kafka
    Web2 -->|"user.registered"| Kafka
    Web1 -. "pull images, read secrets" .-> NAT
    Web2 -. "pull images, read secrets" .-> NAT
    NAT -.-> ECR
    NAT -.-> SSM
    GH -->|"push images · OIDC, no stored keys"| ECR
    GH -. "SSM Run Command · one server at a time" .-> Web1
    GH -. "SSM Run Command · one server at a time" .-> Web2
    AWS -. "state" .- State
```

Security groups chain the tiers: the internet reaches only the ALB, the ALB reaches only the gateway on `:8000`, and only the web servers reach RDS and Kafka. Locally, the same services run in Docker Compose together with Prometheus, Grafana, and Jaeger:

| Service | Port | Purpose |
|---|---:|---|
| API Gateway | 8000 | API entry point |
| Auth Service | 8080 | Authentication |
| Banking Service | 8082 | Banking operations |
| Notification Service | 8084 | Notifications |
| PostgreSQL | 5432 | Databases |
| Kafka | 9092 | Event streaming |
| Kafka UI | 8081 | Kafka management |
| Prometheus | 9090 | Metrics |
| Grafana | 3000 | Dashboards |
| Jaeger UI | 16686 | Trace visualization |
| Jaeger OTLP HTTP | 4318 | Trace ingestion |
| Jaeger OTLP gRPC | 4317 | Trace ingestion |

Auth (`8080`), banking (`8082`), and notification (`8084`) are internal to the Docker network and are not published to the host.

## What it does

- Provides a distributed banking platform built around independent Spring Boot microservices for authentication, banking operations, and notifications
- Exposes a single entry point through an API Gateway with request routing, Circuit Breaker, Retry, timeout handling, and failure fallbacks
- Implements JWT-based authentication with refresh tokens and role-based access control (`USER` / `ADMIN`)
- Supports bank account management and per-account transaction history
- Uses Apache Kafka for asynchronous, event-driven communication between services (`user.registered` → notification-service)
- Maintains database isolation with a separate PostgreSQL database for each service and independent Flyway migrations
- Provides observability with Micrometer metrics (Prometheus/Grafana), distributed tracing (OpenTelemetry OTLP → Jaeger), and JDBC tracing on auth and banking
- Propagates distributed trace context across service boundaries using W3C Trace Context
- Runs the complete application stack in Docker Compose (`--profile full` for application services)
- Automates CI/CD with GitHub Actions: pull requests run Checkstyle, build, and tests; every push to `main` builds images to ECR and rolls them out to AWS

## Local run

**Prerequisites:** Java 21, Maven 3.9+, Docker with Compose plugin.

```bash
# 1. Clone and build JARs
git clone <repo-url>
mvn clean package -DskipTests

# 2. Copy the env file and adjust if needed
cp .env.example .env   # or use the existing .env as-is for local dev

# 3. Start the full stack (all services + Postgres + Kafka + monitoring)
docker compose --profile full up --build
```

### Health checks

From the host in Compose, only the gateway is reachable:

```bash
curl http://localhost:8000/actuator/health
```

Auth, banking, and notification expose `/actuator/health` on their internal ports; Compose uses these for container health checks. They are reachable from the host only when services are run outside Docker (e.g. via Maven).

### Observability

| Layer | Implementation                                                                                                                                           |
|-------|----------------------------------------------------------------------------------------------------------------------------------------------------------|
| Metrics | Micrometer + Prometheus registry on auth, banking, and notification; scraped via `monitoring/prometheus.yml`                                             |
| Tracing | Micrometer Tracing with OpenTelemetry OTLP HTTP exporter on api-gateway, auth-service, and banking-service → Jaeger (`MANAGEMENT_OTLP_TRACING_ENDPOINT`) |
| JDBC tracing | `datasource-micrometer-spring-boot` + `datasource-micrometer-opentelemetry` on auth-service and banking-service                                          |
| Propagation | W3C Trace Context across gateway and downstream HTTP calls                                                                                               |
| Dashboards | Grafana (`:3000`) - add Prometheus (`http://prometheus:9090`) as a data source inside the Grafana UI                                                     |


---

## API Documentation

All REST traffic goes through the API Gateway at `http://localhost:8000`. Auth-service exposes Swagger UI at `/swagger-ui.html` when run locally on port `8080` (not routed through the gateway).

Protected endpoints require a `Bearer` JWT access token from `POST /auth/login`.

Example flow:

```bash
# 1. Register
POST http://localhost:8000/auth/register
{"email": "user@bank.com", "password": "secret123", "name": "Jane Doe"}

# 2. Login → copy accessToken from the response
POST http://localhost:8000/auth/login
{"email": "user@bank.com", "password": "secret123"}

# 3. Create account
POST http://localhost:8000/accounts
Authorization: Bearer <token>
{"currency": "USD"}

# 4. Deposit funds (use the account id from step 3)
POST http://localhost:8000/transactions
Authorization: Bearer <token>
{"accountId": "<account-uuid>", "transactionType": "DEPOSIT", "currency": "USD", "amount": 100.00}

# 5. List your transactions
GET http://localhost:8000/transactions/my
Authorization: Bearer <token>
```

`transactionType` accepts `DEPOSIT` or `WITHDRAW`. `currency` accepts `USD`, `EUR`, `GBP`, or `UAH`.

---

## CI/CD

| Workflow | Trigger | Actions |
|----------|---------|---------|
| **PR Checks** (`.github/workflows/github-pipeline.yml`) | Pull requests to `main` or `develop` | Checkstyle, compile, test; uploads Surefire reports |
| **Build & Deploy** (`.github/workflows/deploy.yml`) | Push to `main`, or manual | `mvn clean verify`, 4 images to ECR tagged with the commit SHA, then `infra/aws/deploy/rolling-deploy.sh`: drain a server from the ALB, switch its containers via SSM, wait for health, repeat; roll back on failure |

AWS access uses GitHub OIDC (role `deployed-github-deploy` from `infra/aws/shared`), so no AWS keys are stored in GitHub.

## Notes

This repository focuses on microservice architecture and infrastructure rather than banking domain complexity.
