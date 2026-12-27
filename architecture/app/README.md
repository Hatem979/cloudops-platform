# Application

## Overview

A deliberately minimal Flask API plus a static frontend. The
application is not the product of this platform — the
infrastructure is. The app exists to give that infrastructure
something real to serve, observe, break, and recover: it proves
load balancing across instances, exercises the database, emits
structured error logs for alarms, and exposes health endpoints
that separate failure layers.

## Authorship Note

I am a Cloud & Infrastructure engineer; application development
is not my specialty, and I do not have professional experience
building applications. This app was therefore generated with AI
assistance, from requirements I specified: a small API with
separated health endpoints, a notes feature backed by MySQL,
credentials read from Secrets Manager, and stable error log
messages for monitoring. I reviewed and tested the result
against the infrastructure, and every behavior described below
was verified live — including under fault injection.

Using AI for the one part outside my expertise kept the focus
where it belongs: designing, securing, monitoring, and
troubleshooting the platform around the app. The Terraform,
architecture decisions, incident scenarios, and documentation
in this repository are my own work.

Keeping the app small is also a design decision. Every endpoint
maps to one layer, so a failure points at that layer instead of
somewhere in a large codebase.

## Architecture

```text
Browser --> Nginx (static frontend, /api/ proxy)
              |
              +--> /            static index.html
              +--> /api/*       Flask on 127.0.0.1:5000 (Gunicorn, 2 workers)
                                  |
                                  +--> Secrets Manager (credentials)
                                  +--> RDS MySQL (notes)
                                  +--> IMDSv2 (instance identity)
```

Nginx and Flask run on the same instances (see the compute
module's user data). Flask binds to localhost only; the only
way in is through Nginx, and the only way to Nginx is through
the ALB.

## Endpoints

| Endpoint | Method | Purpose | Touches DB |
|---|---|---|---|
| `/api/health` | GET | App-only health; the ALB health check target | No |
| `/api/health/db` | GET | Real DB round trip (`SELECT 1`) with latency in ms | Yes |
| `/api/instance` | GET | Instance ID, AZ, private IP via IMDSv2 | No |
| `/api/notes` | GET | Latest 50 notes, newest first | Yes |
| `/api/notes` | POST | Create a note (`{"body": "..."}`), returns 201 + id | Yes |

The health split is the most important design choice here:

- `/api/health` proves Nginx + Flask work, **without** the
  database. The ALB uses it, so a dead app gets replaced
  (Incident 003) while a database outage does not cascade into
  fleet replacement (Incidents 004, 007).
- `/api/health/db` proves the full path to RDS and reports
  latency. It is for humans, dashboards, and monitoring loops —
  not for load balancer decisions.

## Frontend

A single static page (no build step, no framework) that shows:

- Which instance answered (ID, AZ, private IP) — refreshing
  alternates instances, proving load balancing visually.
- Database status with live latency, or the exact error when
  the database is unreachable.
- The notes list and an add-note form. Notes persist across
  instances and refreshes because they live in RDS, not on any
  instance.

During fault injection this page is the first symptom surface:
which card breaks tells you which layer failed.

## Credentials and Configuration

Configuration arrives through environment variables, written by
user data to `/etc/cloudops-app.env`:

| Variable | Meaning |
|---|---|
| `DB_HOST`, `DB_PORT`, `DB_NAME` | Where the database is |
| `DB_SECRET_ARN` | Which secret holds the credentials |
| `AWS_REGION` | Region for Secrets Manager |

The **password is never in the environment, the code, or the
instance**. At runtime the app reads it from Secrets Manager
using the instance profile, which is authorized for exactly
that one secret (see the security and database modules). The
app connects as the least-privilege `cloudops_app` user, never
the master user.

Credential caching is bounded: the secret is cached for one
hour, and an authentication failure (MySQL error 1045) triggers
one forced re-read and retry. That covers password rotation
without paying a Secrets Manager call per request.

## Error Handling and Logging

Database failures return JSON with HTTP 503 and are logged with
stable, greppable messages:

```text
DB health check failed: ...
Listing notes failed: ...
Creating note failed: ...
```

These exact strings are load-bearing: the monitoring module's
log metric filters match them to raise the
`db-connection-failures` alarm, and the generic `ERROR` filter
feeds `app-errors`. Renaming a log message here silently breaks
an alarm there — the kind of coupling worth knowing about.

Connection behavior is deliberately simple: a fresh connection
per request, 5-second connect timeout, autocommit. No pool to
tune, no stale connections after a Multi-AZ failover — new
requests simply connect to the new primary (Incident 005).

## Running

In production the app runs under systemd via Gunicorn
(`cloudops-app.service`, created by user data), as an
unprivileged user, with schema initialization
(`init_db()`) before startup.

For local development:

```bash
pip install -r requirements.txt
DB_HOST=... DB_SECRET_ARN=... AWS_REGION=us-east-1 python app.py
```

Note that local runs still need AWS credentials able to read
the secret and network reachability to the database, which the
private subnets intentionally do not provide from outside the
VPC.

## Files

| File | Purpose |
|---|---|
| `app.py` | The entire Flask API |
| `requirements.txt` | flask, gunicorn, pymysql, boto3, requests |
| `static/index.html` | The single-page frontend |

All three files are embedded into the Launch Template user data
by Terraform, so a new instance deploys the exact code in this
repository with no artifact service involved.
