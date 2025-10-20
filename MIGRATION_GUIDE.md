# RDS Instance Separation Migration Guide

This guide walks you through the process of separating your shared RDS instance into three separate Aurora clusters for DEV, UAT, and PPE environments using Terraform.

## Table of Contents
1. [Prerequisites](#prerequisites)
2. [Architecture Overview](#architecture-overview)
3. [Pre-Migration Steps](#pre-migration-steps)
4. [Migration Process](#migration-process)
5. [Post-Migration Validation](#post-migration-validation)
6. [Rollback Procedure](#rollback-procedure)
7. [Troubleshooting](#troubleshooting)

## Prerequisites

### Required Tools
- AWS CLI configured with appropriate credentials
- Terraform >= 1.0
- MySQL/PostgreSQL client (depending on your engine)
- Access to AWS Console
- SSH access to application servers

### Required Information
Gather the following information from your current RDS instance:
- [ ] Current RDS instance identifier
- [ ] Engine type and version (MySQL/PostgreSQL)
- [ ] VPC ID and subnet IDs
- [ ] Security group IDs
- [ ] Current database names for each environment
- [ ] Application connection strings
- [ ] Master credentials
- [ ] Parameter group settings
- [ ] Backup schedule and retention

### AWS Permissions Required
Ensure your IAM user/role has permissions for:
- RDS (create, modify, delete clusters and instances)
- EC2 (security groups, VPC)
- CloudWatch (alarms and logs)
- KMS (if using custom encryption keys)
- IAM (if creating service-linked roles)

## Architecture Overview

### Current State
```
Single RDS Instance
├── Database: dev_db
├── Database: uat_db
└── Database: ppe_db
```

### Target State
```
DEV Aurora Cluster
├── Instance 1 (Writer)
└── Database: devdb

UAT Aurora Cluster
├── Instance 1 (Writer)
├── Instance 2 (Reader)
└── Database: uatdb

PPE Aurora Cluster
├── Instance 1 (Writer)
├── Instance 2 (Reader)
└── Database: ppedb
```

## Pre-Migration Steps

### 1. Backup Current Database

**CRITICAL: Create a manual snapshot of your current RDS instance before proceeding!**

```bash
# Get current instance details
aws rds describe-db-instances --db-instance-identifier <your-current-instance>

# Create manual snapshot
aws rds create-db-snapshot \
  --db-instance-identifier <your-current-instance> \
  --db-snapshot-identifier pre-migration-backup-$(date +%Y%m%d-%H%M%S)

# Wait for snapshot completion
aws rds wait db-snapshot-completed \
  --db-snapshot-identifier pre-migration-backup-<timestamp>
```

### 2. Export Data from Current Instance

Create logical dumps of each database:

```bash
# For MySQL/Aurora MySQL
mysqldump -h <current-endpoint> \
  -u <username> -p \
  --single-transaction \
  --routines \
  --triggers \
  --events \
  dev_db > dev_db_backup.sql

mysqldump -h <current-endpoint> \
  -u <username> -p \
  --single-transaction \
  --routines \
  --triggers \
  --events \
  uat_db > uat_db_backup.sql

mysqldump -h <current-endpoint> \
  -u <username> -p \
  --single-transaction \
  --routines \
  --triggers \
  --events \
  ppe_db > ppe_db_backup.sql

# For PostgreSQL
pg_dump -h <current-endpoint> \
  -U <username> \
  -d dev_db \
  -F c -b -v \
  -f dev_db_backup.dump
# Repeat for uat_db and ppe_db
```

### 3. Document Current Configuration

```bash
# Export current parameter groups
aws rds describe-db-parameters \
  --db-parameter-group-name <current-parameter-group> \
  > current_parameters.json

# Document current instance configuration
aws rds describe-db-instances \
  --db-instance-identifier <current-instance> \
  > current_instance_config.json
```

### 4. Prepare Terraform Configuration

```bash
cd terraform

# Update environment-specific .tfvars files with your values
vi environments/dev.tfvars
vi environments/uat.tfvars
vi environments/ppe.tfvars

# Initialize Terraform
terraform init
```

### 5. Set Master Password

```bash
# Set password via environment variable (recommended)
export TF_VAR_master_password="YourSecurePassword123!"

# Or use AWS Secrets Manager (production recommended)
aws secretsmanager create-secret \
  --name rds/dev/master-password \
  --secret-string "YourSecurePassword123!"
```

## Migration Process

### Phase 1: Create DEV Environment

**Timeline: 30-45 minutes**

1. **Plan and Review**
   ```bash
   cd terraform
   terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan
   # Review the plan carefully
   ```

2. **Apply Configuration**
   ```bash
   terraform apply dev.tfplan
   ```

3. **Wait for Cluster Creation**
   The cluster and instance creation takes approximately 15-20 minutes. Monitor progress:
   ```bash
   aws rds describe-db-clusters --db-cluster-identifier myapp-dev-cluster
   ```

4. **Import Data**
   ```bash
   # Get new endpoint
   DEV_ENDPOINT=$(terraform output -raw cluster_endpoint)
   
   # Import data
   mysql -h $DEV_ENDPOINT -u admin -p devdb < dev_db_backup.sql
   ```

5. **Verify Data**
   ```bash
   mysql -h $DEV_ENDPOINT -u admin -p devdb -e "SHOW TABLES;"
   mysql -h $DEV_ENDPOINT -u admin -p devdb -e "SELECT COUNT(*) FROM your_main_table;"
   ```

6. **Update Application Configuration**
   Update your DEV application's database connection string to point to the new endpoint.

7. **Test Application**
   - Test database connectivity
   - Run smoke tests
   - Verify all CRUD operations work
   - Check application logs for any errors

### Phase 2: Create UAT Environment

**Timeline: 30-45 minutes**

Repeat the same process for UAT:

```bash
# In a new terminal or after completing DEV
cd terraform

# If using Terraform workspaces (recommended)
terraform workspace new uat
terraform plan -var-file=environments/uat.tfvars -out=uat.tfplan
terraform apply uat.tfplan

# Import data
UAT_ENDPOINT=$(terraform output -raw cluster_endpoint)
mysql -h $UAT_ENDPOINT -u admin -p uatdb < uat_db_backup.sql

# Verify and update application
```

### Phase 3: Create PPE Environment

**Timeline: 30-45 minutes**

Repeat the same process for PPE:

```bash
cd terraform

# If using Terraform workspaces
terraform workspace new ppe
terraform plan -var-file=environments/ppe.tfvars -out=ppe.tfplan
terraform apply ppe.tfplan

# Import data
PPE_ENDPOINT=$(terraform output -raw cluster_endpoint)
mysql -h $PPE_ENDPOINT -u admin -p ppedb < ppe_db_backup.sql

# Verify and update application
```

### Phase 4: Cutover

**Recommendation: Perform during maintenance window**

1. **Enable Maintenance Mode**
   - Put applications in maintenance mode
   - Notify users

2. **Final Data Sync**
   - Take final snapshots of current instance
   - Export any data changed since initial export
   - Import incremental changes to new clusters

3. **Update All Applications**
   - Update connection strings in all application servers
   - Update environment variables
   - Update configuration management (Ansible, Chef, Puppet, etc.)

4. **Restart Applications**
   - Restart application services
   - Verify database connections

5. **Monitor**
   - Check CloudWatch metrics
   - Monitor application logs
   - Watch for connection errors

## Post-Migration Validation

### Validation Checklist

- [ ] All three clusters are running and healthy
- [ ] All applications can connect to their respective databases
- [ ] Data integrity verified (row counts match)
- [ ] Application functionality tests pass
- [ ] CloudWatch alarms are configured and working
- [ ] Backup jobs are running successfully
- [ ] Performance metrics are acceptable
- [ ] Security groups are properly configured
- [ ] Connection pooling is working correctly

### Monitoring Commands

```bash
# Check cluster status
aws rds describe-db-clusters \
  --db-cluster-identifier myapp-dev-cluster \
  --query 'DBClusters[0].Status'

# Check instance status
aws rds describe-db-cluster-instances \
  --db-cluster-identifier myapp-dev-cluster

# View recent CloudWatch metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name CPUUtilization \
  --dimensions Name=DBClusterIdentifier,Value=myapp-dev-cluster \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Average
```

## Rollback Procedure

### If Issues Occur During Migration

**Before Cutover:**
1. Delete the new cluster that has issues
   ```bash
   terraform destroy -var-file=environments/<env>.tfvars
   ```
2. Applications are still using the original instance
3. No data loss risk

**After Cutover:**
See [ROLLBACK.md](./ROLLBACK.md) for detailed rollback procedures.

### Emergency Rollback Steps

1. **Revert Application Configuration**
   ```bash
   # Update connection strings back to original instance
   # Restart application services
   ```

2. **Verify Original Instance**
   ```bash
   aws rds describe-db-instances --db-instance-identifier <original-instance>
   ```

3. **Test Connectivity**
   ```bash
   mysql -h <original-endpoint> -u admin -p -e "SELECT 1;"
   ```

## Troubleshooting

### Common Issues

#### Issue: Terraform Apply Fails - Subnet Group Error
**Solution:** Ensure all subnet IDs exist and are in different availability zones
```bash
aws ec2 describe-subnets --subnet-ids subnet-xxx subnet-yyy subnet-zzz
```

#### Issue: Can't Connect to New Cluster
**Solutions:**
1. Check security group rules
2. Verify VPC/subnet routing
3. Check if publicly_accessible setting matches your requirements
4. Verify DNS resolution of endpoint

```bash
# Test security group
aws ec2 describe-security-groups --group-ids sg-xxxxx

# Test endpoint resolution
nslookup <cluster-endpoint>

# Test connectivity
telnet <cluster-endpoint> 3306
```

#### Issue: Data Import Fails
**Solutions:**
1. Check disk space on source machine
2. Verify network connectivity
3. Check for character encoding issues
4. Try importing in smaller chunks

```bash
# Import with verbose output
mysql -h $ENDPOINT -u admin -p devdb < backup.sql -v

# Check error log
tail -f /var/log/mysql/error.log
```

#### Issue: Performance Degradation
**Solutions:**
1. Check instance class is appropriate
2. Verify parameter group settings
3. Review CloudWatch metrics
4. Check for missing indexes

```bash
# Get current performance insights
aws pi get-resource-metrics \
  --service-type RDS \
  --identifier <cluster-resource-id> \
  --metric-queries file://metrics.json
```

#### Issue: Applications Can't Connect - "Too Many Connections"
**Solution:** Adjust max_connections parameter
```bash
# Update parameter group
aws rds modify-db-cluster-parameter-group \
  --db-cluster-parameter-group-name myapp-dev-cluster-params \
  --parameters "ParameterName=max_connections,ParameterValue=2000,ApplyMethod=immediate"
```

## Best Practices

1. **Always test in DEV first** - Never start with production-like environments
2. **Use Terraform workspaces** - Keep state files separate per environment
3. **Enable deletion protection** - Especially for UAT and PPE
4. **Use AWS Secrets Manager** - Store passwords securely
5. **Monitor costs** - Track spending for each new cluster
6. **Set up alerts** - Configure CloudWatch alarms for all critical metrics
7. **Document everything** - Keep records of endpoints, credentials, configurations
8. **Regular backups** - Verify automated backups are working
9. **Test restores** - Periodically test restore procedures
10. **Plan maintenance windows** - Schedule upgrades during low-traffic periods

## Cost Optimization Tips

1. **Right-size instances** - Start smaller and scale up if needed
2. **Use Reserved Instances** - For long-term, stable workloads
3. **Enable auto-scaling** - For read replicas in UAT/PPE
4. **Optimize backup retention** - Balance compliance needs with costs
5. **Use Aurora Serverless** - Consider for DEV environment if traffic is sporadic
6. **Delete old snapshots** - Set up lifecycle policies

## Next Steps

After successful migration:

1. **Decommission Old Instance**
   - Wait 30 days before deletion
   - Take final snapshot
   - Document the process

2. **Optimize Configuration**
   - Fine-tune parameter groups
   - Adjust instance sizes based on actual usage
   - Configure auto-scaling policies

3. **Implement Monitoring**
   - Set up detailed CloudWatch dashboards
   - Configure SNS notifications
   - Integrate with monitoring tools (Datadog, New Relic, etc.)

4. **Update Documentation**
   - Update runbooks
   - Update disaster recovery plans
   - Train team members on new architecture

## Support and Resources

- [AWS RDS Documentation](https://docs.aws.amazon.com/rds/)
- [Terraform AWS Provider Documentation](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [AWS Database Migration Service](https://aws.amazon.com/dms/) - For zero-downtime migrations

## Contact

For questions or issues during migration, contact:
- DevOps Team: devops@example.com
- Database Team: dba@example.com
- Emergency: On-call rotation

---

**Remember:** Always have a rollback plan and perform migrations during maintenance windows when possible!
