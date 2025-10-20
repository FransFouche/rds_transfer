# Getting Started - Step by Step

This guide will walk you through the initial setup before deploying your separated RDS instances.

## ⏱️ Time Required

- **Initial Setup**: 30-45 minutes
- **First Deployment (DEV)**: 45-60 minutes
- **Data Migration**: Varies (based on database size)
- **Testing & Validation**: 30-60 minutes

**Total for DEV environment**: ~2.5-3.5 hours

## 📋 Step-by-Step Setup

### Step 1: Verify Prerequisites (10 minutes)

#### Install Required Tools

**Terraform:**
```bash
# Check if installed
terraform --version

# If not installed, download from: https://www.terraform.io/downloads
# Or use package manager:
brew install terraform  # macOS
sudo apt-get install terraform  # Ubuntu/Debian
choco install terraform  # Windows
```

**AWS CLI:**
```bash
# Check if installed
aws --version

# If not installed: https://aws.amazon.com/cli/
pip install awscli  # Using pip
```

**MySQL Client:**
```bash
# Check if installed
mysql --version

# If not installed:
brew install mysql-client  # macOS
sudo apt-get install mysql-client  # Ubuntu/Debian
```

#### Configure AWS Credentials

```bash
# Option 1: Configure AWS CLI
aws configure
# Enter: Access Key ID, Secret Access Key, Region, Output format

# Option 2: Use environment variables
export AWS_ACCESS_KEY_ID="your-access-key"
export AWS_SECRET_ACCESS_KEY="your-secret-key"
export AWS_REGION="us-east-1"

# Option 3: Use AWS profiles
aws configure --profile myproject
export AWS_PROFILE=myproject

# Verify credentials work
aws sts get-caller-identity
```

### Step 2: Gather Information (15 minutes)

Create a worksheet with the following information:

#### Current RDS Instance Details

```bash
# Get current instance information
aws rds describe-db-instances \
  --db-instance-identifier <your-current-instance> \
  > current_instance_info.json

# Extract key information
CURRENT_ENDPOINT=$(aws rds describe-db-instances \
  --db-instance-identifier <your-current-instance> \
  --query 'DBInstances[0].Endpoint.Address' \
  --output text)

CURRENT_ENGINE=$(aws rds describe-db-instances \
  --db-instance-identifier <your-current-instance> \
  --query 'DBInstances[0].Engine' \
  --output text)

CURRENT_VERSION=$(aws rds describe-db-instances \
  --db-instance-identifier <your-current-instance> \
  --query 'DBInstances[0].EngineVersion' \
  --output text)

echo "Endpoint: $CURRENT_ENDPOINT"
echo "Engine: $CURRENT_ENGINE"
echo "Version: $CURRENT_VERSION"
```

#### Network Information

```bash
# Get VPC ID
VPC_ID=$(aws rds describe-db-instances \
  --db-instance-identifier <your-current-instance> \
  --query 'DBInstances[0].DBSubnetGroup.VpcId' \
  --output text)

echo "VPC ID: $VPC_ID"

# Get subnet IDs (need at least 3 in different AZs)
aws ec2 describe-subnets \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'Subnets[*].[SubnetId,AvailabilityZone,CidrBlock]' \
  --output table

# Choose 3 subnets in different AZs and note them down
```

#### Database Names

```bash
# Connect to current instance and list databases
mysql -h $CURRENT_ENDPOINT -u admin -p -e "SHOW DATABASES;"

# Note down:
# - DEV database name: _____________
# - UAT database name: _____________
# - PPE database name: _____________
```

#### Security and Access

```bash
# Get current security groups
aws rds describe-db-instances \
  --db-instance-identifier <your-current-instance> \
  --query 'DBInstances[0].VpcSecurityGroups[*].VpcSecurityGroupId' \
  --output table

# Review security group rules
aws ec2 describe-security-groups \
  --group-ids <security-group-id> \
  --query 'SecurityGroups[0].IpPermissions'

# Note which IPs/security groups need access
```

### Step 3: Configure Terraform Files (15 minutes)

#### Update DEV Environment

Edit `terraform/environments/dev.tfvars`:

```bash
cd terraform/environments
cp dev.tfvars dev.tfvars.backup  # Backup original
vi dev.tfvars  # Or use your preferred editor
```

**Required Changes:**
```hcl
# Update these values with information from Step 2
vpc_id = "vpc-xxxxx"  # Your VPC ID

subnet_ids = [
  "subnet-xxxxx",  # From Step 2, different AZs
  "subnet-yyyyy",
  "subnet-zzzzz"
]

# Add your security groups OR CIDR blocks
allowed_security_group_ids = ["sg-xxxxx"]  # Security groups that need access
# OR
allowed_cidr_blocks = ["10.0.0.0/16"]  # CIDR blocks that need access

# Update database details
database_name = "devdb"  # New database name (or keep current)

# Match your current engine version
engine_version = "8.0.mysql_aurora.3.04.0"  # From Step 2
```

#### Set Database Password

```bash
# Generate a strong password or use existing
# Store in environment variable (recommended)
export TF_VAR_master_password="YourSecurePassword123!"

# Or store in AWS Secrets Manager (production recommended)
aws secretsmanager create-secret \
  --name rds/dev/master-password \
  --secret-string "YourSecurePassword123!"
```

**💡 Tip**: Save password securely in a password manager!

### Step 4: Initialize Terraform (5 minutes)

```bash
cd terraform

# Initialize Terraform (downloads providers)
terraform init

# Validate configuration
terraform validate

# Expected output: "Success! The configuration is valid."
```

### Step 5: Review the Plan (10 minutes)

```bash
# Create a plan
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan

# Review carefully:
# - Number of resources to be created
# - Resource names and configurations
# - Ensure no existing resources will be destroyed
```

**What you should see:**
- Plan: X to add, 0 to change, 0 to destroy
- New resources: RDS cluster, instances, security groups, parameter groups, etc.

**Red flags:**
- Any resources marked for destruction
- Unexpected resource counts
- Wrong VPC or subnet IDs

### Step 6: Backup Current Database (CRITICAL - 10 minutes)

```bash
# Create snapshot via AWS CLI
aws rds create-db-snapshot \
  --db-instance-identifier <your-current-instance> \
  --db-snapshot-identifier pre-migration-backup-$(date +%Y%m%d-%H%M%S)

# Wait for completion (5-10 minutes depending on size)
aws rds wait db-snapshot-completed \
  --db-snapshot-identifier pre-migration-backup-<timestamp>

# Create logical backup
./scripts/backup_database.sh \
  -h $CURRENT_ENDPOINT \
  -d dev_db \
  -u admin \
  -o ./backups \
  -c  # Compress

# Verify backup was created
ls -lh backups/
```

### Step 7: Deploy DEV Environment (30 minutes)

#### Option A: Using Helper Script (Recommended for beginners)

```bash
# Review plan first
./scripts/deploy_environment.sh -e dev --plan-only

# If plan looks good, deploy
./scripts/deploy_environment.sh -e dev
```

#### Option B: Manual Terraform (More control)

```bash
cd terraform

# Apply the plan created in Step 5
terraform apply dev.tfplan

# Or create and apply in one step (you'll be prompted to confirm)
terraform apply -var-file=environments/dev.tfvars
```

**What happens during deployment:**
1. Security group created (~30 seconds)
2. Subnet group created (~30 seconds)
3. Parameter groups created (~1 minute)
4. RDS cluster created (~5 minutes)
5. RDS instance created (~10-15 minutes)
6. CloudWatch alarms created (~1 minute)

**Total: ~20-25 minutes**

Monitor progress:
```bash
# In another terminal, watch cluster creation
watch -n 30 'aws rds describe-db-clusters \
  --db-cluster-identifier myapp-dev-cluster \
  --query "DBClusters[0].Status"'
```

### Step 8: Verify Deployment (5 minutes)

```bash
# Get cluster endpoint
cd terraform
CLUSTER_ENDPOINT=$(terraform output -raw cluster_endpoint)
echo "New cluster endpoint: $CLUSTER_ENDPOINT"

# Wait for cluster to be fully available
aws rds wait db-cluster-available \
  --db-cluster-identifier myapp-dev-cluster

# Test connectivity
mysql -h $CLUSTER_ENDPOINT -u admin -p -e "SELECT 1;"

# If successful, you'll see:
# +---+
# | 1 |
# +---+
# | 1 |
# +---+
```

### Step 9: Import Data (Time varies by size)

```bash
# Get database name
DB_NAME=$(cd terraform && terraform output -raw cluster_database_name)

# Import from backup
mysql -h $CLUSTER_ENDPOINT -u admin -p $DB_NAME < backups/dev_db-backup-*.sql

# For compressed backup
gunzip -c backups/dev_db-backup-*.sql.gz | mysql -h $CLUSTER_ENDPOINT -u admin -p $DB_NAME

# Monitor import (if using LOAD DATA or large import)
# In another terminal:
mysql -h $CLUSTER_ENDPOINT -u admin -p -e "SHOW PROCESSLIST;"
```

### Step 10: Validate Data (10 minutes)

```bash
# Compare table counts
./scripts/compare_databases.sh \
  --source-host $CURRENT_ENDPOINT \
  --source-db dev_db \
  --target-host $CLUSTER_ENDPOINT \
  --target-db $DB_NAME

# Should show all tables with matching counts

# Verify specific data
mysql -h $CLUSTER_ENDPOINT -u admin -p $DB_NAME << EOF
-- Check record counts for critical tables
SELECT 'users' as table_name, COUNT(*) as count FROM users
UNION ALL
SELECT 'orders', COUNT(*) FROM orders
UNION ALL
SELECT 'products', COUNT(*) FROM products;

-- Verify latest records exist
SELECT MAX(id), MAX(created_at) FROM users;
SELECT MAX(id), MAX(order_date) FROM orders;
EOF
```

### Step 11: Update Application (DEV only - 15 minutes)

**⚠️ Only update DEV applications at this stage!**

#### Update Connection String

Find your current connection configuration:
```bash
# Common locations:
# - Environment variables
# - Config files (.env, application.properties, database.yml)
# - AWS Systems Manager Parameter Store
# - Kubernetes ConfigMaps/Secrets
# - Docker Compose files
```

**Example updates:**

**Environment Variable:**
```bash
# Old
DB_HOST=old-instance.rds.amazonaws.com
DB_NAME=dev_db

# New
DB_HOST=$CLUSTER_ENDPOINT  # e.g., myapp-dev-cluster.cluster-xxxxx.us-east-1.rds.amazonaws.com
DB_NAME=devdb
```

**AWS Parameter Store:**
```bash
# Update parameter
aws ssm put-parameter \
  --name /myapp/dev/db-host \
  --value "$CLUSTER_ENDPOINT" \
  --overwrite
```

**Kubernetes Secret:**
```bash
kubectl create secret generic db-credentials \
  --from-literal=host=$CLUSTER_ENDPOINT \
  --from-literal=database=$DB_NAME \
  --from-literal=username=admin \
  --from-literal=password=$TF_VAR_master_password \
  --dry-run=client -o yaml | kubectl apply -f -
```

#### Restart Application

```bash
# Depends on your deployment method:
sudo systemctl restart myapp  # Systemd
pm2 restart myapp  # Node.js with PM2
kubectl rollout restart deployment/myapp  # Kubernetes
docker-compose restart  # Docker Compose
```

### Step 12: Test Application (15 minutes)

```bash
# Check application health
curl http://localhost:8080/health

# Test database operations
# - Login
# - Create a record
# - Read records
# - Update a record
# - Delete a record

# Monitor application logs
tail -f /var/log/myapp/application.log

# Check for database errors
tail -f /var/log/myapp/application.log | grep -i "database\|mysql\|connection"
```

### Step 13: Monitor Initial Performance (30 minutes)

```bash
# Watch CloudWatch metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name CPUUtilization \
  --dimensions Name=DBClusterIdentifier,Value=myapp-dev-cluster \
  --start-time $(date -u -d '30 minutes ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Average,Maximum

# Check database connections
mysql -h $CLUSTER_ENDPOINT -u admin -p -e "SHOW PROCESSLIST;"

# Monitor slow queries (if enabled)
mysql -h $CLUSTER_ENDPOINT -u admin -p -e "
  SELECT * FROM mysql.slow_log 
  ORDER BY start_time DESC 
  LIMIT 10;
"
```

## ✅ Success Checklist

After completing all steps, verify:

- [ ] New cluster is in "available" state
- [ ] Can connect to cluster from application server
- [ ] All tables exist in new database
- [ ] Row counts match between old and new database
- [ ] Application can connect successfully
- [ ] All CRUD operations work
- [ ] No errors in application logs
- [ ] CloudWatch metrics look normal
- [ ] Automated backups are configured
- [ ] CloudWatch alarms are active

## 🎉 You're Done with DEV!

Congratulations! You've successfully:
1. ✅ Set up Terraform infrastructure
2. ✅ Deployed your first separated RDS cluster
3. ✅ Migrated data
4. ✅ Updated and tested your application

## 📅 Next Steps

### Immediate (Same Day)
- Continue monitoring DEV environment
- Document any issues encountered
- Update runbooks with new endpoints

### Next Week
- After DEV is stable for 3-7 days, proceed with UAT
- Repeat process using `environments/uat.tfvars`
- More rigorous testing in UAT

### Following Week
- Deploy PPE environment
- Production-like testing
- Performance validation

### Future
- Consider decommissioning old instance (after 30 days)
- Set up enhanced monitoring
- Implement automated failover testing
- Review and optimize costs

## 🆘 Need Help?

- **Stuck on a step?** See [TROUBLESHOOTING](README.md#troubleshooting) section
- **Deployment failed?** Check [MIGRATION_GUIDE.md](MIGRATION_GUIDE.md)
- **Need to rollback?** See [ROLLBACK.md](ROLLBACK.md)
- **Quick commands?** Check [QUICK_REFERENCE.md](QUICK_REFERENCE.md)

## 📞 Support

Before reaching out for help:
1. Check error messages in AWS Console
2. Review Terraform output
3. Check CloudWatch logs
4. Review this documentation

Then contact:
- DevOps Team: [your-contact]
- Database Team: [your-contact]
- AWS Support: [if applicable]

---

**Good luck with your migration! You've got this! 🚀**
