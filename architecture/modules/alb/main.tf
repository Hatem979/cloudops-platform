resource "aws_lb" "alb" {
  name               = "${var.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  ip_address_type    = "ipv4"
  security_groups    = [var.alb_security_group_id]
  subnets            = var.public_subnet_ids

  enable_deletion_protection = var.enable_deletion_protection
  drop_invalid_header_fields = true

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-alb"
    Tier = "Public"
  })
}

resource "aws_lb_target_group" "app_tg" {
  name        = "${var.name_prefix}-app-tg"
  port        = var.app_port
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = var.vpc_id

  health_check {
    protocol            = "HTTP"
    path                = var.health_check_path
    port                = "traffic-port"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-app-tg"
    Tier = "Public"
  })
}

# HTTP exists only to redirect to HTTPS.
resource "aws_lb_listener" "http_listener" {
  load_balancer_arn = aws_lb.alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-http-listener"
    Tier = "Public"
  })
}

resource "aws_lb_listener" "https_listener" {
  load_balancer_arn = aws_lb.alb.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  # With a secret configured, the default is 403 and only requests
  # carrying the CloudFront custom header are forwarded .
  dynamic "default_action" {
    for_each = var.origin_header_secret == null ? [1] : []
    content {
      type             = "forward"
      target_group_arn = aws_lb_target_group.app_tg.arn
    }
  }

  dynamic "default_action" {
    for_each = var.origin_header_secret == null ? [] : [1]
    content {
      type = "fixed-response"
      fixed_response {
        content_type = "text/plain"
        message_body = "Forbidden"
        status_code  = "403"
      }
    }
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-https-listener"
    Tier = "Public"
  })
}

# DNS name for the ALB itself, used as the CloudFront origin so the origin connection can use HTTPS with a valid certificate.
resource "aws_route53_record" "origin" {
  count = var.hosted_zone_id == null || var.origin_domain_name == null ? 0 : 1

  zone_id = var.hosted_zone_id
  name    = var.origin_domain_name
  type    = "A"

  alias {
    name                   = aws_lb.alb.dns_name
    zone_id                = aws_lb.alb.zone_id
    evaluate_target_health = true
  }
}

# Forward only requests that carry the secret header CloudFront adds.
resource "aws_lb_listener_rule" "origin_verify" {
  count = var.origin_header_secret != null ? 1 : 0

  listener_arn = aws_lb_listener.https_listener.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app_tg.arn
  }

  condition {
    http_header {
      http_header_name = "X-Origin-Verify"
      values           = [var.origin_header_secret]
    }
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-origin-verify"
    Tier = "Public"
  })
}

moved {
  from = aws_lb_listener.https_listener[0]
  to   = aws_lb_listener.https_listener
}