set -euo pipefail
cd "$(dirname "$0")"

terraform apply -var="enable_nat_gateways=true"

# RDS is recreated empty, so the least-privilege app DB user must
# be recreated before the Flask app can connect.
echo "Creating the application database user..."
(cd ../.. && python3 scripts/bootstrap-app-db-user.py)

echo "Done. Confirm the SNS email subscription again if prompted,"
echo "then check https://www.hatem99.cv"

