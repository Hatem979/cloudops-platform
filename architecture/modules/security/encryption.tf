data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_iam_policy_document" "kms_key_policy" {
  statement {
    sid    = "EnableIAMPermissions"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }

    actions   = ["kms:*"]
    resources = ["*"]
  }

  # Allow the Auto Scaling service-linked role to use the key for encrypted EBS volumes.
  statement {
    sid    = "AllowAutoScalingServiceLinkedRoleUseOfTheKey"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling"]
    }

    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey",
    ]
    resources = ["*"]
  }

  # Allow the same role to create grants for AWS resources (persistent EBS volumes attached to ASG instances).
  statement {
    sid    = "AllowAutoScalingServiceLinkedRoleCreateGrant"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling"]
    }

    actions   = ["kms:CreateGrant"]
    resources = ["*"]

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
}

resource "aws_kms_key" "kms_key" {
  description             = "Customer Managed Key for ${var.name_prefix} (EBS, RDS, S3)"
  deletion_window_in_days = var.kms_deletion_window_in_days
  enable_key_rotation     = true
  rotation_period_in_days = var.kms_rotation_period_in_days
  policy                  = data.aws_iam_policy_document.kms_key_policy.json

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-kms-key"
    Tier = "Security"
  })
}

resource "aws_kms_alias" "kms_alias" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.kms_key.key_id
}
