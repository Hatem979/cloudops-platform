# Scripts

## Overview

Operational automation that Terraform cannot express. Currently
one script: `bootstrap-app-db-user.py`, which creates the
least-privilege application database user after every startup.

## Why This Script Exists

Two facts collide:

1. The application must connect to RDS as a least-privilege
   user (`cloudops_app`: SELECT/INSERT on `notes`, CREATE for
   schema), never as the master user. Terraform creates that
   user's credentials in Secrets Manager.
2. The user itself lives **inside** MySQL, and RDS sits in
   private subnets with no public access. Terraform, running
   outside the VPC, cannot connect to create it.

And because teardown destroys the database to save cost, every
startup recreates RDS empty — so the user must be re-created
after every startup, not once. A manual procedure would be a
recurring chore and a recurring chance to paste the wrong
thing into a shell. This script automates it end to end.

## How It Works

```text
Local machine                          AWS
-------------                          ---
terraform output  ----------------->   root outputs (secret ARNs, endpoint)
AWS CLI           ----------------->   Secrets Manager (master + app credentials)
AWS CLI           ----------------->   find a running ASG instance, SSM-online
SSM Run Command   ----------------->   instance runs embedded Python
                                          |
                                          +--> RDS MySQL (private)
                                               CREATE/ALTER USER + GRANTs
poll invocation   <-----------------   grants printed as proof
```

Step by step:

1. Reads all Terraform root outputs in one call
   (`terraform output -json` from `environments/dev`).
2. Fetches the master and app credentials from Secrets Manager
   with the local AWS CLI profile.
3. Waits up to 5 minutes for an ASG instance that is running
   and reachable through SSM.
4. Sends a small Python program to that instance via SSM Run
   Command (`AWS-RunShellScript`). The instance connects to RDS
   from inside the VPC, creates the `notes` table if needed,
   creates or updates the app user, and applies least-privilege
   grants.
5. Polls the command, prints the resulting `SHOW GRANTS`
   output as verification, and fails loudly with stderr if
   anything went wrong.

The script is idempotent: re-running it re-syncs the password
with Secrets Manager and re-applies the same grants.

## Usage

From the project root, after `startup.sh` (which already calls
it), or manually any time the app cannot authenticate:

```bash
python3 scripts/bootstrap-app-db-user.py
```

Requirements: AWS CLI configured with access to this account,
Terraform state reachable (remote backend), and the stack
running so an SSM-online instance exists.

## Security Tradeoff

Credentials are embedded in the SSM Run Command payload, which
is visible in SSM command history to anyone with access to this
AWS account. That is an accepted tradeoff for a single-operator
dev portfolio account, and it is stated in the script itself.

Production alternatives would avoid sending credentials
through command history entirely: a Lambda function inside the
VPC triggered after provisioning, an ECS/EC2 one-off task with
its own IAM role reading Secrets Manager directly, or RDS
Proxy with IAM authentication removing database passwords from
the path altogether.

## Files

| File | Purpose |
|---|---|
| `bootstrap-app-db-user.py` | Create/sync the least-privilege app DB user after startup |
