# Development Environment Configuration
environment  = "dev"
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
database_name = "devdb"
master_username = "admin"
# master_password = ""  # Set via environment variable: TF_VAR_master_password

# Engine Configuration
engine         = "aurora-mysql"
engine_version = "8.0.mysql_aurora.3.04.0"  # Update to match current version

# Instance Configuration
instance_class = "db.t3.medium"  # Smaller instance for dev
instance_count = 1               # Single instance for dev

# Backup and Maintenance
backup_retention_period      = 3  # Shorter retention for dev
preferred_backup_window      = "03:00-04:00"
preferred_maintenance_window = "sun:04:00-sun:05:00"
skip_final_snapshot         = true   # Can skip for dev
deletion_protection         = false  # Can disable for dev

# Monitoring
enabled_cloudwatch_logs_exports = ["error", "general", "slowquery"]
performance_insights_enabled    = true
performance_insights_retention_period = 7

# Encryption
storage_encrypted = true
# kms_key_id = ""  # Leave empty to use default AWS managed key

# Auto-scaling (disabled for dev)
autoscaling_enabled = false

# Additional Tags
tags = {
  Owner       = "DevTeam"
  CostCenter  = "Development"
  Application = "MyApp"
}
