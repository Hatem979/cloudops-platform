#!/usr/bin/env bash
# Safe teardown: destroy the expensive workloads, keep the domain.
# Kept (cheap, painful to recreate):
#   - Route 53 hosted zone + ACM certificate (domain keeps working,
#     no registrar change, no DNS propagation wait)
#   - VPC, subnets, security groups, IAM, KMS key
# Destroyed :
#   - NAT gateways, EC2/ASG, ALB, RDS, CloudFront, monitoring

set -euo pipefail
cd "$(dirname "$0")"

echo "Step 1/2: removing NAT gateways..."
terraform apply -var="enable_nat_gateways=false" -target=module.networking

echo "Step 2/2: destroying workloads (domain and network stay)..."
terraform destroy \
  -target=module.monitoring \
  -target=module.cdn \
  -target=module.compute \
  -target=module.alb \
  -target=module.security.aws_iam_role_policy.db_secret_read \
  -target=module.database

echo "Done. Remaining cost is a few cents per day (hosted zone + KMS)."
echo "Run ./startup.sh to bring everything back."
