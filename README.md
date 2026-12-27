# CloudOps Platform on AWS

[![CI](https://github.com/Hatem979/cloudops-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/Hatem979/cloudops-platform/actions/workflows/ci.yml)
[![CD](https://github.com/Hatem979/cloudops-platform/actions/workflows/cd.yml/badge.svg)](https://github.com/Hatem979/cloudops-platform/actions/workflows/cd.yml)

A production-like CloudOps platform built entirely with **Terraform** on **AWS**, designed not just to run — but to be **observed, deliberately broken, troubleshot, and recovered**, with every experiment documented as evidence.

The platform serves a live application at **www.hatem99.cv** through CloudFront and WAF, an Application Load Balancer locked to CloudFront-only traffic, an EC2 Auto Scaling group across two Availability Zones, and a Multi-AZ RDS MySQL database — all monitored by CloudWatch with alarms, dashboards, and email notifications, and delivered through a GitHub Actions CI/CD pipeline using OIDC federation with AWS (no stored cloud keys).

> **Why this project exists:** Anyone can deploy infrastructure. The skill that matters in operations is what happens when it fails. This repository documents nine fault-injection and security scenarios — instance termination, service failure, database connectivity loss, Multi-AZ failover, CPU stress and auto scaling, blind manual troubleshooting, origin-bypass and WAF attack simulations — each with a timeline, screenshots as evidence, measured **RTO/RPO**, root-cause analysis, and lessons learned.

---

## Architecture

![CloudOps Platform architecture](docs/architecture.svg)

> Prefer a raster image? A [PNG version](docs/architecture.png) is also available. The editable source is kept alongside them as a Draw.io file.

### Request path

```text
Users
  → Route 53 (hatem99.cv, alias A/AAAA)
  → CloudFront (HTTPS, caching disabled for the dynamic app)
      + AWS WAF (managed rule sets + per-IP rate limiting)
      + ACM certificate (*.hatem99.cv)
  → Application Load Balancer (HTTPS 443)
      - accepts traffic only from CloudFront's managed prefix list
      - verifies a secret X-Origin-Verify header injected by CloudFront
  → EC2 Auto Scaling Group (private subnets, 2 AZs)
      Nginx (static frontend + reverse proxy) → Flask/Gunicorn API
  → RDS MySQL 8.4 Multi-AZ (private DB subnets, synchronous standby)
```

### Network design

| Layer | Subnets | Notes |
|---|---|---|
| Public | `10.20.1.0/24`, `10.20.2.0/24` | ALB and one NAT Gateway per AZ |
| Private app | `10.20.11.0/24`, `10.20.12.0/24` | EC2 instances, no public IPs, egress via same-AZ NAT |
| Private DB | `10.20.21.0/24`, `10.20.22.0/24` | RDS only, no internet route at all |

Security groups are chained by reference, never by CIDR, inside the VPC: the ALB group accepts HTTPS only from the CloudFront prefix list; the app group accepts traffic only from the ALB group; the database group accepts MySQL only from the app group. There is no SSH anywhere — instance access is through **SSM Session Manager**.

---

## Key design decisions

- **Origin protection in two layers.** The ALB is not publicly reachable: its security group allows only CloudFront's origin-facing prefix list, and a listener rule forwards only requests carrying a secret `X-Origin-Verify` header that CloudFront injects. Direct-to-origin requests are dropped or rejected with `403` — verified in [Security Test 001](testing-scenarios/).
- **Health checks that don't cascade.** The target group checks `/api/health` (application only), deliberately not database health — so an RDS outage degrades the app instead of killing every instance. Proven during Incidents 004 and 007.
- **Least-privilege database access.** The application connects as a dedicated MySQL user with `SELECT`/`INSERT` on one table only. Its credentials live in Secrets Manager, encrypted with a customer-managed KMS key; instances can read only that one secret. The RDS master password is Secrets Manager–managed and never reaches the instances.
- **Encryption everywhere.** EBS volumes, RDS storage, and the app secret use a customer-managed KMS key with automatic rotation. TLS terminates at CloudFront and again at the ALB with an ACM certificate; the ALB-to-instance hop stays inside the private VPC.
- **Remote state with locking.** Terraform state lives in a versioned, encrypted, public-access-blocked S3 bucket with native S3 locking (`use_lockfile`), created by a one-time bootstrap module. State never touches Git.
- **Cost-aware operations.** A safe teardown script destroys the expensive resources (NAT Gateways, compute, database, CloudFront) while preserving the hosted zone, certificate, and KMS key, dropping idle cost to a few cents per day. A monthly AWS Budget alerts at 80% actual and 100% forecasted spend.
- **Self-healing with human visibility.** Auto Scaling replaces unhealthy instances and scales on CPU; ASG lifecycle notifications and 14 CloudWatch alarms report to SNS email for both alarm and recovery — because fast self-healing can otherwise outrun detection, a lesson measured in Incident 002.

---

## Repository layout

```text
.
├── .github/workflows/        # CI and CD pipelines (GitHub Actions)
├── architecture/
│   ├── bootstrap/            # One-time remote-state bucket (own state)
│   ├── environments/dev/     # Root module wiring everything together
│   ├── modules/
│   │   ├── networking/       # VPC, subnets, NAT, route tables, Flow Logs
│   │   ├── security/         # Security groups, IAM, KMS
│   │   ├── dns/              # Route 53 hosted zone
│   │   ├── acm/              # TLS certificate + DNS validation
│   │   ├── cdn/              # CloudFront + WAF
│   │   ├── alb/              # Load balancer + origin verification
│   │   ├── compute/          # Launch Template, ASG, User Data bootstrap
│   │   ├── database/         # RDS MySQL Multi-AZ + app DB user
│   │   └── monitoring/       # Dashboard, alarms, SNS, budget
│   ├── app/                  # Flask API + static frontend
│   └── scripts/              # Operational automation (DB user bootstrap)
├── testing-scenarios/        # Fault-injection incidents + security tests
└── docs/                     # Architecture diagram (SVG/PNG/Draw.io)
```

Every module and folder carries its own README explaining its resources, inputs, outputs, and the reasoning behind its design.

---

## CI/CD pipeline

Delivery is fully automated with **GitHub Actions**, split into two workflows with a deliberate safety boundary: **checks are automatic, changes to real infrastructure are not.**

### CI — every push and pull request

Three parallel jobs, no AWS access required:

| Job | Checks |
|---|---|
| Terraform checks | `terraform fmt -check` across all modules, `terraform init -backend=false`, `terraform validate` |
| Security scan | Checkov static analysis of the Terraform code |
| App and scripts checks | Python bytecode compilation, Bash syntax checks for operational and bootstrap scripts |

Checkov findings were triaged one by one rather than silenced wholesale: false positives caused by cross-module references, conscious dev-environment trade-offs (14-day log retention, no cross-region state replication), and real improvements were separated, and only the accepted findings are skipped by ID in the workflow — so any **new** finding still surfaces immediately.

### CD — plan automatically, apply only with approval

```text
Pull request ──► Terraform plan (read-only, against real state)

Manual dispatch ──► Terraform plan ──► ⏸ approval gate ──► Terraform apply
                                        (production environment,
                                         required reviewer)
```

- **OIDC federation, no stored keys.** GitHub Actions assumes an AWS IAM role via OpenID Connect, exchanging a short-lived signed token for temporary credentials. The role's trust policy is pinned to this exact repository. There are no AWS access keys in GitHub — nothing long-lived to leak or rotate.
- **Secrets stay secret.** The origin-verification secret and alert email are injected from GitHub Secrets as Terraform variables; non-sensitive values (CIDRs, AZs) are plain workflow environment variables. `terraform.tfvars` is gitignored and never leaves the operator's machine.
- **Apply is a human decision.** The apply job runs only on manual dispatch with `apply` selected, waits for the plan job, and then pauses at a GitHub Environment protection rule until the owner approves. A bad merge can fail CI or produce a scary plan — it can never silently destroy infrastructure.
- **State locking is respected.** Plans and applies run against the remote S3 state with native locking, so the pipeline and a local operator can never write state concurrently.

### Application deployment

The application ships inside the EC2 User Data bootstrap, so app changes alter the Launch Template and Terraform triggers a rolling **Instance Refresh** (minimum 100% healthy) — application deployment rides the same reviewed, approved infrastructure pipeline instead of a second, separate path.

---

## Observability

- **Dashboard** organized by request path: ALB health and 5xx rates, response-time p95, ASG CPU/memory/disk (CloudWatch Agent), RDS CPU/connections/storage/memory, application error counts from log metric filters, and ASG capacity.
- **14 alarms**, each answering a specific operational question — unhealthy hosts, target 5xx/4xx *rates* (not raw counts), p95 latency, app and DB-connection error log lines, CPU/memory/disk saturation, capacity shortage (desired − in-service), and RDS saturation. Alarm thresholds were set from measured baselines after a false alarm taught that lesson the hard way.
- **Notifications** via SNS email on both alarm and OK transitions, plus ASG launch/terminate lifecycle events.
- **Logs** for Nginx, the Flask app, and VPC Flow Logs, retained 14 days in CloudWatch.

---

## Fault-injection and security scenarios

Each scenario follows the same professional loop: state the hypothesis, place a marker record to prove data survival, inject the fault, watch detection, troubleshoot from symptoms to root cause, recover, and document everything with named screenshot evidence and measured RTO/RPO.

| # | Scenario | What it proved | Result |
|---|---|---|---|
| 001 | Bootstrap failure (missing egress rules) | User Data died at `apt`; SG egress is part of bootstrap design | Fixed, documented |
| 002 | EC2 instance termination | ASG self-healing; ~30s partial degradation, RPO 0 | Recovered automatically |
| 003 | Flask service failure | Health-check-driven replacement; alarm fired under controlled suspension | Detected + replaced |
| 004 | Database connectivity loss (SG rule revoked) | Six alarms fired; targets stayed healthy by design | Restored via Terraform |
| 005 | RDS Multi-AZ failover (forced, twice) | ~11s user-visible interruption, RPO 0 | Automatic failover |
| 006 | CPU stress on all instances | Target-tracking scale-out 2 → 4, clean scale-in | No downtime |
| 007 | Blind manual DB troubleshooting | Symptom → logs → DNS/TCP → Reachability Analyzer pinpointed the SG | Root cause found manually |
| S-001 | Origin bypass attempt | Prefix list drops direct traffic; missing/wrong header gets `403` | Both layers held |
| S-002 | WAF attack simulation | SQLi pattern passed — real gap found, fixed same session, re-verified `403` | Finding → fix → proof |

Full write-ups with timelines and evidence live in [`testing-scenarios/`](testing-scenarios/).

---

## Getting started

> ⚠️ **Cost warning:** running this stack continuously costs roughly **$4.5–6/day** (two NAT Gateways are about half). Use the teardown script when you are done experimenting.

### Prerequisites

- An AWS account with administrator access for the initial setup
- Terraform `>= 1.10.0` and the AWS CLI configured locally
- A domain you control (for Route 53 + ACM), or adapt the DNS/CDN modules

### 1. Bootstrap remote state (once)

```bash
cd architecture/bootstrap
terraform init
terraform apply -var="bucket_name=<your-unique-state-bucket>"
```

### 2. Configure the environment

```bash
cd ../environments/dev
cp terraform.tfvars.example terraform.tfvars   # if present; otherwise create it
```

Set at minimum: `availability_zones`, `vpc_cidr`, the three subnet CIDR lists, `alert_email`, and a generated `origin_header_secret` (for example `openssl rand -hex 32`). This file is gitignored — never commit it.

### 3. Deploy

```bash
terraform init        # migrates state to the S3 backend on first run
terraform plan
terraform apply
```

Then create the application database user inside the VPC (automated via SSM Run Command):

```bash
python3 ../../scripts/bootstrap-app-db-user.py
```

> First deployment also requires pointing your registrar's nameservers at the Route 53 hosted zone outputs, and confirming the SNS email subscription so alarms can reach you.

### 4. Operate

```bash
./startup.sh     # bring the full stack up (includes DB user bootstrap)
./teardown.sh    # destroy expensive resources, keep zone/cert/KMS
```

### 5. Enable CI/CD in your fork

1. Create an IAM OIDC identity provider for `token.actions.githubusercontent.com` with audience `sts.amazonaws.com`.
2. Create a role (e.g. `github-actions-cloudops`) trusting that provider, restricted to your repository in the `sub` condition, with permissions sufficient for Terraform.
3. Put the role ARN in `.github/workflows/cd.yml`, and add `ORIGIN_HEADER_SECRET` and `ALERT_EMAIL` as GitHub repository secrets.
4. Create a `production` GitHub Environment with yourself as a required reviewer.

CI runs with no setup at all; CD stays inert until the role and secrets exist.

---

## Security posture

- No SSH, no bastion, no public IPs on instances — SSM Session Manager only
- IMDSv2 required, hop limit 1; unprivileged service user; log rotation
- Chained security groups; ALB reachable only from CloudFront, with header verification
- WAF: Common, SQLi, and Known Bad Inputs managed rule sets, IP reputation, per-IP rate limit
- Least-privilege IAM and database users; secrets in Secrets Manager; KMS customer-managed encryption
- No long-lived cloud credentials in CI/CD (OIDC); no secrets in Git; state encrypted and locked
- Known, accepted dev trade-offs are documented rather than hidden — deletion protection off, 14-day log retention, single environment

---

## Tech stack

**AWS** — Route 53 · CloudFront · WAF · ACM · ALB · EC2 Auto Scaling · RDS MySQL 8.4 Multi-AZ · VPC · NAT Gateway · IAM · KMS · Secrets Manager · SSM · CloudWatch · SNS · S3 · Budgets
**IaC & automation** — Terraform (modular) · Bash (bootstrap, startup/teardown) · Python (ops automation)
**Application** — Nginx · Flask · Gunicorn · PyMySQL · static frontend
**CI/CD** — GitHub Actions · OIDC federation · Checkov

> **Authorship note:** the small Flask application was AI-generated to requirements I specified, then reviewed and tested by me live, including through the fault-injection scenarios. The Terraform architecture, design decisions, operational scenarios, CI/CD pipeline, and documentation are my work. Application code was intentionally kept minimal — the subject of this project is infrastructure operations, not app development.

---

## Author

**Hatem Nasser** — Junior Cloud & Infrastructure Engineer, AWS Certified Solutions Architect – Associate.
GitHub: [@Hatem979](https://github.com/Hatem979)
