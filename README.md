# RDS Instance Separation Project

This project provides a complete Terraform-based solution to separate a shared RDS instance hosting multiple environments (DEV, UAT, PPE) into three independent Aurora clusters.

## 📋 Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Project Structure](#project-structure)
- [Configuration](#configuration)
- [Deployment](#deployment)
- [Migration Process](#migration-process)
- [Helper Scripts](#helper-scripts)
- [Monitoring and Maintenance](#monitoring-and-maintenance)
- [Cost Considerations](#cost-considerations)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)

## 🎯 Overview

### Current State
Single RDS instance hosting:
- DEV database
- UAT database
- PPE database

### Target State
Three independent Aurora clusters:
- **DEV Cluster**: Single writer instance (db.t3.medium)
- **UAT Cluster**: Writer + 1 reader with auto-scaling (db.r6g.large)
- **PPE Cluster**: Writer + 1 reader with auto-scaling (db.r6g.xlarge)

### Benefits
- ✅ **Isolation**: Each environment operates independently
- ✅ **Scalability**: Different instance sizes per environment
- ✅ **Reliability**: Failures in one environment don't affect others
- ✅ **Security**: Separate security groups and access controls
- ✅ **Cost Optimization**: Right-size resources per environment needs
- ✅ **Performance**: Dedicated resources improve performance
- ✅ **Maintenance**: Independent upgrade schedules

## 🏗️ Architecture

### Components

```
┌─────────────────────────────────────────────────────────────┐
│                        VPC                                   │
│                                                              │
│  ┌──────────────────┐  ┌──────────────────┐  ┌────────────┐│
│  │   DEV Cluster    │  │   UAT Cluster    │  │ PPE Cluster││
│  │                  │  │                  │  │            ││
│  │  ┌────────────┐  │  │  ┌────────────┐  │  │ ┌──────────┤│
│  │  │ Instance-1 │  │  │  │ Instance-1 │  │  │ │Instance-1││
│  │  │ (Writer)   │  │  │  │ (Writer)   │  │  │ │(Writer)  ││
│  │  └────────────┘  │  │  └────────────┘  │  │ └──────────┤│
│  │                  │  │  ┌────────────┐  │  │ ┌──────────┤│
│  │                  │  │  │ Instance-2 │  │  │ │Instance-2││
│  │                  │  │  │ (Reader)   │  │  │ │(Reader)  ││
│  │                  │  │  └────────────┘  │  │ └──────────┤│
│  └──────────────────┘  └──────────────────┘  └────────────┘│
│         │                      │                     │      │
│         │                      │                     │      │
│  ┌──────▼──────┐        ┌──────▼──────┐      ┌──────▼─────┐│
│  │Security Grp │        │Security Grp │      │Security Grp││
│  └─────────────┘        └─────────────┘      └────────────┘│
│                                                              │
└─────────────────────────────────────────────────────────────┘
```

### Infrastructure Components

Each cluster includes:
- **Aurora Cluster**: Multi-AZ deployment
- **DB Instances**: Writer and reader instances
- **Security Groups**: Network access control
- **Subnet Group**: Multi-AZ subnet configuration
- **Parameter Groups**: Cluster and instance level
- **CloudWatch Alarms**: CPU, connections, storage monitoring
- **Enhanced Monitoring**: Performance Insights enabled
- **Automated Backups**: Daily snapshots with configurable retention

## 📦 Prerequisites

### Required Tools

```bash
# Terraform
terraform --version  # >= 1.0.0

# AWS CLI
aws --version  # >= 2.0

# MySQL Client (for MySQL/Aurora MySQL)
mysql --version

# PostgreSQL Client (for Aurora PostgreSQL)
psql --version
```

### AWS Permissions

Your IAM user/role needs:
- `rds:*` (RDS full access)
- `ec2:Describe*`, `ec2:AuthorizeSecurityGroup*`, `ec2:RevokeSecurityGroup*`
- `cloudwatch:PutMetricAlarm`, `cloudwatch:DeleteAlarms`
- `iam:CreateServiceLinkedRole`

### AWS Resources

You'll need:
- VPC ID
- At least 3 subnet IDs (in different AZs)
- Security groups for application access (optional)
- KMS key for encryption (optional, uses default if not specified)

## 🚀 Quick Start

### 1. Clone and Setup

```bash
# Navigate to terraform directory
cd terraform

# Initialize Terraform
terraform init
```

### 2. Configure Environment Variables

```bash
# Set AWS credentials (if not using instance profile)
export AWS_ACCESS_KEY_ID="your-access-key"
export AWS_SECRET_ACCESS_KEY="your-secret-key"
export AWS_REGION="us-east-1"

# Set database password
export TF_VAR_master_password="YourSecurePassword123!"
```

### 3. Update Configuration Files

Edit the environment-specific tfvars files:

```bash
# Update with your actual VPC and subnet IDs
vi terraform/environments/dev.tfvars
vi terraform/environments/uat.tfvars
vi terraform/environments/ppe.tfvars
```

Required changes:
- `vpc_id`: Your VPC ID
- `subnet_ids`: List of subnet IDs (minimum 3, different AZs)
- `allowed_security_group_ids` or `allowed_cidr_blocks`: Access control
- `engine_version`: Match your current RDS version

### 4. Deploy (Using Helper Script)

```bash
# Deploy DEV environment
./scripts/deploy_environment.sh -e dev

# Or manually with Terraform
cd terraform
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan
```

### 5. Backup and Import Data

```bash
# Backup existing database
./scripts/backup_database.sh \
  -h old-instance.rds.amazonaws.com \
  -d dev_db \
  -o ./backups

# Import to new cluster
mysql -h $(terraform output -raw cluster_endpoint) \
  -u admin -p devdb < backups/dev_db-backup-*.sql
```

### 6. Verify

```bash
# Compare databases
./scripts/compare_databases.sh \
  --source-host old-instance.rds.amazonaws.com \
  --source-db dev_db \
  --target-host $(terraform output -raw cluster_endpoint) \
  --target-db devdb
```

## 📁 Project Structure

```
.
├── README.md                    # This file
├── MIGRATION_GUIDE.md          # Detailed migration instructions
├── ROLLBACK.md                 # Rollback procedures
├── .gitignore                  # Git ignore rules
│
├── terraform/
│   ├── provider.tf             # Terraform and AWS provider config
│   ├── variables.tf            # Variable definitions
│   ├── main.tf                 # Main infrastructure resources
│   ├── outputs.tf              # Output definitions
│   │
│   └── environments/
│       ├── dev.tfvars          # DEV environment configuration
│       ├── uat.tfvars          # UAT environment configuration
│       └── ppe.tfvars          # PPE environment configuration
│
└── scripts/
    ├── deploy_environment.sh   # Automated deployment script
    ├── backup_database.sh      # Database backup script
    └── compare_databases.sh    # Database comparison script
```

## ⚙️ Configuration

### Environment-Specific Settings

Each environment has its own `.tfvars` file with appropriate settings:

#### DEV Environment
- **Purpose**: Development and testing
- **Instance**: db.t3.medium (single instance)
- **Backup**: 3-day retention
- **Deletion Protection**: Disabled
- **Cost**: ~$75-100/month

#### UAT Environment
- **Purpose**: User acceptance testing
- **Instances**: db.r6g.large (writer + 1 reader)
- **Backup**: 7-day retention
- **Auto-scaling**: Enabled (1-3 replicas)
- **Deletion Protection**: Enabled
- **Cost**: ~$350-500/month

#### PPE Environment
- **Purpose**: Pre-production validation
- **Instances**: db.r6g.xlarge (writer + 1 reader)
- **Backup**: 14-day retention
- **Auto-scaling**: Enabled (1-4 replicas)
- **Deletion Protection**: Enabled
- **Performance Insights**: 31-day retention
- **Cost**: ~$700-900/month

### Customizing Configuration

Key variables you may want to adjust:

```hcl
# Instance sizing
instance_class = "db.r6g.large"
instance_count = 2

# Backup and retention
backup_retention_period = 7
skip_final_snapshot     = false
deletion_protection     = true

# Performance and monitoring
performance_insights_enabled          = true
performance_insights_retention_period = 7

# Auto-scaling (for read replicas)
autoscaling_enabled     = true
autoscaling_min_capacity = 1
autoscaling_max_capacity = 3
autoscaling_target_cpu   = 70
```

## 🚀 Deployment

### Option 1: Using Helper Script

```bash
# Plan only (review changes)
./scripts/deploy_environment.sh -e dev --plan-only

# Deploy with confirmation
./scripts/deploy_environment.sh -e dev

# Deploy with auto-approve
./scripts/deploy_environment.sh -e dev --auto-approve

# Deploy and import data
./scripts/deploy_environment.sh -e dev \
  --data-file=/path/to/backup.sql
```

### Option 2: Manual Terraform

```bash
cd terraform

# Initialize (first time only)
terraform init

# Plan
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan

# Review plan output carefully

# Apply
terraform apply dev.tfplan

# View outputs
terraform output

# Get specific output
terraform output -raw cluster_endpoint
```

### Using Terraform Workspaces (Recommended)

Workspaces help manage multiple environments:

```bash
# Create and select workspace
terraform workspace new dev
terraform workspace new uat
terraform workspace new ppe

# List workspaces
terraform workspace list

# Select workspace
terraform workspace select dev

# Deploy to current workspace
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan
```

## 📋 Migration Process

For detailed migration steps, see [MIGRATION_GUIDE.md](./MIGRATION_GUIDE.md)

### High-Level Process

1. **Pre-Migration** (1-2 hours)
   - Backup current database
   - Document configuration
   - Update Terraform variables
   
2. **Deploy Infrastructure** (30-45 min per environment)
   - Run Terraform
   - Wait for cluster creation
   - Verify cluster health
   
3. **Data Migration** (varies by size)
   - Export data from old instance
   - Import to new clusters
   - Verify data integrity
   
4. **Application Cutover** (30-60 min)
   - Update connection strings
   - Restart applications
   - Monitor for issues
   
5. **Post-Migration** (1-2 days)
   - Monitor performance
   - Validate functionality
   - Optimize as needed

## 🛠️ Helper Scripts

### deploy_environment.sh

Automates the deployment process:

```bash
./scripts/deploy_environment.sh -e dev [OPTIONS]

Options:
  -e, --environment    Environment (dev/uat/ppe)
  -p, --plan-only      Only show plan
  -a, --auto-approve   Skip approval prompt
  -d, --data-file      Import data after deployment
```

### backup_database.sh

Creates logical database backups:

```bash
./scripts/backup_database.sh \
  -h database.rds.amazonaws.com \
  -d mydb \
  [-u username] \
  [-o output_dir] \
  [-c]  # Compress

Output: mydb-backup-TIMESTAMP.sql[.gz]
```

### compare_databases.sh

Compares table counts between databases:

```bash
./scripts/compare_databases.sh \
  --source-host old-db.rds.amazonaws.com \
  --source-db dev_db \
  --target-host new-db.rds.amazonaws.com \
  --target-db devdb \
  [--output comparison.txt]
```

## 📊 Monitoring and Maintenance

### CloudWatch Alarms

Automatically created alarms:
- CPU Utilization > 80%
- Database Connections > 800
- (Add custom alarms as needed)

### Viewing Metrics

```bash
# Cluster status
aws rds describe-db-clusters \
  --db-cluster-identifier myapp-dev-cluster

# Instance metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name CPUUtilization \
  --dimensions Name=DBClusterIdentifier,Value=myapp-dev-cluster \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Average,Maximum

# Performance Insights
aws pi get-resource-metrics \
  --service-type RDS \
  --identifier <cluster-resource-id> \
  --metric-queries file://metrics-query.json
```

### Regular Maintenance

- **Weekly**: Review CloudWatch alarms and metrics
- **Monthly**: Review costs and optimize instance sizes
- **Quarterly**: Test restore procedures
- **Annually**: Review and update documentation

## 💰 Cost Considerations

### Estimated Monthly Costs

| Environment | Instance Type | Config | Estimated Cost |
|-------------|---------------|--------|----------------|
| DEV | db.t3.medium | 1 instance | $75-100 |
| UAT | db.r6g.large | 2 instances | $350-500 |
| PPE | db.r6g.xlarge | 2 instances | $700-900 |
| **Total** | | | **$1,125-1,500** |

*Costs vary by region, actual usage, storage, and data transfer*

### Cost Optimization Tips

1. **Right-size instances**: Start smaller, scale up if needed
2. **Use Reserved Instances**: 30-60% savings for 1-year commitment
3. **Enable auto-scaling**: Pay only for what you use
4. **Optimize backups**: Balance retention with cost
5. **Use Aurora Serverless**: For DEV if traffic is intermittent
6. **Delete old snapshots**: Set up lifecycle policies
7. **Monitor idle resources**: Use CloudWatch to find underutilized resources

### Cost Monitoring

```bash
# Enable cost allocation tags
aws rds add-tags-to-resource \
  --resource-name arn:aws:rds:region:account:cluster:myapp-dev-cluster \
  --tags Key=CostCenter,Value=Development

# View costs in AWS Cost Explorer or:
aws ce get-cost-and-usage \
  --time-period Start=2024-01-01,End=2024-01-31 \
  --granularity MONTHLY \
  --metrics BlendedCost \
  --group-by Type=TAG,Key=Environment
```

## 🔧 Troubleshooting

### Common Issues

#### Terraform Apply Fails

**Error**: "InvalidParameterValue: Subnets must be in different availability zones"

**Solution**: Ensure subnet IDs span at least 2 AZs:
```bash
aws ec2 describe-subnets --subnet-ids subnet-xxx subnet-yyy --query 'Subnets[*].[SubnetId,AvailabilityZone]'
```

#### Cannot Connect to Cluster

**Checks**:
1. Security group allows access: `aws ec2 describe-security-groups --group-ids sg-xxx`
2. Cluster is available: `aws rds describe-db-clusters --db-cluster-identifier myapp-dev-cluster`
3. DNS resolves: `nslookup cluster-endpoint`
4. Port is open: `telnet cluster-endpoint 3306`

#### Data Import Fails

**Solutions**:
- Check network connectivity
- Verify credentials
- Ensure sufficient disk space
- Try importing in smaller chunks
- Check character encoding matches

#### Performance Issues

**Investigation**:
```bash
# Check Performance Insights
aws pi get-resource-metrics --service-type RDS ...

# Review slow query log
# Enable in parameter group: slow_query_log = 1

# Check for missing indexes
SHOW PROCESSLIST;
EXPLAIN SELECT ...;
```

### Getting Help

1. Check [MIGRATION_GUIDE.md](./MIGRATION_GUIDE.md) for detailed procedures
2. Review [ROLLBACK.md](./ROLLBACK.md) if issues occur
3. Check Terraform error messages
4. Review AWS RDS documentation
5. Check CloudWatch logs

## 🔄 Rollback

If issues occur, see [ROLLBACK.md](./ROLLBACK.md) for detailed rollback procedures.

Quick rollback (before application cutover):
```bash
terraform destroy -var-file=environments/dev.tfvars
```

## 📚 Additional Resources

- [AWS RDS Documentation](https://docs.aws.amazon.com/rds/)
- [Aurora Best Practices](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/Aurora.BestPractices.html)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [AWS Database Migration Service](https://aws.amazon.com/dms/)

## 🤝 Contributing

To contribute improvements:

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## 📝 License

This project is provided as-is for use in separating RDS instances.

## ⚠️ Important Notes

1. **Always backup** before making changes
2. **Test in DEV first** before UAT/PPE
3. **Plan maintenance windows** for production-like environments
4. **Monitor closely** after deployment
5. **Document all changes** and issues encountered
6. **Keep Terraform state secure** - use remote backend with encryption
7. **Rotate passwords** after migration
8. **Review costs regularly** to avoid surprises

## 📞 Support

For issues or questions:
- Review documentation in this repository
- Check AWS Support (if you have a support plan)
- Consult with your DevOps/Database team

---

**Remember**: Measure twice, cut once. Always have a rollback plan!
