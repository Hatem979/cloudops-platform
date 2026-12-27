# cloudops-platform — Troubleshooting Log

This document records the issues encountered while building this project, how each one was investigated, and how it was resolved. The goal is to make recurring problems easy to diagnose and to capture the lessons learned along the way.

## Incident Index

| # | Date | Issue | Status |
|---|------|-------|--------|
| 001 | 2026-12-24 | ALB health checks failing — Nginx was never installed on the instances | ✅ Resolved |

## Documentation Template

Every new incident is documented using the same structure:

- **Symptoms** — What did we observe?
- **Troubleshooting** — What did we check, and with which commands?
- **Root Cause** — What was actually wrong?
- **Resolution** — What exactly did we change?
- **Verification** — How did we confirm the fix?
- **Lessons Learned** — How do we prevent this from happening again?

---

## Incident 001: ALB Health Checks Failing — Nginx Was Never Installed

**Date:** 2026-12-24
**Environment:** dev (us-east-1)
**Status:** ✅ Resolved

### Symptoms

After applying the networking, security, ALB, and compute modules with Terraform:

- One EC2 instance was running in each Availability Zone (two instances total) in the private application subnets.
- Both targets in the ALB target group were reported as `unhealthy`.
- As a result, the ALB had no healthy targets and could not serve any traffic.

### Troubleshooting

We worked from the outside in, one layer at a time.

**1. Check the target health from the target group:**

```bash
aws elbv2 describe-target-health \
  --target-group-arn $(terraform output -raw target_group_arn) \
  --region us-east-1
```

Both instances were `unhealthy` with the reason `Target.FailedHealthChecks` on port 80. This told us the ALB could not reach the instances successfully, but not yet why.

**2. Connect to one instance via SSM Session Manager and check Nginx:**

```bash
aws ssm start-session --target <instance-id> --region us-east-1
```

```bash
systemctl status nginx --no-pager
curl -I http://localhost
```

Result:

```
Unit nginx.service could not be found.
curl: (7) Failed to connect to localhost port 80
```

Nginx was not installed at all, so nothing was listening on port 80. The problem was therefore not the ALB or the target group — the instance bootstrap (`user_data.sh`) had not completed.

**3. Review the user data script and the security group:**

The first step of `user_data.sh` installs Nginx with `apt-get`, and the script exits on the first error (`set -e`). Reviewing the application security group showed that egress was allowed only on port 443 (HTTPS), while the Ubuntu package repositories are reached over **HTTP on port 80**. As a result, `apt-get update` failed and the script stopped before installing anything.

> Tip for future incidents: the user data log lives at `/var/log/cloud-init-output.log` on the instance. It is the first place to look when bootstrapping fails.

### Root Cause

The application security group was missing egress rules required during instance bootstrapping:

- No outbound TCP port 80, so `apt-get` could not reach the Ubuntu package repositories.
- No outbound port 53 (DNS).

Because of this, `user_data.sh` failed at its first step, Nginx was never installed, and the ALB health checks failed.

### Resolution

Three egress rules were added to the application security group in `modules/security/main.tf`:

```hcl
# Ubuntu package repositories are reached over HTTP, so apt needs
# port 80 out (through the NAT gateways) to install packages.
resource "aws_vpc_security_group_egress_rule" "app_http_out" {
  security_group_id = aws_security_group.app_sg.id
  description       = "HTTP out (Ubuntu package repositories)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "app_dns_udp_out" {
  security_group_id = aws_security_group.app_sg.id
  description       = "DNS out (UDP)"
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "app_dns_tcp_out" {
  security_group_id = aws_security_group.app_sg.id
  description       = "DNS out (TCP)"
  ip_protocol       = "tcp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = "0.0.0.0/0"
}
```

Then the change was applied and the instances were replaced:

```bash
terraform apply
aws autoscaling start-instance-refresh \
  --auto-scaling-group-name $(terraform output -raw autoscaling_group_name) \
  --region us-east-1
```

The instance refresh is essential here: user data only runs on first boot, so the existing instances would not fix themselves after the security group change. They had to be replaced with new instances whose bootstrap could run successfully.

### Verification

After the instance refresh, the new instances installed Nginx successfully, passed the target group health checks, and the issue was resolved.

### Lessons Learned

- When restricting egress rules, account for everything an instance needs to reach — not only AWS APIs and SSM (443), but also package repositories (80) and DNS (53).
- A bootstrap failure often surfaces somewhere else entirely (in this case, as a failing health check). When health checks fail, start at the target group, then inspect the instance, and check `/var/log/cloud-init-output.log` first.
- Fixing a security group is not enough if user data has already failed; an instance refresh (or instance replacement) is required to re-run the bootstrap.
