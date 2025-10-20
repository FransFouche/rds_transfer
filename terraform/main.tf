# DB Subnet Group
resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-${var.environment}-subnet-group"
  subnet_ids = var.subnet_ids

  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-subnet-group"
      Environment = var.environment
    },
    var.tags
  )
}

# Security Group for RDS
resource "aws_security_group" "rds" {
  name_prefix = "${var.project_name}-${var.environment}-rds-"
  description = "Security group for ${var.environment} RDS cluster"
  vpc_id      = var.vpc_id

  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-rds-sg"
      Environment = var.environment
    },
    var.tags
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Security Group Rules
resource "aws_security_group_rule" "rds_ingress_from_sg" {
  count                    = length(var.allowed_security_group_ids)
  type                     = "ingress"
  from_port                = 3306
  to_port                  = 3306
  protocol                 = "tcp"
  source_security_group_id = var.allowed_security_group_ids[count.index]
  security_group_id        = aws_security_group.rds.id
  description              = "Allow MySQL access from security group"
}

resource "aws_security_group_rule" "rds_ingress_from_cidr" {
  count             = length(var.allowed_cidr_blocks) > 0 ? 1 : 0
  type              = "ingress"
  from_port         = 3306
  to_port           = 3306
  protocol          = "tcp"
  cidr_blocks       = var.allowed_cidr_blocks
  security_group_id = aws_security_group.rds.id
  description       = "Allow MySQL access from CIDR blocks"
}

resource "aws_security_group_rule" "rds_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.rds.id
  description       = "Allow all outbound traffic"
}

# RDS Cluster Parameter Group
resource "aws_rds_cluster_parameter_group" "main" {
  name_prefix = "${var.project_name}-${var.environment}-cluster-"
  family      = var.engine == "aurora-mysql" ? "aurora-mysql8.0" : "aurora-postgresql14"
  description = "Cluster parameter group for ${var.environment}"

  # MySQL-specific parameters
  dynamic "parameter" {
    for_each = var.engine == "aurora-mysql" ? [1] : []
    content {
      name  = "character_set_server"
      value = "utf8mb4"
    }
  }

  dynamic "parameter" {
    for_each = var.engine == "aurora-mysql" ? [1] : []
    content {
      name  = "collation_server"
      value = "utf8mb4_unicode_ci"
    }
  }

  dynamic "parameter" {
    for_each = var.engine == "aurora-mysql" ? [1] : []
    content {
      name  = "max_connections"
      value = "1000"
    }
  }

  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-cluster-params"
      Environment = var.environment
    },
    var.tags
  )

  lifecycle {
    create_before_destroy = true
  }
}

# DB Parameter Group
resource "aws_db_parameter_group" "main" {
  name_prefix = "${var.project_name}-${var.environment}-db-"
  family      = var.engine == "aurora-mysql" ? "aurora-mysql8.0" : "aurora-postgresql14"
  description = "DB parameter group for ${var.environment}"

  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-db-params"
      Environment = var.environment
    },
    var.tags
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Random password generation (use AWS Secrets Manager in production)
resource "random_password" "master" {
  count   = var.master_password == "" ? 1 : 0
  length  = 16
  special = true
}

# RDS Aurora Cluster
resource "aws_rds_cluster" "main" {
  cluster_identifier     = "${var.project_name}-${var.environment}-cluster"
  engine                 = var.engine
  engine_version         = var.engine_version
  database_name          = var.database_name
  master_username        = var.master_username
  master_password        = var.master_password != "" ? var.master_password : random_password.master[0].result
  
  db_subnet_group_name            = aws_db_subnet_group.main.name
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.main.name
  vpc_security_group_ids          = [aws_security_group.rds.id]
  
  backup_retention_period      = var.backup_retention_period
  preferred_backup_window      = var.preferred_backup_window
  preferred_maintenance_window = var.preferred_maintenance_window
  
  enabled_cloudwatch_logs_exports = var.enabled_cloudwatch_logs_exports
  
  storage_encrypted = var.storage_encrypted
  kms_key_id        = var.kms_key_id != "" ? var.kms_key_id : null
  
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${var.project_name}-${var.environment}-final-snapshot-${formatdate("YYYY-MM-DD-hhmm", timestamp())}"
  deletion_protection       = var.deletion_protection
  
  apply_immediately = false
  
  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-cluster"
      Environment = var.environment
    },
    var.tags
  )

  lifecycle {
    ignore_changes = [
      final_snapshot_identifier,
    ]
  }
}

# RDS Cluster Instances
resource "aws_rds_cluster_instance" "main" {
  count              = var.instance_count
  identifier         = "${var.project_name}-${var.environment}-instance-${count.index + 1}"
  cluster_identifier = aws_rds_cluster.main.id
  
  instance_class = var.instance_class
  engine         = aws_rds_cluster.main.engine
  engine_version = aws_rds_cluster.main.engine_version
  
  db_parameter_group_name = aws_db_parameter_group.main.name
  
  performance_insights_enabled    = var.performance_insights_enabled
  performance_insights_retention_period = var.performance_insights_enabled ? var.performance_insights_retention_period : null
  
  publicly_accessible = false
  
  apply_immediately = false
  
  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-instance-${count.index + 1}"
      Environment = var.environment
      Role        = count.index == 0 ? "writer" : "reader"
    },
    var.tags
  )
}

# CloudWatch Alarms for monitoring
resource "aws_cloudwatch_metric_alarm" "cpu_utilization" {
  count               = var.instance_count
  alarm_name          = "${var.project_name}-${var.environment}-instance-${count.index + 1}-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = "300"
  statistic           = "Average"
  threshold           = "80"
  alarm_description   = "This metric monitors RDS CPU utilization"
  
  dimensions = {
    DBInstanceIdentifier = aws_rds_cluster_instance.main[count.index].identifier
  }
  
  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-cpu-alarm-${count.index + 1}"
      Environment = var.environment
    },
    var.tags
  )
}

resource "aws_cloudwatch_metric_alarm" "database_connections" {
  count               = var.instance_count
  alarm_name          = "${var.project_name}-${var.environment}-instance-${count.index + 1}-connections"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "DatabaseConnections"
  namespace           = "AWS/RDS"
  period              = "300"
  statistic           = "Average"
  threshold           = "800"
  alarm_description   = "This metric monitors RDS database connections"
  
  dimensions = {
    DBInstanceIdentifier = aws_rds_cluster_instance.main[count.index].identifier
  }
  
  tags = merge(
    {
      Name        = "${var.project_name}-${var.environment}-connections-alarm-${count.index + 1}"
      Environment = var.environment
    },
    var.tags
  )
}

# Auto-scaling for read replicas (optional)
resource "aws_appautoscaling_target" "read_replica" {
  count              = var.autoscaling_enabled && var.instance_count > 1 ? 1 : 0
  max_capacity       = var.autoscaling_max_capacity
  min_capacity       = var.autoscaling_min_capacity
  resource_id        = "cluster:${aws_rds_cluster.main.cluster_identifier}"
  scalable_dimension = "rds:cluster:ReadReplicaCount"
  service_namespace  = "rds"
}

resource "aws_appautoscaling_policy" "read_replica" {
  count              = var.autoscaling_enabled && var.instance_count > 1 ? 1 : 0
  name               = "${var.project_name}-${var.environment}-read-replica-autoscaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.read_replica[0].resource_id
  scalable_dimension = aws_appautoscaling_target.read_replica[0].scalable_dimension
  service_namespace  = aws_appautoscaling_target.read_replica[0].service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "RDSReaderAverageCPUUtilization"
    }
    target_value = var.autoscaling_target_cpu
  }
}
