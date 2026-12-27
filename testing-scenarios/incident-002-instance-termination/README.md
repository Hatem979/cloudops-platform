# Incident 002 — EC2 Instance Termination

| Field | Value |
|---|---|
| Date | 2026-12-26 |
| Type | Deliberate fault injection |
| Environment | dev (`us-east-1`) |
| Severity | Low — no sustained user impact |
| Status | Resolved automatically |

## Summary

One of the two application instances (`i-00360480395155d7a`, `us-east-1b`)
was terminated without warning to verify Auto Scaling self-healing.
The surviving instance kept serving traffic, the Auto Scaling Group
launched a replacement in the same Availability Zone, and full
capacity (2 healthy targets) was restored in about 3 minutes.
No data was lost.

## Objective

Prove that the platform survives sudden instance loss:

- The ALB stops routing to the dead instance.
- The ASG detects the capacity loss and launches a replacement.
- The replacement bootstraps itself via user data and passes the
  `/api/health` target-group health check.
- User data (notes) survives because it lives in RDS, not on the
  instance.

## Preconditions

- 2 instances registered in the target group, both `healthy`
  (one per AZ).
- A marker note was created before injection
  ("Incident 001 - EC2 Instance Termination - 13:52-local time")
  to verify data survival afterwards.
- A monitoring loop requested `https://www.hatem99.cv` every
  5 seconds and logged the HTTP status code.
- SNS email subscription for `cloudops-platform-dev-alerts`
  was confirmed before injection.

![Website before injection, marker note visible](screenshots/01-before-website-marker-note.png)
*Before injection: website healthy, database connected, marker note present.*

![Target group before injection: 2 healthy](screenshots/02-before-target-group-2-healthy.png)
*Before injection: both instances registered and healthy, one per AZ.*

## Fault Injection

```bash
aws ec2 terminate-instances --region us-east-1 \
  --instance-ids i-00360480395155d7a
```

## Timeline (Africa/Cairo, UTC+2)

| Time | Event |
|---|---|
| 13:52 | Marker note created; pre-injection screenshots taken |
| 13:58 | Target group: 2 healthy, 0 unhealthy |
| ~14:00:20 | Instance `i-00360480395155d7a` terminated |
| 14:00:25 | Monitoring loop: first `504` response |
| 14:00:40 | Monitoring loop: second `504` response |
| 14:00:56 | Monitoring loop back to `200` and stable |
| 14:01 | Target group shows 1 healthy target (survivor in `us-east-1a`) |
| 14:02:03 | ASG activity: replacement `i-0c003f810a707d6e8` launched; terminated instance draining |
| ~14:03:30 | Target group back to 2 healthy targets |
| 14:06 | Website verified: database connected, marker note still present |

![Target group during recovery: 1 healthy](screenshots/03-during-target-group-1-healthy.png)
*During recovery: terminated target deregistered; the survivor in
`us-east-1a` keeps serving.*

![ASG activity history: replacement launched](screenshots/04-during-asg-activity-history.png)
*ASG Activity History: replacement instance launched at 14:02:03,
terminated instance draining.*

## Impact

- Two monitoring requests returned `504` over roughly 30 seconds,
  while the ALB still had the terminated instance registered.
  Requests routed to the surviving instance succeeded throughout.
- No sustained outage. The site remained reachable.
- No data loss: all notes, including the pre-injection marker,
  were present after recovery.

![Monitoring loop status codes](screenshots/06-monitoring-loop-status-codes.png)
*Monitoring loop: two `504` responses at 14:00:25 and 14:00:40,
then continuous `200` responses.*

## Detection

No CloudWatch alarm fired and no SNS email was received.
This is explained by the alarm configuration, not by a monitoring
failure:

- `unhealthy-hosts` requires `UnHealthyHostCount >= 1` for
  2 consecutive 60-second periods. A terminated instance is
  deregistered quickly, so the unhealthy count did not stay
  elevated long enough to breach.
- `asg-capacity-shortage` requires in-service capacity below
  desired for 5 minutes. Replacement completed in about
  3 minutes, so it correctly stayed silent.

The event was visible in the ASG Activity History and in the
target group, which is where it was tracked during the exercise.

## Resolution

Fully automatic; no human intervention:

1. ALB deregistered the terminated target after failed checks.
2. ASG detected the unhealthy/missing instance and launched a
   replacement in `us-east-1b`.
3. The replacement bootstrapped via user data (Nginx, Flask,
   CloudWatch Agent), read its database credentials from
   Secrets Manager, and passed the `/api/health` health check.
4. Target group returned to 2 healthy targets.

## RTO / RPO

| Metric | Result |
|---|---|
| Service RTO | ~30 seconds of partial degradation (2 failed checks); no full outage |
| Capacity RTO | ~3 minutes from termination to 2 healthy targets |
| RPO | 0 — no data loss; notes are stored in RDS MySQL (Multi-AZ) |

## Verification

- Target group: 2 healthy, 0 unhealthy after recovery.
- Website loads, database shows `connected`, marker note present.
- Monitoring loop: continuous `200` responses after 14:00:56.
- ASG Activity History shows the replacement launch as `Successful`.

![Target group after recovery: 2 healthy](screenshots/05-after-target-group-2-healthy.png)
*After recovery: replacement instance healthy in `us-east-1b`;
target group back to 2 healthy.*

![Website after recovery, marker note preserved](screenshots/07-after-website-note-preserved.png)
*After recovery: database connected and the pre-injection marker
note still present — RPO = 0.*

## Lessons Learned

1. **Self-healing works, but detection has a blind spot.**
   Fast automatic replacement means threshold alarms tuned for
   sustained failure stay silent. That is correct for paging,
   but the event should still be recorded. Planned improvement:
   ASG lifecycle notifications (launch/terminate) to the SNS
   topic, so every replacement is visible without paging anyone.
2. **A brief 504 window is expected.** Until the ALB marks the
   dead target unhealthy and deregisters it, some requests can
   still be routed to it. Connection draining and health-check
   intervals bound this window; it cannot be reduced to zero
   with instance targets.
3. **Stateless instances + managed database = zero RPO for
   instance loss.** The marker note surviving untouched is the
   proof point for the architecture.

## Evidence Index

| # | Screenshot | What it proves |
|---|---|---|
| 01 | [`01-before-website-marker-note.png`](screenshots/01-before-website-marker-note.png) | Healthy baseline and marker note before injection |
| 02 | [`02-before-target-group-2-healthy.png`](screenshots/02-before-target-group-2-healthy.png) | 2 healthy targets, one per AZ |
| 03 | [`03-during-target-group-1-healthy.png`](screenshots/03-during-target-group-1-healthy.png) | Survivor serving alone during recovery |
| 04 | [`04-during-asg-activity-history.png`](screenshots/04-during-asg-activity-history.png) | ASG launched the replacement automatically |
| 05 | [`05-after-target-group-2-healthy.png`](screenshots/05-after-target-group-2-healthy.png) | Full capacity restored: 2 healthy |
| 06 | [`06-monitoring-loop-status-codes.png`](screenshots/06-monitoring-loop-status-codes.png) | Only two failed requests; service stayed up |
| 07 | [`07-after-website-note-preserved.png`](screenshots/07-after-website-note-preserved.png) | No data loss after recovery (RPO = 0) |
