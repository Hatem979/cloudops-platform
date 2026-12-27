output "hosted_zone_id" {
  description = "ID of the Route 53 hosted zone"
  value       = aws_route53_zone.main_zone.zone_id
}

output "name_servers" {
  description = "Name servers to set at the domain registrar"
  value       = aws_route53_zone.main_zone.name_servers
}
