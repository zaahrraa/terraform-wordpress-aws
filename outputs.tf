output "alb_dns_name" {
  description = "Public URL to access your WordPress site"
  value       = aws_lb.wordpress.dns_name
}

output "rds_endpoint" {
  description = "RDS MySQL endpoint (private, not internet accessible)"
  value       = aws_db_instance.wordpress.address
  sensitive   = true 
}