output "cluster_id" {
  description = "The RDS cluster identifier"
  value       = aws_rds_cluster.main.id
}

output "cluster_arn" {
  description = "The ARN of the RDS cluster"
  value       = aws_rds_cluster.main.arn
}

output "cluster_endpoint" {
  description = "The cluster endpoint (writer)"
  value       = aws_rds_cluster.main.endpoint
}

output "cluster_reader_endpoint" {
  description = "The cluster reader endpoint"
  value       = aws_rds_cluster.main.reader_endpoint
}

output "cluster_port" {
  description = "The port on which the DB accepts connections"
  value       = aws_rds_cluster.main.port
}

output "cluster_database_name" {
  description = "The database name"
  value       = aws_rds_cluster.main.database_name
}

output "cluster_master_username" {
  description = "The master username"
  value       = aws_rds_cluster.main.master_username
  sensitive   = true
}

output "instance_ids" {
  description = "The RDS instance identifiers"
  value       = aws_rds_cluster_instance.main[*].identifier
}

output "instance_endpoints" {
  description = "The connection endpoints for each instance"
  value       = aws_rds_cluster_instance.main[*].endpoint
}

output "security_group_id" {
  description = "The security group ID for the RDS cluster"
  value       = aws_security_group.rds.id
}

output "db_subnet_group_name" {
  description = "The DB subnet group name"
  value       = aws_db_subnet_group.main.name
}

output "cluster_resource_id" {
  description = "The RDS Cluster Resource ID"
  value       = aws_rds_cluster.main.cluster_resource_id
}

output "cluster_hosted_zone_id" {
  description = "The Route53 Hosted Zone ID of the endpoint"
  value       = aws_rds_cluster.main.hosted_zone_id
}
