resource "aws_sns_topic" "alerts" {
  name = "${var.name_prefix}-alerts"

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-alerts"
    Tier = "Monitoring"
  })
}

resource "aws_sns_topic_subscription" "email" {
  count = var.notification_email == null ? 0 : 1

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.notification_email
}

locals {
  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# ALB alarms 

resource "aws_cloudwatch_metric_alarm" "unhealthy_hosts" {
  alarm_name          = "${var.name_prefix}-unhealthy-hosts"
  alarm_description   = "At least one app instance is failing ALB health checks"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
    TargetGroup  = var.target_group_arn_suffix
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}
  


#  ASG / instance alarms 

resource "aws_cloudwatch_metric_alarm" "asg_cpu_high" {
  alarm_name          = "${var.name_prefix}-asg-cpu-high"
  alarm_description   = "Average ASG CPU above 80% (scaling target is 60%)"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    AutoScalingGroupName = var.autoscaling_group_name
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

resource "aws_cloudwatch_metric_alarm" "asg_memory_high" {
  alarm_name          = "${var.name_prefix}-asg-memory-high"
  alarm_description   = "Average ASG memory usage above 85%"
  namespace           = var.name_prefix
  metric_name         = "mem_used_percent"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 85
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    AutoScalingGroupName = var.autoscaling_group_name
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

resource "aws_cloudwatch_metric_alarm" "asg_disk_high" {
  alarm_name          = "${var.name_prefix}-asg-disk-high"
  alarm_description   = "Average ASG root disk usage above 85%"
  namespace           = var.name_prefix
  metric_name         = "disk_used_percent"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 85
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    AutoScalingGroupName = var.autoscaling_group_name
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

# RDS alarms

resource "aws_cloudwatch_metric_alarm" "db_cpu_high" {
  alarm_name          = "${var.name_prefix}-db-cpu-high"
  alarm_description   = "RDS CPU above 80%"
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

resource "aws_cloudwatch_metric_alarm" "db_connections_high" {
  alarm_name          = "${var.name_prefix}-db-connections-high"
  alarm_description   = "RDS connection count above 50"
  namespace           = "AWS/RDS"
  metric_name         = "DatabaseConnections"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 50
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

resource "aws_cloudwatch_metric_alarm" "db_free_storage_low" {
  alarm_name          = "${var.name_prefix}-db-storage-low"
  alarm_description   = "RDS free storage below 2 GiB"
  namespace           = "AWS/RDS"
  metric_name         = "FreeStorageSpace"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  threshold           = 2147483648
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}



#  App error logs 

resource "aws_cloudwatch_log_metric_filter" "app_errors" {
  name           = "${var.name_prefix}-app-errors"
  log_group_name = var.app_log_group_name
  pattern        = "ERROR"

  metric_transformation {
    name          = "AppErrorCount"
    namespace     = var.name_prefix
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "app_errors" {
  alarm_name          = "${var.name_prefix}-app-errors"
  alarm_description   = "Flask app logged 5 or more errors in 5 minutes"
  namespace           = var.name_prefix
  metric_name         = "AppErrorCount"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}


# Error-rate alarms 

resource "aws_cloudwatch_metric_alarm" "target_5xx_rate" {
  alarm_name          = "${var.name_prefix}-target-5xx-rate"
  alarm_description   = "Target 5xx error rate above 5% of requests"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  threshold           = 5
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "e1"
    expression  = "IF(m2 >= 20, 100 * m1 / m2, 0)"
    label       = "Target 5xx rate %"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      period      = 300
      stat        = "Sum"
      dimensions = {
        LoadBalancer = var.alb_arn_suffix
        TargetGroup  = var.target_group_arn_suffix
      }
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      period      = 300
      stat        = "Sum"
      dimensions = {
        LoadBalancer = var.alb_arn_suffix
        TargetGroup  = var.target_group_arn_suffix
      }
    }
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

resource "aws_cloudwatch_metric_alarm" "target_4xx_rate" {
  alarm_name          = "${var.name_prefix}-target-4xx-rate"
  alarm_description   = "Target 4xx error rate above 20% of requests"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  threshold           = 20
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "e1"
    expression  = "IF(m2 >= 20, 100 * m1 / m2, 0)"
    label       = "Target 4xx rate %"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_4XX_Count"
      period      = 300
      stat        = "Sum"
      dimensions = {
        LoadBalancer = var.alb_arn_suffix
        TargetGroup  = var.target_group_arn_suffix
      }
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      period      = 300
      stat        = "Sum"
      dimensions = {
        LoadBalancer = var.alb_arn_suffix
        TargetGroup  = var.target_group_arn_suffix
      }
    }
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

# p95 latency catches slow-tail requests that the average hides.
resource "aws_cloudwatch_metric_alarm" "target_latency_p95" {
  alarm_name          = "${var.name_prefix}-latency-p95-high"
  alarm_description   = "Target response time p95 above 2 seconds"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = 2
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
    TargetGroup  = var.target_group_arn_suffix
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

# Capacity and database health 

resource "aws_cloudwatch_metric_alarm" "asg_capacity_shortage" {
  alarm_name          = "${var.name_prefix}-asg-capacity-shortage"
  alarm_description   = "ASG in-service instances below desired capacity for 5 minutes"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 5
  datapoints_to_alarm = 5
  threshold           = 0
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "e1"
    expression  = "m1 - m2"
    label       = "Missing instances"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/AutoScaling"
      metric_name = "GroupDesiredCapacity"
      period      = 60
      stat        = "Average"
      dimensions = {
        AutoScalingGroupName = var.autoscaling_group_name
      }
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/AutoScaling"
      metric_name = "GroupInServiceInstances"
      period      = 60
      stat        = "Average"
      dimensions = {
        AutoScalingGroupName = var.autoscaling_group_name
      }
    }
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}


resource "aws_cloudwatch_metric_alarm" "db_freeable_memory_low" {
  alarm_name          = "${var.name_prefix}-db-memory-low"
  alarm_description   = "RDS freeable memory below 50 MiB"
  namespace           = "AWS/RDS"
  metric_name         = "FreeableMemory"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 52428800
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}


resource "aws_cloudwatch_log_metric_filter" "db_failures" {
  name           = "${var.name_prefix}-db-failures"
  log_group_name = var.app_log_group_name
  pattern        = "?\"DB health check failed\" ?\"Listing notes failed\" ?\"Creating note failed\""

  metric_transformation {
    name          = "DBFailureCount"
    namespace     = var.name_prefix
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "db_failures" {
  alarm_name          = "${var.name_prefix}-db-connection-failures"
  alarm_description   = "App failed to reach the database 3 or more times in 5 minutes"
  namespace           = var.name_prefix
  metric_name         = "DBFailureCount"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 3
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  alarm_actions = local.alarm_actions
  ok_actions    = local.ok_actions

  tags = merge(var.common_tags, { Tier = "Monitoring" })
}

# Cost guardrail: email when the month is heading over budget.
resource "aws_budgets_budget" "monthly" {
  count = var.notification_email == null ? 0 : 1

  name         = "${var.name_prefix}-monthly-budget"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.notification_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.notification_email]
  }
}



resource "aws_autoscaling_notification" "asg_events" {
  group_names = [var.autoscaling_group_name]
  topic_arn   = aws_sns_topic.alerts.arn

  notifications = [
    "autoscaling:EC2_INSTANCE_LAUNCH",
    "autoscaling:EC2_INSTANCE_TERMINATE",
    "autoscaling:EC2_INSTANCE_LAUNCH_ERROR",
    "autoscaling:EC2_INSTANCE_TERMINATE_ERROR",
  ]
}
