# Incident 007 — Manual Troubleshooting: Database Unreachable

| Field | Value |
|---|---|
| Date | 2026-12-26 |
| Type | Deliberate fault, investigated blind (no alarms used) |
| Environment | dev (`us-east-1`) |
| Severity | Medium — data layer unavailable, site itself up |
| Status | Root cause proven, fixed via Terraform |

## Why this exercise exists

Incident 004 injected the same fault and let alarms identify it.
This run removed that safety net: alarms and emails were ignored,
and the fault was investigated manually, layer by layer, the way
an on-call engineer would work a vague report of
"the website says database error".

## Investigation

### Step 1 — Confirm the symptom and its scope

The page loads, instance details render, but the database card
shows a MySQL connection timeout and notes fail to load.
Scope: data layer only, not the whole site.

![Website symptom](screenshots/01-symptom-website-db-error.png)
*Page up, database card in error, notes unavailable.*

### Step 2 — Split the layers via the API

```bash
curl -s https://www.hatem99.cv/api/health     # {"status":"ok"}
curl -s https://www.hatem99.cv/api/health/db  # 503, connection timed out
curl -i https://www.hatem99.cv/api/notes      # 503, same error
```

Flask is alive; only database-backed paths fail.

![Layer split](screenshots/02-layer-split-health-ok-db-503.png)
*`/api/health` OK, `/api/health/db` and `/api/notes` return 503.*

### Step 3 — Check the services on the instance

Via SSM Session Manager:

```bash
sudo systemctl status cloudops-app nginx --no-pager
```

Both `active (running)` for hours. The application tier is not
the problem.

![Services running](screenshots/03-services-running-nginx-flask.png)
*Nginx and Flask both running normally.*

### Step 4 — Read the application log

```bash
sudo tail -50 /var/log/cloudops-app.log
```

Repeated errors, all the same shape:

```text
ERROR in app: DB health check failed: (2003, "Can't connect to
MySQL server on 'cloudops-platform-dev-mysql...rds.amazonaws.com'
(timed out)")
```

The wording is the diagnosis fork:
- **timed out** → traffic never arrives (network path)
- connection refused → arrived, nothing listening
- access denied → arrived, credentials/permissions

This is a network-path problem, not credentials.

![App log timeouts](screenshots/04-app-log-connection-timeout.png)
*Every failure is a connection timeout (error 2003).*

### Step 5 — Test DNS and the port from the instance

```bash
source /etc/cloudops-app.env
getent hosts "$DB_HOST"
timeout 5 bash -c "</dev/tcp/$DB_HOST/$DB_PORT"
```

DNS resolves the RDS endpoint to `10.20.21.4`; the TCP connect
hangs and times out with no output. Name resolution works,
packets do not get through.

![DNS resolves, port blocked](screenshots/05-dns-resolves-port-blocked.png)
*Endpoint resolves; port 3306 unreachable.*

### Step 6 — Prove the path with Reachability Analyzer

A path analysis was run from the app instance ENI to the RDS ENI
on TCP 3306. Result: **Not reachable**, with the exact blocking
component named:

```text
ENI_SG_RULES_MISMATCH
None of the ingress rules in the following security groups
apply: sg-0777512cdd10166cf
```

Every other component passed: app SG egress, network ACLs both
directions, and the route table (local route for `10.20.0.0/16`).
The single failure is the database security group's ingress —
the rule allowing the app tier on 3306 is missing.

![Reachability Analyzer](screenshots/06-reachability-analyzer-sg-mismatch.png)
*Path analysis: every hop succeeds except database SG ingress.*

## Root Cause

The database security group has no ingress rule permitting the
application tier on port 3306 (manually revoked for this
exercise, simulating a human configuration error). All other
layers — DNS, routing, ACLs, app egress, RDS itself — were
verified healthy during the investigation.

## Resolution

Only after the root cause was proven:

```bash
terraform plan    # shows the missing SG rule to recreate
terraform apply
```

Verification repeated the original failing checks:

```bash
curl -i https://www.hatem99.cv/api/health/db
# HTTP/2 200  {"latency_ms":76.2,"status":"ok"}
```

![After fix](screenshots/07-after-fix-health-db-ok.png)
*After the fix: `/api/health/db` returns 200 with latency.*

## RTO / RPO

| Metric | Result |
|---|---|
| Time to root cause | ~45 minutes of manual investigation (deliberately thorough) |
| Fix time | Under 1 minute (`terraform apply`) |
| RPO | 0 — no data loss |

## Lessons Learned

1. **Error wording routes the investigation.** "Timed out" vs
   "refused" vs "access denied" each point at a different layer;
   reading the exact message first saves the most time.
2. **Split layers before touching anything.** One pair of curl
   calls (`/api/health` vs `/api/health/db`) eliminated the web
   and app tiers in seconds.
3. **Reachability Analyzer is a proof tool.** It tested every
   hop and named the single blocking component — stronger
   evidence than reading rules by eye.
4. **Fix last.** Recreating the rule took under a minute;
   knowing it was the right fix took the investigation. In
   production that order prevents guess-and-check changes.

## Evidence Index

| # | Screenshot | What it proves |
|---|---|---|
| 01 | [`01-symptom-website-db-error.png`](screenshots/01-symptom-website-db-error.png) | Symptom scope: data layer only |
| 02 | [`02-layer-split-health-ok-db-503.png`](screenshots/02-layer-split-health-ok-db-503.png) | Flask alive, DB path failing |
| 03 | [`03-services-running-nginx-flask.png`](screenshots/03-services-running-nginx-flask.png) | Services healthy on instance |
| 04 | [`04-app-log-connection-timeout.png`](screenshots/04-app-log-connection-timeout.png) | Timeout wording → network path |
| 05 | [`05-dns-resolves-port-blocked.png`](screenshots/05-dns-resolves-port-blocked.png) | DNS OK, port unreachable |
| 06 | [`06-reachability-analyzer-sg-mismatch.png`](screenshots/06-reachability-analyzer-sg-mismatch.png) | Root cause proven: SG ingress |
| 07 | [`07-after-fix-health-db-ok.png`](screenshots/07-after-fix-health-db-ok.png) | Fix verified end to end |
