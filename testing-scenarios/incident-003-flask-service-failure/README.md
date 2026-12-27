# Incident 003 — Flask Service Failure

| Field | Value |
|---|---|
| Date | 2026-12-26 |
| Type | Deliberate fault injection (two runs) |
| Environment | dev (`us-east-1`) |
| Severity | Low — no sustained user impact |
| Status | Resolved automatically |

## Summary

The Flask service (`cloudops-app`) was stopped on one application
instance while Nginx and the instance itself stayed up. The
`/api/health` target-group health check detected the failure, the
ALB marked the target unhealthy, and the Auto Scaling Group
replaced the whole instance. In the first run recovery finished
before the unhealthy-hosts alarm could breach; the scenario was
repeated with the ASG `ReplaceUnhealthy` process suspended so the
alarm and SNS notification chain could be observed end to end.

## Objective

Prove that application-layer failure is detected even when the
instance and web server are alive. This validates the health-check
path change from `/` (static page, would still return 200) to
`/api/health` (Flask itself).

## Preconditions

- 2 healthy targets, one per AZ.
- Marker note created before injection
  ("Incident 003 — Flask Service Failure-15:16").
- SNS email subscription confirmed; ASG lifecycle notifications
  enabled after the first run.

![Website before injection with marker note](screenshots/01-before-website-marker-note.png)
*Before injection: website healthy, database connected, marker note present.*

## Fault Injection

Via SSM Session Manager on instance `i-07b0f59d8efe88705`
(`us-east-1b`):

```bash
sudo systemctl stop cloudops-app
curl -s -o /dev/null -w '%{http_code}\n' localhost/api/health   # 502
curl -s -o /dev/null -w '%{http_code}\n' localhost/              # 200
```

![Flask stopped: API 502, static page 200](screenshots/02-injection-flask-stopped-502-vs-200.png)
*Layer separation proven on the instance: Nginx alive (200),
Flask dead (502).*

For the second run, replacement was held back so detection could
be observed:

```bash
aws autoscaling suspend-processes --region us-east-1 \
  --auto-scaling-group-name cloudops-platform-dev-app-asg \
  --scaling-processes ReplaceUnhealthy
# ... inject fault, wait for alarm ...
aws autoscaling resume-processes --region us-east-1 \
  --auto-scaling-group-name cloudops-platform-dev-app-asg \
  --scaling-processes ReplaceUnhealthy
```

## Timeline — second run (Africa/Cairo, UTC+2)

| Time | Event |
|---|---|
| 15:15:48 | Marker note created |
| ~15:16 | Flask stopped on `i-07b0f59d8efe88705`; `/api/health` returns 502, `/` returns 200 |
| 15:18 | Target group: 1 healthy, 1 unhealthy (health checks failed) |
| ~15:23 | `unhealthy-hosts` alarm enters ALARM state; SNS email sent |
| ~15:25 | `ReplaceUnhealthy` process resumed |
| 15:26:16 | ASG terminates the unhealthy instance (ELB health check failure) |
| 15:26:17 | Replacement `i-07c43b308e66c1f47` launched in `us-east-1b`; launch notification email received |
| 15:28 | Target group back to 2 healthy (old target draining) |
| 15:29:53 | Alarm returns to OK; recovery email received |
| 15:31 | ASG termination notification email received |

![Target unhealthy during the fault](screenshots/03-during-target-unhealthy.png)
*During the fault: failed instance marked unhealthy, survivor healthy.*

![Alarm in ALARM state](screenshots/04-during-alarm-in-alarm-state.png)
*Detection: `unhealthy-hosts` alarm in ALARM state.*

![ASG launch notification email](screenshots/05-recovery-asg-launch-email.png)
*ASG lifecycle notification: replacement launched.*

![Target group recovered: 2 healthy](screenshots/06-after-target-group-2-healthy.png)
*After recovery: 2 healthy targets, old target draining.*

![Alarm OK recovery email](screenshots/07-recovery-alarm-ok-email.png)
*Recovery notification: alarm back to OK at 15:29:53.*

![Alarm graph back to OK](screenshots/08-after-alarm-back-to-ok.png)
*Alarm history: OK → ALARM → OK across the exercise.*

![ASG activity history](screenshots/09-after-asg-activity-history.png)
*ASG Activity History: termination cause recorded as ELB health
check failure.*

![ASG termination notification email](screenshots/10-recovery-asg-termination-email.png)
*ASG lifecycle notification: unhealthy instance terminated.*

![Healthy/unhealthy hosts full cycle](screenshots/11-dashboard-healthy-unhealthy-full-cycle.png)
*Dashboard: healthy count 2 → 1 → 2, unhealthy 0 → 1 → 0.*

## Impact

- The website stayed up throughout; the surviving instance served
  all traffic once the ALB marked the failed target unhealthy.
- No data loss; the marker note remained present after recovery.

## Detection

- First run: no alarm. The ASG replaced the instance before
  `UnHealthyHostCount >= 1` could hold for 2 consecutive
  60-second periods — the same blind spot as Incident 002.
- Fix applied between runs: ASG lifecycle notifications
  (launch/terminate) to the SNS topic, so every replacement is
  visible even when threshold alarms stay silent.
- Second run (replacement suspended): alarm fired and both
  ALARM and OK emails were delivered, proving the full
  CloudWatch → SNS → email chain.

## Resolution

Automatic after resuming `ReplaceUnhealthy`: ASG terminated the
unhealthy instance and launched a replacement, which bootstrapped
via user data and passed the `/api/health` health check.

## RTO / RPO

| Metric | Result |
|---|---|
| Service RTO | 0 — no user-facing outage; survivor served all traffic |
| Capacity RTO | ~2 minutes from resuming replacement to 2 healthy targets (held open deliberately during detection) |
| Detection time | ~7 minutes from injection to ALARM state (health-check threshold + alarm evaluation periods) |
| RPO | 0 — no data loss |

## Lessons Learned

1. **Health-check path decides what you can detect.** With `/`
   this failure was invisible; with `/api/health` the ALB and ASG
   react correctly. Deliberately not `/api/health/db`, so a
   database outage does not kill otherwise-healthy instances.
2. **Fast self-healing hides events from threshold alarms.**
   Lifecycle notifications close that gap without noisy paging.
3. **Grace period is from launch, not from failure.** It protects
   bootstrapping instances; it does not delay replacement of a
   long-running instance that turns unhealthy. Detection speed is
   governed by health-check interval × unhealthy threshold.
4. **Suspending an ASG process is a clean experiment control.**
   It holds the fault open for observation, then releases
   automatic recovery — remember to resume it.

## Evidence Index

| # | Screenshot | What it proves |
|---|---|---|
| 01 | [`01-before-website-marker-note.png`](screenshots/01-before-website-marker-note.png) | Healthy baseline and marker note |
| 02 | [`02-injection-flask-stopped-502-vs-200.png`](screenshots/02-injection-flask-stopped-502-vs-200.png) | Flask dead (502), Nginx alive (200) |
| 03 | [`03-during-target-unhealthy.png`](screenshots/03-during-target-unhealthy.png) | ALB marked the target unhealthy |
| 04 | [`04-during-alarm-in-alarm-state.png`](screenshots/04-during-alarm-in-alarm-state.png) | Alarm fired |
| 05 | [`05-recovery-asg-launch-email.png`](screenshots/05-recovery-asg-launch-email.png) | Launch notification delivered |
| 06 | [`06-after-target-group-2-healthy.png`](screenshots/06-after-target-group-2-healthy.png) | Full capacity restored |
| 07 | [`07-recovery-alarm-ok-email.png`](screenshots/07-recovery-alarm-ok-email.png) | Recovery email delivered |
| 08 | [`08-after-alarm-back-to-ok.png`](screenshots/08-after-alarm-back-to-ok.png) | Alarm returned to OK |
| 09 | [`09-after-asg-activity-history.png`](screenshots/09-after-asg-activity-history.png) | Termination cause recorded |
| 10 | [`10-recovery-asg-termination-email.png`](screenshots/10-recovery-asg-termination-email.png) | Termination notification delivered |
| 11 | [`11-dashboard-healthy-unhealthy-full-cycle.png`](screenshots/11-dashboard-healthy-unhealthy-full-cycle.png) | Full healthy/unhealthy cycle on dashboard |
