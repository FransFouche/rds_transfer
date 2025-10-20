# Quick Reference Guide

## Essential Commands

### Initial Setup

```bash
# 1. Configure AWS credentials
export AWS_PROFILE=your-profile
# OR
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."

# 2. Set database password
export TF_VAR_master_password="YourSecurePassword!"

# 3. Navigate to terraform directory
cd terraform

# 4. Initialize Terraform
terraform init
```

### Deployment Commands

```bash
# Plan (review changes)
terraform plan -var-file=environments/dev.tfvars

# Apply with plan file
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan

# Quick apply (skip plan file)
terraform apply -var-file=environments/dev.tfvars

# Destroy
terraform destroy -var-file=environments/dev.tfvars
```

### Using Helper Scripts

```bash
# Deploy environment
./scripts/deploy_environment.sh -e dev

# Backup database
./scripts/backup_database.sh -h endpoint -d dbname

# Compare databases
./scripts/compare_databases.sh \
  --source-host old.rds.amazonaws.com --source-db olddb \
  --target-host new.rds.amazonaws.com --target-db newdb
```

### Get Outputs

```bash
# All outputs
terraform output

# Specific output
terraform output cluster_endpoint
terraform output -raw cluster_endpoint  # Without quotes
terraform output -json  # JSON format
```

### Common Outputs

```bash
# Connection endpoint
ENDPOINT=$(terraform output -raw cluster_endpoint)

# Connect to database
mysql -h $ENDPOINT -u admin -p dbname

# All instance endpoints
terraform output instance_endpoints
```

## Database Operations

### Backup

```bash
# Snapshot via AWS CLI
aws rds create-db-cluster-snapshot \
  --db-cluster-identifier myapp-dev-cluster \
  --db-cluster-snapshot-identifier manual-backup-$(date +%Y%m%d)

# Logical backup
mysqldump -h $ENDPOINT -u admin -p \
  --single-transaction \
  --routines --triggers --events \
  dbname > backup.sql
```

### Restore

```bash
# From logical backup
mysql -h $ENDPOINT -u admin -p dbname < backup.sql

# From snapshot (via AWS Console or CLI)
aws rds restore-db-cluster-from-snapshot \
  --db-cluster-identifier new-cluster \
  --snapshot-identifier snapshot-name
```

### Data Verification

```bash
# Row counts
mysql -h $ENDPOINT -u admin -p -e "
  SELECT TABLE_NAME, TABLE_ROWS 
  FROM information_schema.TABLES 
  WHERE TABLE_SCHEMA = 'dbname';
"

# Test connectivity
mysql -h $ENDPOINT -u admin -p -e "SELECT 1;"

# Check specific table
mysql -h $ENDPOINT -u admin -p dbname -e "SELECT COUNT(*) FROM users;"
```

## AWS CLI Commands

### Cluster Information

```bash
# Cluster status
aws rds describe-db-clusters \
  --db-cluster-identifier myapp-dev-cluster

# Instance status
aws rds describe-db-cluster-instances \
  --cluster-identifier myapp-dev-cluster

# Connection endpoint
aws rds describe-db-clusters \
  --db-cluster-identifier myapp-dev-cluster \
  --query 'DBClusters[0].Endpoint' \
  --output text
```

### Monitoring

```bash
# CPU metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name CPUUtilization \
  --dimensions Name=DBClusterIdentifier,Value=myapp-dev-cluster \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Average

# Database connections
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name DatabaseConnections \
  --dimensions Name=DBClusterIdentifier,Value=myapp-dev-cluster \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Average,Maximum
```

### Snapshots

```bash
# List snapshots
aws rds describe-db-cluster-snapshots \
  --db-cluster-identifier myapp-dev-cluster

# Create snapshot
aws rds create-db-cluster-snapshot \
  --db-cluster-identifier myapp-dev-cluster \
  --db-cluster-snapshot-identifier my-snapshot

# Delete snapshot
aws rds delete-db-cluster-snapshot \
  --db-cluster-snapshot-identifier my-snapshot
```

## Terraform Workspace Commands

```bash
# List workspaces
terraform workspace list

# Create new workspace
terraform workspace new dev

# Select workspace
terraform workspace select dev

# Show current workspace
terraform workspace show

# Delete workspace
terraform workspace delete dev
```

## Troubleshooting Commands

### Connection Issues

```bash
# Test DNS resolution
nslookup cluster-endpoint.rds.amazonaws.com
dig cluster-endpoint.rds.amazonaws.com

# Test port connectivity
telnet cluster-endpoint.rds.amazonaws.com 3306
nc -zv cluster-endpoint.rds.amazonaws.com 3306

# Check security group
aws ec2 describe-security-groups --group-ids sg-xxxxx

# Check cluster status
aws rds describe-db-clusters \
  --db-cluster-identifier myapp-dev-cluster \
  --query 'DBClusters[0].Status'
```

### Performance Issues

```bash
# Show running queries
mysql -h $ENDPOINT -u admin -p -e "SHOW PROCESSLIST;"

# Show slow queries (if enabled)
mysql -h $ENDPOINT -u admin -p -e "
  SELECT * FROM mysql.slow_log 
  ORDER BY start_time DESC 
  LIMIT 10;
"

# Check table statistics
mysql -h $ENDPOINT -u admin -p -e "
  SELECT TABLE_SCHEMA, TABLE_NAME, TABLE_ROWS, 
         DATA_LENGTH, INDEX_LENGTH
  FROM information_schema.TABLES
  WHERE TABLE_SCHEMA = 'dbname';
"
```

### Terraform Issues

```bash
# Refresh state
terraform refresh -var-file=environments/dev.tfvars

# Show state
terraform state list
terraform state show resource_name

# Import existing resource
terraform import aws_rds_cluster.main cluster-id

# Unlock state (if locked)
terraform force-unlock LOCK_ID

# Validate configuration
terraform validate

# Format code
terraform fmt -recursive
```

## Useful SQL Queries

### Database Information

```sql
-- Database size
SELECT 
  table_schema AS 'Database',
  ROUND(SUM(data_length + index_length) / 1024 / 1024, 2) AS 'Size (MB)'
FROM information_schema.TABLES
GROUP BY table_schema;

-- Table sizes
SELECT 
  table_name AS 'Table',
  ROUND(((data_length + index_length) / 1024 / 1024), 2) AS 'Size (MB)',
  table_rows AS 'Rows'
FROM information_schema.TABLES
WHERE table_schema = 'your_database'
ORDER BY (data_length + index_length) DESC;

-- Connection information
SHOW VARIABLES LIKE '%max_connections%';
SHOW STATUS LIKE '%Threads_connected%';
SHOW PROCESSLIST;

-- Check replication lag (Aurora)
SHOW SLAVE STATUS\G
```

### Performance Queries

```sql
-- Current locks
SHOW OPEN TABLES WHERE In_use > 0;

-- Long running queries
SELECT 
  id, user, host, db, command, time, state, info
FROM information_schema.processlist
WHERE command != 'Sleep'
  AND time > 60
ORDER BY time DESC;

-- Check indexes
SHOW INDEXES FROM table_name;

-- Explain query plan
EXPLAIN SELECT * FROM table_name WHERE condition;
```

## Environment Files Quick Reference

### File Locations

```
terraform/environments/
├── dev.tfvars  # Development
├── uat.tfvars  # UAT
└── ppe.tfvars  # Pre-production
```

### Key Variables to Update

```hcl
# Required
vpc_id     = "vpc-xxxxx"
subnet_ids = ["subnet-a", "subnet-b", "subnet-c"]

# Access control (choose one or both)
allowed_security_group_ids = ["sg-xxxxx"]
allowed_cidr_blocks       = ["10.0.0.0/16"]

# Credentials
master_password = ""  # Set via TF_VAR_master_password

# Instance sizing
instance_class = "db.r6g.large"
instance_count = 2

# Backup
backup_retention_period = 7
skip_final_snapshot    = false
deletion_protection    = true
```

## Migration Checklist

### Pre-Migration
- [ ] Backup current database
- [ ] Update terraform variables
- [ ] Test terraform plan
- [ ] Verify AWS credentials
- [ ] Notify stakeholders

### Migration
- [ ] Deploy infrastructure
- [ ] Verify cluster creation
- [ ] Import data
- [ ] Verify data integrity
- [ ] Update application config

### Post-Migration
- [ ] Test application connectivity
- [ ] Run smoke tests
- [ ] Monitor CloudWatch metrics
- [ ] Verify backups running
- [ ] Document changes

## Emergency Contacts Template

```bash
# Save this information
DevOps Lead: [Name] - [Email] - [Phone]
DBA Team:    [Email] - [Slack Channel]
AWS Support: [Account ID] - [Support Plan]
On-Call:     [Pager/Rotation Link]
```

## Useful Aliases

Add to your `~/.bashrc` or `~/.zshrc`:

```bash
# Terraform shortcuts
alias tf='terraform'
alias tfa='terraform apply'
alias tfp='terraform plan'
alias tfd='terraform destroy'
alias tfo='terraform output'
alias tfi='terraform init'

# AWS RDS shortcuts
alias rds-list='aws rds describe-db-clusters --query "DBClusters[*].[DBClusterIdentifier,Status]" --output table'
alias rds-status='aws rds describe-db-clusters --db-cluster-identifier'

# Database shortcuts
alias mysql-dev='mysql -h $(cd terraform && terraform output -raw cluster_endpoint) -u admin -p'
```

## Cost Estimation

Quick cost calculator:

```bash
# db.t3.medium (DEV)
# ~$0.082/hour × 730 hours = ~$60/month + storage

# db.r6g.large (UAT) × 2 instances
# ~$0.29/hour × 730 hours × 2 = ~$424/month + storage

# db.r6g.xlarge (PPE) × 2 instances
# ~$0.58/hour × 730 hours × 2 = ~$848/month + storage

# Storage: ~$0.10/GB-month
# Backup: ~$0.021/GB-month
# I/O: ~$0.20 per million requests
```

## Important Files

- `README.md` - Complete documentation
- `MIGRATION_GUIDE.md` - Step-by-step migration
- `ROLLBACK.md` - Rollback procedures
- `QUICK_REFERENCE.md` - This file
- `.gitignore` - Protect sensitive files

## Before You Start

1. ✅ Read README.md
2. ✅ Read MIGRATION_GUIDE.md
3. ✅ Update all .tfvars files
4. ✅ Test in DEV first
5. ✅ Have rollback plan ready

## After Deployment

1. ✅ Document new endpoints
2. ✅ Update monitoring
3. ✅ Update runbooks
4. ✅ Train team
5. ✅ Schedule follow-up review

---

**Bookmark this page for quick access during migration!**
