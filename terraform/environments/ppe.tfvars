# PPE (Pre-Production) Environment Configuration
environment  = "ppe"
project_name = "myapp"
aws_region   = "us-east-1"

# VPC Configuration (Update these with your actual values)
vpc_id     = "vpc-xxxxxxxxxxxxxxxxx"  # Replace with your VPC ID
subnet_ids = [
  "subnet-xxxxxxxxxxxxxxxxx",  # Replace with your subnet IDs
  "subnet-yyyyyyyyyyyyyyyyy",
  "subnet-zzzzzzzzzzzzzzzzz"
]

# Security - Update with your security groups or CIDR blocks
allowed_security_group_ids = []  # Add security group IDs that need access
allowed_cidr_blocks       = []  # Or add CIDR blocks like ["10.0.0.0/16"]

# Database Configuration
database_name = "ppedb"
master_username = "admin"
# master_password = ""  # Set via environment variable: TF_VAR_master_password

# Engine Configuration
engine         = "aurora-mysql"
engine_version = "8.0.mysql_aurora.3.04.0"  # Update to match production version

# Instance Configuration
instance_class = "db.r6g.xlarge"  # Production-like instance for PPE
instance_count = 2                # Writer + 1 reader for PPE

# Backup and Maintenance
backup_retention_period      = 14  # Longer retention for PPE
preferred_backup_window      = "03:00-04:00"
preferred_maintenance_window = "sun:04:00-sun:05:00"
skip_final_snapshot         = false  # Take final snapshot
deletion_protection         = true   # Enable protection for PPE

# Monitoring
enabled_cloudwatch_logs_exports = ["audit", "error", "general", "slowquery"]
performance_insights_enabled    = true
performance_insights_retention_period = 31

# Encryption
storage_encrypted = true
# kms_key_id = ""  # Specify custom KMS key for production-like security

# Auto-scaling
autoscaling_enabled     = true
autoscaling_min_capacity = 1
autoscaling_max_capacity = 4
autoscaling_target_cpu   = 70

# Additional Tags
tags = {
  Owner       = "DevOpsTeam"
  CostCenter  = "PreProduction"
  Application = "MyApp"
  Critical    = "High"
}
