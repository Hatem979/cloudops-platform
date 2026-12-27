resource "aws_launch_template" "app_lt" {
  name_prefix   = "${var.name_prefix}-app-"
  description   = "Launch template for ${var.name_prefix} app instances"
  image_id      = var.ami_id
  instance_type = var.instance_type

  iam_instance_profile {
    name = var.ec2_instance_profile_name
  }

  network_interfaces {
    associate_public_ip_address = false
    security_groups             = [var.app_security_group_id]
  }

  # Root EBS volume encrypted with the Customer Managed Key

  block_device_mappings {
    device_name = "/dev/sda1"

    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = var.kms_key_arn
      delete_on_termination = true
    }
  }

  # IMDSv2 required
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # base64gzip: the rendered script (with the app embedded) exceeds
  # the 16 KB EC2 user data limit uncompressed; cloud-init unpacks it.
  user_data = base64gzip(templatefile("${path.module}/user_data.sh", {
    project_name     = var.project_name
    name_prefix      = var.name_prefix
    app_port         = var.app_port
    aws_region       = var.aws_region
    db_host          = var.db_host
    db_port          = var.db_port
    db_name          = var.db_name
    db_secret_arn    = var.db_secret_arn
    app_py           = file("${path.module}/../../app/app.py")
    requirements_txt = file("${path.module}/../../app/requirements.txt")
    index_html       = file("${path.module}/../../app/static/index.html")
  }))

  tag_specifications {
    resource_type = "instance"

    tags = merge(var.common_tags, {
      Name = "${var.name_prefix}-app"
      Tier = "Private-App"
    })
  }

  tag_specifications {
    resource_type = "volume"

    tags = merge(var.common_tags, {
      Name = "${var.name_prefix}-app-root-volume"
      Tier = "Private-App"
    })
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-app-lt"
    Tier = "Private-App"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "app_asg" {
  name                = "${var.name_prefix}-app-asg"
  vpc_zone_identifier = var.private_app_subnet_ids

  min_size         = var.asg_min_size
  desired_capacity = var.asg_desired_capacity
  max_size         = var.asg_max_size

  launch_template {
    id      = aws_launch_template.app_lt.id
    version = aws_launch_template.app_lt.latest_version
  }

  # Group metrics feed the capacity-shortage alarm and dashboard
  enabled_metrics = [
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
  ]

  # ELB = the ALB target group health checks decide instance health
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period

  # Roll out launch template changes gradually
  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 100
      max_healthy_percentage = 150
      instance_warmup        = 300
    }
  }

  dynamic "tag" {
    for_each = merge(var.common_tags, {
      Name = "${var.name_prefix}-app"
      Tier = "Private-App"
    })

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}


resource "aws_autoscaling_attachment" "app_attachment" {
  autoscaling_group_name = aws_autoscaling_group.app_asg.name
  lb_target_group_arn    = var.target_group_arn
}


resource "aws_autoscaling_policy" "cpu_target_tracking" {
  name                   = "${var.name_prefix}-cpu-target-tracking"
  autoscaling_group_name = aws_autoscaling_group.app_asg.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value     = var.asg_cpu_target
    disable_scale_in = false
  }
}


resource "aws_cloudwatch_log_group" "nginx_access" {
  name              = "/${var.name_prefix}/nginx/access"
  retention_in_days = var.log_retention_in_days

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-nginx-access-logs"
    Tier = "Private-App"
  })
}

resource "aws_cloudwatch_log_group" "nginx_error" {
  name              = "/${var.name_prefix}/nginx/error"
  retention_in_days = var.log_retention_in_days

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-nginx-error-logs"
    Tier = "Private-App"
  })
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/${var.name_prefix}/app"
  retention_in_days = var.log_retention_in_days

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-app-logs"
    Tier = "Private-App"
  })
}

