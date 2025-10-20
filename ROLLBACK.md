# Rollback Procedures

This document provides detailed procedures for rolling back the RDS instance separation in case of issues.

## Table of Contents
1. [Rollback Scenarios](#rollback-scenarios)
2. [Pre-Rollback Checklist](#pre-rollback-checklist)
3. [Rollback Procedures](#rollback-procedures)
4. [Post-Rollback Validation](#post-rollback-validation)

## Rollback Scenarios

### Scenario 1: Issues Discovered Before Application Cutover
**Risk Level: LOW** ✅

The safest scenario - applications are still using the original RDS instance.

### Scenario 2: Issues Discovered Immediately After Cutover (< 1 hour)
**Risk Level: MEDIUM** ⚠️

Applications have been switched to new clusters, but minimal new data created.

### Scenario 3: Issues Discovered After Extended Use (> 1 hour)
**Risk Level: HIGH** 🚨

Significant new data may exist in new clusters that needs to be preserved.

## Pre-Rollback Checklist

Before initiating rollback:

- [ ] Identify and document the specific issues
- [ ] Assess data loss risk
- [ ] Notify all stakeholders
- [ ] Check if original instance is still available
- [ ] Verify backup status of both old and new databases
- [ ] Estimate downtime required
- [ ] Get approval from technical lead/manager

## Rollback Procedures

### Scenario 1: Rollback Before Cutover

**Estimated Time: 5-10 minutes per environment**

This is the simplest rollback - applications never switched to new clusters.

```bash
# 1. Destroy the Terraform-managed resources
cd terraform

# For specific environment
terraform destroy -var-file=environments/dev.tfvars

# Confirm destruction when prompted
# Type 'yes'

# 2. Verify cluster deletion
aws rds describe-db-clusters --db-cluster-identifier myapp-dev-cluster
# Should return error: DBClusterNotFoundFault

# 3. No application changes needed (still using original instance)

# 4. Clean up Terraform state (optional)
rm -f terraform.tfstate*
rm -f *.tfplan
```

### Scenario 2: Rollback Immediately After Cutover

**Estimated Time: 15-30 minutes per environment**

**Step 1: Enable Maintenance Mode**
```bash
# Put applications in maintenance mode
# This prevents new writes to the database
```

**Step 2: Assess Data Delta**
```bash
# Check if any new data was created in new clusters
mysql -h <new-cluster-endpoint> -u admin -p -e "
  SELECT TABLE_NAME, TABLE_ROWS 
  FROM information_schema.TABLES 
  WHERE TABLE_SCHEMA = 'devdb';
"

# Compare with pre-migration counts
# If minimal changes, proceed with rollback
```

**Step 3: Export Recent Changes (if any)**
```bash
# Export any data created since cutover
mysqldump -h <new-cluster-endpoint> \
  -u admin -p \
  --single-transaction \
  --where="created_at > 'YYYY-MM-DD HH:MM:SS'" \
  devdb > recent_changes.sql
```

**Step 4: Revert Application Configuration**
```bash
# Update connection strings back to original instance
# Method depends on your deployment:

# Example: Environment variables
export DB_HOST=<original-instance-endpoint>
export DB_NAME=dev_db  # Original database name

# Example: Configuration file
vi /etc/myapp/database.conf
# Change host back to original endpoint

# Example: AWS Systems Manager Parameter Store
aws ssm put-parameter \
  --name /myapp/dev/db-host \
  --value <original-instance-endpoint> \
  --overwrite
```

**Step 5: Restart Applications**
```bash
# Restart application services
sudo systemctl restart myapp

# Or use your deployment tool
kubectl rollout restart deployment/myapp
```

**Step 6: Import Recent Changes to Original Instance (if any)**
```bash
mysql -h <original-instance-endpoint> \
  -u admin -p \
  dev_db < recent_changes.sql
```

**Step 7: Validate**
```bash
# Test application connectivity
curl -f http://localhost:8080/health

# Verify database queries work
mysql -h <original-instance-endpoint> -u admin -p dev_db -e "SELECT 1;"
```

**Step 8: Disable Maintenance Mode**
```bash
# Remove maintenance mode
# Monitor application logs
```

**Step 9: Clean Up New Clusters (after confirmation)**
```bash
# Wait 24-48 hours before deleting to ensure stability
# Then destroy Terraform resources
terraform destroy -var-file=environments/dev.tfvars
```

### Scenario 3: Rollback After Extended Use

**Estimated Time: 1-3 hours per environment**

⚠️ **WARNING:** This is the most complex rollback scenario with highest risk of data loss.

**Step 1: Emergency Assessment**
```bash
# Determine severity of issues
# Assess business impact
# Check if issue can be fixed without rollback

# If rollback is necessary, proceed with urgency
```

**Step 2: Create Emergency Snapshots**
```bash
# Snapshot NEW clusters before rollback
aws rds create-db-cluster-snapshot \
  --db-cluster-identifier myapp-dev-cluster \
  --db-cluster-snapshot-identifier emergency-rollback-$(date +%Y%m%d-%H%M%S)

# Wait for snapshot completion
aws rds wait db-cluster-snapshot-available \
  --db-cluster-snapshot-identifier emergency-rollback-<timestamp>

# Also snapshot ORIGINAL instance
aws rds create-db-snapshot \
  --db-instance-identifier <original-instance> \
  --db-snapshot-identifier original-pre-rollback-$(date +%Y%m%d-%H%M%S)
```

**Step 3: Export All Data from New Clusters**
```bash
# Full export of current state
mysqldump -h <new-cluster-endpoint> \
  -u admin -p \
  --single-transaction \
  --routines \
  --triggers \
  --events \
  devdb > new_cluster_full_export_$(date +%Y%m%d-%H%M%S).sql
```

**Step 4: Analyze Data Differences**
```bash
# Use database comparison tools
# Option 1: Schema comparison
mysqldump -h <new-cluster-endpoint> -u admin -p --no-data devdb > new_schema.sql
mysqldump -h <original-endpoint> -u admin -p --no-data dev_db > old_schema.sql
diff new_schema.sql old_schema.sql

# Option 2: Row count comparison
# Create comparison script
cat > compare_data.sh << 'EOF'
#!/bin/bash
TABLES=$(mysql -h <original-endpoint> -u admin -p<password> dev_db -e "SHOW TABLES" -s)
for table in $TABLES; do
  OLD_COUNT=$(mysql -h <original-endpoint> -u admin -p<password> dev_db -e "SELECT COUNT(*) FROM $table" -s)
  NEW_COUNT=$(mysql -h <new-endpoint> -u admin -p<password> devdb -e "SELECT COUNT(*) FROM $table" -s)
  echo "$table: OLD=$OLD_COUNT NEW=$NEW_COUNT DIFF=$((NEW_COUNT - OLD_COUNT))"
done
EOF
chmod +x compare_data.sh
./compare_data.sh > data_comparison.txt
```

**Step 5: Develop Data Sync Strategy**

Choose appropriate strategy:

**Option A: Export/Import Delta Data**
```bash
# Export only changed/new records
mysqldump -h <new-cluster-endpoint> -u admin -p \
  --single-transaction \
  --where="updated_at > 'CUTOVER_TIMESTAMP'" \
  devdb table1 table2 table3 > delta_changes.sql

# Import to original instance
mysql -h <original-endpoint> -u admin -p dev_db < delta_changes.sql
```

**Option B: Use AWS Database Migration Service (DMS)**
```bash
# For large datasets, use DMS for continuous replication
# This requires AWS Console configuration:
# 1. Create DMS replication instance
# 2. Create source endpoint (new cluster)
# 3. Create target endpoint (original instance)
# 4. Create replication task
# 5. Start replication
# 6. Monitor until caught up
```

**Option C: Application-Level Sync**
```bash
# Export data in application-friendly format
# Use application logic to merge changes
# This is safest for complex business logic
```

**Step 6: Enable Maintenance Mode**
```bash
# Put all affected applications in maintenance mode
# This stops new writes to prevent further divergence
```

**Step 7: Final Data Sync**
```bash
# Perform final sync of any remaining changes
# Use chosen strategy from Step 5
```

**Step 8: Revert Application Configuration**
```bash
# Update all application connection strings
# Update environment variables
# Update configuration management systems
# Update load balancer configurations if applicable
```

**Step 9: Restart Applications**
```bash
# Restart in stages
# Start with one instance
# Verify functionality
# Then restart remaining instances

# Example for rolling restart
for host in app1 app2 app3; do
  ssh $host "sudo systemctl restart myapp"
  sleep 30
  curl -f http://$host:8080/health || exit 1
done
```

**Step 10: Validate Data Integrity**
```bash
# Run comprehensive validation queries
mysql -h <original-endpoint> -u admin -p dev_db << EOF
-- Check critical tables have expected data
SELECT COUNT(*) FROM users WHERE created_at > 'CUTOVER_TIMESTAMP';
SELECT COUNT(*) FROM orders WHERE order_date > 'CUTOVER_TIMESTAMP';
SELECT MAX(id) FROM transactions;
-- Add your critical validation queries
EOF

# Run application smoke tests
./run_smoke_tests.sh

# Check application logs for errors
tail -f /var/log/myapp/application.log | grep -i error
```

**Step 11: Monitor Closely**
```bash
# Monitor for 1-2 hours minimum
# Watch for:
# - Connection errors
# - Data inconsistencies
# - Performance issues
# - User-reported problems

# CloudWatch metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name DatabaseConnections \
  --dimensions Name=DBInstanceIdentifier,Value=<original-instance> \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Average,Maximum
```

**Step 12: Disable Maintenance Mode**
```bash
# After validation passes, remove maintenance mode
# Continue monitoring
```

**Step 13: Document Everything**
```bash
# Create incident report documenting:
# - Timeline of events
# - Issues encountered
# - Data that was synced
# - Any data loss or inconsistencies
# - Lessons learned
```

**Step 14: Delayed Cleanup**
```bash
# DO NOT immediately delete new clusters
# Keep them for at least 7-14 days
# Allows for recovery if issues are discovered later

# After waiting period, delete clusters
terraform destroy -var-file=environments/dev.tfvars

# Archive snapshots for compliance
aws rds copy-db-cluster-snapshot \
  --source-db-cluster-snapshot-identifier emergency-rollback-<timestamp> \
  --target-db-cluster-snapshot-identifier archived-rollback-<timestamp>
```

## Post-Rollback Validation

### Immediate Validation (First Hour)

```bash
# 1. Application Health Checks
curl http://app-server/health
curl http://app-server/database-check

# 2. Database Connectivity
for i in {1..10}; do
  mysql -h <original-endpoint> -u admin -p -e "SELECT 1;" && echo "Success" || echo "Failed"
  sleep 5
done

# 3. Check Database Connections
mysql -h <original-endpoint> -u admin -p -e "SHOW PROCESSLIST;"

# 4. Verify Application Logs
tail -n 1000 /var/log/myapp/application.log | grep -i "database\|connection\|error"

# 5. Test Critical User Flows
# Login
# Create record
# Update record
# Delete record
# Search/query
```

### Extended Validation (First 24 Hours)

```bash
# 1. Data Integrity Checks
mysql -h <original-endpoint> -u admin -p dev_db << EOF
-- Run your critical data integrity queries
SELECT COUNT(*) as user_count FROM users;
SELECT COUNT(*) as order_count FROM orders WHERE created_at > DATE_SUB(NOW(), INTERVAL 24 HOUR);
-- Check for orphaned records
-- Check foreign key relationships
-- Verify critical business data
EOF

# 2. Performance Monitoring
# Monitor query performance
# Check for slow queries
# Review CloudWatch metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name CPUUtilization \
  --dimensions Name=DBInstanceIdentifier,Value=<original-instance> \
  --start-time $(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 3600 \
  --statistics Average,Maximum

# 3. Business Metrics
# Verify transaction volumes
# Check error rates
# Monitor user activity
# Review business KPIs

# 4. Backup Verification
aws rds describe-db-snapshots \
  --db-instance-identifier <original-instance> \
  --query 'DBSnapshots[0].[DBSnapshotIdentifier,Status,SnapshotCreateTime]'
```

### Final Validation (First Week)

- [ ] No user-reported data issues
- [ ] Application metrics back to normal
- [ ] No unusual error patterns
- [ ] Database performance acceptable
- [ ] Backups running successfully
- [ ] All critical business processes working
- [ ] Stakeholder sign-off obtained

## Data Loss Assessment

If data loss occurred during rollback:

### 1. Quantify the Loss
```bash
# Compare snapshot before cutover with current state
# Identify missing or inconsistent records

# Generate report
cat > data_loss_report.sh << 'EOF'
#!/bin/bash
# Add your specific queries to identify lost data
# Example:
mysql -h <original-endpoint> -u admin -p dev_db -e "
  SELECT 'Missing Orders' as Issue, COUNT(*) as Count
  FROM orders o
  WHERE NOT EXISTS (
    SELECT 1 FROM order_items oi WHERE oi.order_id = o.id
  );
"
EOF
```

### 2. Attempt Recovery
```bash
# Try to recover from snapshots of new clusters
aws rds restore-db-cluster-from-snapshot \
  --db-cluster-identifier recovery-cluster \
  --snapshot-identifier emergency-rollback-<timestamp>

# Extract lost data
mysqldump -h recovery-cluster-endpoint \
  -u admin -p \
  --tables orders order_items \
  --where="id > LAST_SYNCED_ID" \
  devdb > recovered_data.sql

# Import to original instance
mysql -h <original-endpoint> -u admin -p dev_db < recovered_data.sql

# Cleanup recovery cluster
aws rds delete-db-cluster \
  --db-cluster-identifier recovery-cluster \
  --skip-final-snapshot
```

### 3. Document and Communicate
```bash
# Create data loss report
cat > DATA_LOSS_REPORT.md << 'EOF'
# Data Loss Incident Report

## Summary
- Date: YYYY-MM-DD
- Environment: DEV/UAT/PPE
- Duration of divergence: X hours

## Data Affected
- Table: orders
  - Records lost: X
  - Records recovered: Y
  - Records unrecoverable: Z

## Business Impact
- [Describe impact]

## Recovery Actions Taken
- [List actions]

## Prevention Measures
- [List preventive measures]
EOF
```

## Lessons Learned

After rollback, conduct post-mortem:

1. **What went wrong?**
   - Technical issues
   - Process issues
   - Communication issues

2. **What could be improved?**
   - Better testing procedures
   - More comprehensive monitoring
   - Improved rollback automation

3. **Action items**
   - Update procedures
   - Add safeguards
   - Improve training

## Prevention for Next Attempt

Before attempting migration again:

1. **More thorough testing**
   - Extended testing period
   - Load testing
   - Failover testing

2. **Better monitoring**
   - More granular metrics
   - Automated alerts
   - Real-time dashboards

3. **Staged rollout**
   - Smaller user groups first
   - Gradual traffic shift
   - Easy rollback at each stage

4. **Use AWS DMS**
   - Continuous replication
   - Minimal downtime
   - Easy rollback

5. **Blue-Green Deployment**
   - Keep both environments running
   - Switch traffic gradually
   - Quick rollback by switching traffic

## Emergency Contacts

- DevOps Lead: [Contact]
- Database Team: [Contact]
- Application Team: [Contact]
- AWS Support: [Support plan details]
- On-Call: [Rotation link]

---

**Remember:** The goal of rollback is to restore service stability. Data recovery can be addressed after service is restored if necessary.
