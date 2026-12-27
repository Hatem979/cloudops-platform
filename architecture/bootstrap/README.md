# Bootstrap: Remote State Bucket

## Overview

This is a one-time, standalone Terraform root that creates the
S3 bucket holding the platform's remote Terraform state. It is
deliberately **not** a module and does not belong under
`modules/`: it runs once, with its own local state, before the
main environments can use a remote backend at all. This is the
classic chicken-and-egg problem of remote state — something has
to create the bucket before state can live in it.

## Why Remote State

Local state is fragile and dangerous for anything beyond a solo
experiment:

- It lives on one machine; lose the disk, lose the record of
  everything Terraform manages.
- It contains sensitive values in plain text — in this project,
  the origin-header secret and the generated application
  database password. It must never be committed to Git, and it
  should be encrypted at rest with access controlled by IAM.
- Without locking, two applies at once can corrupt it.

The S3 backend solves all three: versioned, encrypted storage
with native state locking.

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_s3_bucket` | The state bucket, protected by `prevent_destroy` |
| `aws_s3_bucket_versioning` | Every state version kept; bad applies are recoverable |
| `aws_s3_bucket_server_side_encryption_configuration` | AES256 encryption at rest by default |
| `aws_s3_bucket_public_access_block` | All four public-access blocks on; state is never public |

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `"us-east-1"` | Region for the state bucket |
| `bucket_name` | `string` | — (required) | Globally unique S3 bucket name for Terraform state |

## Outputs

| Name | Description |
|---|---|
| `state_bucket_name` | Bucket to use in the backend configuration |

## One-Time Setup

Run this once, from this directory:

```bash
terraform init
terraform apply -var="bucket_name=<globally-unique-name>"
```

Then point the environment at the bucket. In
`environments/dev/`, copy `backend.tf.example` to `backend.tf`,
set the bucket name, and migrate the existing local state:

```bash
terraform init -migrate-state
terraform plan   # expect: no changes
```

The backend configuration uses S3-native locking
(`use_lockfile = true`, Terraform ≥ 1.10), so no DynamoDB table
is needed:

```hcl
terraform {
  backend "s3" {
    bucket       = "<globally-unique-name>"
    key          = "environments/dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

After migration, this bootstrap root is not run again. Its own
small local state file records the bucket; keep it somewhere
safe, or import the bucket into the main state later if the
bucket itself should be managed there.

## Design Decisions

### `prevent_destroy` on the bucket

Deleting the state bucket deletes the record of the entire
platform. The lifecycle guard makes that a deliberate,
code-changing act rather than an accidental `terraform destroy`.

### Versioning is the recovery mechanism

State versioning means every apply keeps the previous state.
If an apply corrupts state or a resource is removed by mistake,
an earlier version can be restored from S3 instead of
rebuilding state by hand with imports.

### Separate root, separate state

The bootstrap has its own provider block and variables because
it cannot depend on the environments it enables. Keeping it
minimal — one bucket and its guardrails — keeps the one-time
step boring and safe.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
