# Networking Module

## Overview

This module builds the network foundation for the platform: one
VPC spanning two Availability Zones, with three subnet tiers per
AZ — public, private application, and private database — plus
internet egress for the application tier and VPC Flow Logs for
network troubleshooting.

The design follows one rule: **each tier gets exactly the
connectivity it needs, and nothing more.**

| Tier | Purpose | Internet access |
|---|---|---|
| Public | Load balancer and NAT Gateways | Direct, via Internet Gateway |
| Private App | Application instances | Outbound only, via NAT Gateway |
| Private Database | RDS | None — VPC-local traffic only |

## Architecture

```text
                         Internet
                             |
                      Internet Gateway
                             |
        +--------------------+--------------------+
        | AZ-a               | AZ-b               |
        |                    |                    |
        | Public subnet      | Public subnet      |
        |  ALB, NAT Gateway  |  ALB, NAT Gateway  |
        |        |           |        |           |
        | Private App subnet | Private App subnet |
        |  EC2 (ASG)         |  EC2 (ASG)         |
        |        |           |        |           |
        | Private DB subnet  | Private DB subnet  |
        |  RDS Primary       |  RDS Standby       |
        +--------------------+--------------------+
                  VPC (DNS support + hostnames)
```

## Resources Created

| Resource | Count | Notes |
|---|---|---|
| `aws_vpc` | 1 | DNS support and hostnames enabled |
| `aws_subnet` (public) | 2 | One per AZ, no auto-assigned public IPs |
| `aws_subnet` (private app) | 2 | One per AZ |
| `aws_subnet` (private db) | 2 | One per AZ, no internet route |
| `aws_internet_gateway` | 1 | Attached to the VPC |
| `aws_eip` + `aws_nat_gateway` | 2 each | One per AZ, toggleable (see below) |
| `aws_route_table` | 5 | 1 public, 2 private app, 2 private db |
| `aws_flow_log` | 1 | All traffic to CloudWatch Logs |
| `aws_cloudwatch_log_group` | 1 | 14-day retention |
| `aws_iam_role` + policy | 1 each | Scoped to the flow-log group only |

## Routing Design

- **Public subnets** share one route table with a default route
  to the Internet Gateway.
- **Private app subnets** each have their own route table with a
  default route to the NAT Gateway **in the same AZ**. An AZ
  failure therefore cannot black-hole egress for the surviving
  AZ, and traffic never crosses AZ boundaries to reach the
  internet.
- **Private DB subnets** have route tables with **no default
  route at all**. The database can only talk inside the VPC;
  there is no path to or from the internet, by design.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `availability_zones` | `list(string)` | — (required) | Exactly two unique AZs (validated) |
| `vpc_cidr` | `string` | — (required) | CIDR block for the VPC |
| `public_subnet_cidrs` | `list(string)` | — (required) | Exactly two CIDRs, one per AZ (validated) |
| `private_app_subnet_cidrs` | `list(string)` | — (required) | Exactly two CIDRs, one per AZ (validated) |
| `private_db_subnet_cidrs` | `list(string)` | — (required) | Exactly two CIDRs, one per AZ (validated) |
| `enable_nat_gateways` | `bool` | `true` | Create NAT Gateways for private app subnets |

Subnet CIDR lists are matched to AZs by position: index 0 goes to
`availability_zones[0]`, index 1 to `availability_zones[1]`.

## Outputs

| Name | Description |
|---|---|
| `vpc_id` | ID of the main VPC |
| `vpc_cidr` | CIDR block of the VPC |
| `availability_zones` | Availability Zones used by the network |
| `internet_gateway_id` | ID of the Internet Gateway |
| `public_subnet_ids` | Map of public subnet IDs by AZ |
| `private_app_subnet_ids` | Map of private app subnet IDs by AZ |
| `private_db_subnet_ids` | Map of private DB subnet IDs by AZ |
| `nat_gateway_ids` | Map of NAT Gateway IDs by AZ (empty when disabled) |
| `public_route_table_id` | ID of the public route table |
| `private_app_route_table_ids` | Map of private app route table IDs by AZ |
| `private_db_route_table_ids` | Map of private DB route table IDs by AZ |

Subnet outputs are maps keyed by AZ, so consumers can select a
specific AZ or use `values(...)` for a plain list.

## Usage

```hcl
module "networking" {
  source = "../../modules/networking"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  availability_zones       = ["us-east-1a", "us-east-1b"]
  vpc_cidr                 = "10.20.0.0/16"
  public_subnet_cidrs      = ["10.20.1.0/24", "10.20.2.0/24"]
  private_app_subnet_cidrs = ["10.20.11.0/24", "10.20.12.0/24"]
  private_db_subnet_cidrs  = ["10.20.21.0/24", "10.20.22.0/24"]

  enable_nat_gateways = true
}
```

## Design Decisions

### One NAT Gateway per AZ

A single shared NAT Gateway would be cheaper, but it creates a
cross-AZ dependency: if that AZ fails, the surviving AZ loses
internet egress too — and with it SSM access, package installs,
and AWS API calls from instances. One NAT per AZ keeps each AZ
self-contained. The cost tradeoff is explicit and accepted.

### `enable_nat_gateways` toggle

NAT Gateways are the most expensive idle resource in this
architecture (roughly half the daily running cost of the dev
environment). Setting `enable_nat_gateways = false` removes the
NAT Gateways, their Elastic IPs, and the private app default
routes, while keeping the VPC, subnets, and route tables intact.
This is what makes the project's safe-teardown workflow possible:
the expensive egress path is destroyed overnight and recreated on
startup, without touching DNS, certificates, or addressing.

### No public IPs, anywhere

`map_public_ip_on_launch = false` on every subnet, including the
public tier. The only resources with public addresses are the
load balancer and the NAT Gateways, which get them explicitly.
Nothing launched into these subnets is accidentally exposed.

### Database tier has no egress

The private DB route tables intentionally contain no default
route. Even a compromised database instance has no path to the
internet. Application-to-database traffic is VPC-local and does
not depend on NAT or the Internet Gateway.

### VPC Flow Logs always on

Flow logs capture `ALL` traffic (accepted and rejected) to a
dedicated CloudWatch log group with 14-day retention. Rejected
records are the evidence that proves a security group or route
is blocking traffic during an incident. The IAM role is scoped
to this log group only.

### Exactly two AZs, validated

Input validations require exactly two unique AZs and two CIDRs
per tier. The module is deliberately opinionated: it models a
two-AZ production pattern rather than a general-purpose network
builder, and fails fast on misconfiguration instead of producing
a silently unbalanced network.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
