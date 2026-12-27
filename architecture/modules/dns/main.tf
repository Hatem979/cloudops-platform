resource "aws_route53_zone" "main_zone" {
  name    = var.domain_name
  comment = "Hosted zone for ${var.name_prefix}"

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-hosted-zone"
    Tier = "Edge"
  })

  lifecycle {
    prevent_destroy = true
  }
}
