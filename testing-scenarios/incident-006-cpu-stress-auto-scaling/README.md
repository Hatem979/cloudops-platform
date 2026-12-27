# Incident 006 — CPU Stress & Auto Scaling

| Field | Value |
|---|---|
| Date | 2026-12-26 |
| Type | Deliberate load injection |
| Environment | dev (`us-east-1`) |
| Severity | Low — no user impact |
| Status | Scaled out and back automatically |

## Summary

Both application instances were saturated with `stress-ng` for
10 minutes, driving average ASG CPU to ~99%. The target-tracking
scaling policy (target 60%) doubled capacity from 2 to 4
instances within about 6 minutes of the load starting. When the
load ended, the ASG scaled back in to 2 instances on its own,
in two steps, about 20 minutes later.

## Objective

- Prove the ASG scales out under sustained CPU pressure.
- Measure scale-out response time.
- Prove scale-in returns capacity to the minimum automatically,
  controlling cost after the peak.

## Preconditions

- ASG at desired capacity 2, both instances healthy.
- Target-tracking policy on `ASGAverageCPUUtilization`, target 60%,
  min 2 / max 4.
- Both instances stressed: with only one saturated, ASG average
  CPU would sit near 50%, below the 60% target, and no scale-out
  would occur.

![ASG before load: 2 instances](screenshots/01-before-asg-2-instances.png)
*Before injection: ASG at desired capacity 2, 2/2 healthy.*

## Load Injection

Via SSM Session Manager on both instances:

```bash
cd /tmp
stress-ng --cpu 2 --timeout 600s &
```

## Timeline (Africa/Cairo, UTC+2)

| Time | Event |
|---|---|
| 16:44 | CPU stress started on both instances |
| ~16:45 | ASG average CPU reaches ~99% |
| 16:49:47 | Target-tracking AlarmHigh fires; desired capacity 2 → 4 |
| 16:49:56 | Two new instances launching |
| 16:51:04 | `asg-cpu-high` alarm email (datapoints 98.97%, 99.97%) |
| 16:52 | Target group: 4 healthy targets (2 per AZ) |
| ~16:54 | Stress ends (600s timeout); ASG average CPU collapses as new instances are idle |
| 16:56:04 | `asg-cpu-high` alarm back to OK |
| 17:11:59 | Scale-in: desired capacity 4 → 3 |
| 17:14:11 | Scale-in: desired capacity 3 → 2 |
| 17:27 | Target group back to 2 healthy targets |

![CPU alarm in ALARM](screenshots/02-during-cpu-alarm-in-alarm.png)
*ASG CPU pinned near 100%, alarm in ALARM state.*

![ASG CPU graph](screenshots/03-during-asg-cpu-99-percent.png)
*Average ASG CPU at ~99% under stress.*

![Target group with 4 healthy](screenshots/04-during-target-group-4-healthy.png)
*Scale-out complete: 4 healthy targets, balanced across AZs.*

![CPU alarm email](screenshots/05-during-cpu-alarm-email.png)
*SNS email for the CPU-high alarm.*

![ASG at 4 instances](screenshots/06-during-asg-scaled-to-4.png)
*ASG at desired capacity 4, 4/4 healthy.*

![ASG scale-out activity](screenshots/07-during-asg-activity-scale-out.png)
*Activity history: target-tracking policy changed desired
capacity from 2 to 4.*

![CPU back to normal](screenshots/08-after-cpu-back-to-normal.png)
*After stress ended: CPU returns to ~1%.*

![CPU alarm OK email](screenshots/09-after-cpu-alarm-ok-email.png)
*Recovery email: CPU alarm back to OK.*

![CPU alarm graph OK](screenshots/10-after-cpu-alarm-graph-ok.png)
*Alarm history: OK → ALARM → OK.*

![Target group back to 2](screenshots/11-after-target-group-back-to-2.png)
*Scale-in complete: back to 2 healthy targets.*

![ASG scale-in activity](screenshots/12-after-asg-activity-scale-in.png)
*Activity history: AlarmLow triggered scale-in 4 → 3 → 2.*

## Impact

- No downtime; the website remained available throughout.
- Capacity doubled during the peak, then returned to baseline
  without intervention.

## RTO / RPO

| Metric | Result |
|---|---|
| Scale-out decision | ~6 minutes from load start (metric delay + 3 evaluation datapoints) |
| New capacity healthy | ~8 minutes from load start |
| Scale-in complete | ~20 minutes after load ended (deliberately conservative) |
| RPO | 0 — no data at risk |

## Lessons Learned

1. **Target tracking reacts to the group average.** Stressing one
   of two instances would not have scaled anything; experiment
   design must match the metric.
2. **Scale-out is minutes, not seconds.** Metric publication,
   alarm evaluation, instance launch, bootstrap, and health
   checks stack up to ~8 minutes before new capacity serves
   traffic. Real traffic spikes need headroom or predictive
   scaling to cover that gap.
3. **Scale-in is intentionally slower.** ~15 minutes of low CPU
   before shrinking prevents flapping; cost follows the peak
   for a while after it passes.
4. **Burstable instances add a variable.** t3 CPU credits were
   consumed during the stress; sustained load beyond credits
   would throttle instances and distort the metric.

## Evidence Index

| # | Screenshot | What it proves |
|---|---|---|
| 01 | [`01-before-asg-2-instances.png`](screenshots/01-before-asg-2-instances.png) | Baseline capacity 2 |
| 02 | [`02-during-cpu-alarm-in-alarm.png`](screenshots/02-during-cpu-alarm-in-alarm.png) | CPU alarm fired |
| 03 | [`03-during-asg-cpu-99-percent.png`](screenshots/03-during-asg-cpu-99-percent.png) | CPU saturated ~99% |
| 04 | [`04-during-target-group-4-healthy.png`](screenshots/04-during-target-group-4-healthy.png) | 4 healthy targets |
| 05 | [`05-during-cpu-alarm-email.png`](screenshots/05-during-cpu-alarm-email.png) | Alarm email delivered |
| 06 | [`06-during-asg-scaled-to-4.png`](screenshots/06-during-asg-scaled-to-4.png) | ASG at capacity 4 |
| 07 | [`07-during-asg-activity-scale-out.png`](screenshots/07-during-asg-activity-scale-out.png) | Scale-out cause recorded |
| 08 | [`08-after-cpu-back-to-normal.png`](screenshots/08-after-cpu-back-to-normal.png) | CPU normalized |
| 09 | [`09-after-cpu-alarm-ok-email.png`](screenshots/09-after-cpu-alarm-ok-email.png) | Recovery email delivered |
| 10 | [`10-after-cpu-alarm-graph-ok.png`](screenshots/10-after-cpu-alarm-graph-ok.png) | Alarm back to OK |
| 11 | [`11-after-target-group-back-to-2.png`](screenshots/11-after-target-group-back-to-2.png) | Back to 2 targets |
| 12 | [`12-after-asg-activity-scale-in.png`](screenshots/12-after-asg-activity-scale-in.png) | Scale-in cause recorded |
