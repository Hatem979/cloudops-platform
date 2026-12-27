"""Create the least-privilege app DB user, fully automated.

Run locally after every startup. RDS is private, so this sends
the creation code to a running app instance through SSM Run
Command; the instance connects to RDS from inside the VPC.

Credentials are read locally with your AWS CLI profile and
embedded in the Run Command payload, which is visible in SSM
command history to anyone with access to this AWS account.
Acceptable for a dev portfolio account; do not reuse this
pattern in production.
"""

import json
import subprocess
import sys
import time

REGION = "us-east-1"
ASG_NAME = "cloudops-platform-dev-app-asg"


def run(cmd, cwd=None):
    """Run a command and return its stdout, or exit with its error."""
    result = subprocess.run(cmd, capture_output=True, text=True, cwd=cwd)
    if result.returncode != 0:
        sys.exit(f"{' '.join(cmd)} failed:\n{result.stderr}")
    return result.stdout.strip()


def aws(*args):
    return run(["aws", *args, "--region", REGION])


def terraform_outputs():
    """All root outputs in one call, as a name -> value dict."""
    raw = run(["terraform", "output", "-json"], cwd="environments/dev")
    return {name: item["value"] for name, item in json.loads(raw).items()}


def get_secret(arn):
    raw = aws("secretsmanager", "get-secret-value", "--secret-id", arn,
              "--query", "SecretString", "--output", "text")
    return json.loads(raw)


def find_instance():
    """Wait up to 5 minutes for an ASG instance that SSM can reach."""
    for _ in range(30):
        instance_id = aws(
            "ec2", "describe-instances",
            "--filters",
            f"Name=tag:aws:autoscaling:groupName,Values={ASG_NAME}",
            "Name=instance-state-name,Values=running",
            "--query", "Reservations[0].Instances[0].InstanceId",
            "--output", "text",
        )
        if instance_id not in ("", "None"):
            ping = aws(
                "ssm", "describe-instance-information",
                "--filters", f"Key=InstanceIds,Values={instance_id}",
                "--query", "InstanceInformationList[0].PingStatus",
                "--output", "text",
            )
            if ping == "Online":
                return instance_id
        print("Waiting for an SSM-online instance...")
        time.sleep(10)
    sys.exit("No SSM-online instance found after 5 minutes.")


def remote_code(db_host, master, app):
    """Python code executed on the instance, inside the VPC."""
    return f'''
import pymysql

conn = pymysql.connect(
    host={db_host!r}, port=3306,
    user={master["username"]!r}, password={master["password"]!r},
    database="cloudops", connect_timeout=10, autocommit=True,
)
user = {app["username"]!r}
password = {app["password"]!r}

statements = [
    # Table first, so the grants below have something to attach to
    """CREATE TABLE IF NOT EXISTS notes (
        id INT AUTO_INCREMENT PRIMARY KEY,
        body VARCHAR(255) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)""",
    f"CREATE USER IF NOT EXISTS '{{user}}'@'%' IDENTIFIED BY '{{password}}'",
    # Keep the password in sync with Secrets Manager on re-runs
    f"ALTER USER '{{user}}'@'%' IDENTIFIED BY '{{password}}'",
    # Least privilege: read/insert notes, create tables.
    # No UPDATE, DELETE, DROP, or GRANT.
    f"GRANT SELECT, INSERT ON cloudops.notes TO '{{user}}'@'%'",
    f"GRANT CREATE ON cloudops.* TO '{{user}}'@'%'",
]

cur = conn.cursor()
for statement in statements:
    cur.execute(statement)
cur.execute(f"SHOW GRANTS FOR '{{user}}'@'%'")
for (grant,) in cur.fetchall():
    print(grant)
conn.close()
print("App user is ready.")
'''


def main():
    outputs = terraform_outputs()
    master = get_secret(outputs["db_master_user_secret_arn"])
    app = get_secret(outputs["db_app_user_secret_arn"])
    db_host = outputs["db_endpoint"].split(":")[0]

    instance_id = find_instance()
    print(f"Using instance {instance_id}")

    # SSM can be online before user data finishes building the
    # venv, so the remote command waits for it (up to 10 minutes)
    # instead of failing with "python: not found".
    command = (
        "for i in $(seq 1 60); do "
        "[ -x /opt/cloudops-app/venv/bin/python ] && break; "
        "sleep 10; done\n"
        "cat > /tmp/bootstrap_app_user.py <<'EOF'\n"
        + remote_code(db_host, master, app)
        + "\nEOF\n/opt/cloudops-app/venv/bin/python /tmp/bootstrap_app_user.py"
        + " && rm -f /tmp/bootstrap_app_user.py"
    )
    command_id = aws(
        "ssm", "send-command",
        "--instance-ids", instance_id,
        "--document-name", "AWS-RunShellScript",
        "--parameters", json.dumps({"commands": [command]}),
        "--query", "Command.CommandId", "--output", "text",
    )

    # Poll until the command finishes (venv wait + execution)
    status = "InProgress"
    for _ in range(150):
        time.sleep(5)
        status = aws(
            "ssm", "get-command-invocation",
            "--command-id", command_id, "--instance-id", instance_id,
            "--query", "Status", "--output", "text",
        )
        if status not in ("Pending", "InProgress", "Delayed"):
            break

    print(aws(
        "ssm", "get-command-invocation",
        "--command-id", command_id, "--instance-id", instance_id,
        "--query", "StandardOutputContent", "--output", "text",
    ))
    if status != "Success":
        error = aws(
            "ssm", "get-command-invocation",
            "--command-id", command_id, "--instance-id", instance_id,
            "--query", "StandardErrorContent", "--output", "text",
        )
        sys.exit(f"Bootstrap failed ({status}):\n{error}")
    print("Done. The app should recover within a minute.")


if __name__ == "__main__":
    main()
