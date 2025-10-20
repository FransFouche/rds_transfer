#!/bin/bash
set -euo pipefail

# RDS Environment Deployment Script
# This script automates the deployment of a new RDS Aurora cluster

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored messages
info() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Function to check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Check prerequisites
check_prerequisites() {
    info "Checking prerequisites..."
    
    local missing_tools=()
    
    if ! command_exists terraform; then
        missing_tools+=("terraform")
    fi
    
    if ! command_exists aws; then
        missing_tools+=("aws")
    fi
    
    if ! command_exists mysql; then
        missing_tools+=("mysql")
    fi
    
    if [ ${#missing_tools[@]} -gt 0 ]; then
        error "Missing required tools: ${missing_tools[*]}"
        error "Please install missing tools and try again"
        exit 1
    fi
    
    info "All required tools are installed"
    
    # Check AWS credentials
    if ! aws sts get-caller-identity &>/dev/null; then
        error "AWS credentials not configured or invalid"
        exit 1
    fi
    
    info "AWS credentials valid"
}

# Function to display usage
usage() {
    cat << EOF
Usage: $0 -e ENVIRONMENT [OPTIONS]

Deploy RDS Aurora cluster for specified environment

Required arguments:
    -e, --environment    Environment to deploy (dev, uat, or ppe)

Optional arguments:
    -p, --plan-only      Only run terraform plan, don't apply
    -a, --auto-approve   Skip interactive approval
    -d, --data-file      Path to SQL file to import after deployment
    -h, --help           Display this help message

Examples:
    $0 -e dev
    $0 -e uat --plan-only
    $0 -e ppe --auto-approve --data-file=/path/to/backup.sql

EOF
    exit 1
}

# Parse command line arguments
ENVIRONMENT=""
PLAN_ONLY=false
AUTO_APPROVE=false
DATA_FILE=""

while [[ $# -gt 0 ]]; do
    case $1 in
        -e|--environment)
            ENVIRONMENT="$2"
            shift 2
            ;;
        -p|--plan-only)
            PLAN_ONLY=true
            shift
            ;;
        -a|--auto-approve)
            AUTO_APPROVE=true
            shift
            ;;
        -d|--data-file)
            DATA_FILE="$2"
            shift 2
            ;;
        -h|--help)
            usage
            ;;
        *)
            error "Unknown option: $1"
            usage
            ;;
    esac
done

# Validate environment
if [ -z "$ENVIRONMENT" ]; then
    error "Environment is required"
    usage
fi

if [[ ! "$ENVIRONMENT" =~ ^(dev|uat|ppe)$ ]]; then
    error "Invalid environment: $ENVIRONMENT. Must be dev, uat, or ppe"
    exit 1
fi

# Main deployment function
deploy() {
    local env=$1
    
    info "Starting deployment for environment: $env"
    
    # Change to terraform directory
    cd "$(dirname "$0")/../terraform" || exit 1
    
    # Check if tfvars file exists
    if [ ! -f "environments/${env}.tfvars" ]; then
        error "Environment file not found: environments/${env}.tfvars"
        exit 1
    fi
    
    # Initialize Terraform
    info "Initializing Terraform..."
    terraform init
    
    # Validate configuration
    info "Validating Terraform configuration..."
    terraform validate
    
    # Create plan
    info "Creating Terraform plan..."
    terraform plan -var-file="environments/${env}.tfvars" -out="${env}.tfplan"
    
    if [ "$PLAN_ONLY" = true ]; then
        info "Plan-only mode. Review the plan above."
        info "To apply: terraform apply ${env}.tfplan"
        exit 0
    fi
    
    # Apply configuration
    if [ "$AUTO_APPROVE" = true ]; then
        info "Applying Terraform configuration (auto-approved)..."
        terraform apply "${env}.tfplan"
    else
        info "Review the plan above."
        read -p "Do you want to apply this configuration? (yes/no): " -r
        if [[ $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
            terraform apply "${env}.tfplan"
        else
            warn "Deployment cancelled by user"
            exit 0
        fi
    fi
    
    # Get outputs
    info "Retrieving cluster information..."
    CLUSTER_ENDPOINT=$(terraform output -raw cluster_endpoint)
    CLUSTER_ID=$(terraform output -raw cluster_id)
    DB_NAME=$(terraform output -raw cluster_database_name)
    
    info "Cluster deployed successfully!"
    info "Cluster ID: $CLUSTER_ID"
    info "Endpoint: $CLUSTER_ENDPOINT"
    info "Database: $DB_NAME"
    
    # Wait for cluster to be available
    info "Waiting for cluster to be fully available..."
    aws rds wait db-cluster-available --db-cluster-identifier "$CLUSTER_ID"
    info "Cluster is now available"
    
    # Import data if specified
    if [ -n "$DATA_FILE" ]; then
        import_data "$CLUSTER_ENDPOINT" "$DB_NAME" "$DATA_FILE"
    fi
    
    # Display connection information
    display_connection_info "$CLUSTER_ENDPOINT" "$DB_NAME"
}

# Function to import data
import_data() {
    local endpoint=$1
    local db_name=$2
    local file_path=$3
    
    info "Importing data from: $file_path"
    
    if [ ! -f "$file_path" ]; then
        error "Data file not found: $file_path"
        return 1
    fi
    
    read -p "Enter database username (default: admin): " -r DB_USER
    DB_USER=${DB_USER:-admin}
    
    read -s -p "Enter database password: " -r DB_PASSWORD
    echo
    
    info "Starting data import..."
    if mysql -h "$endpoint" -u "$DB_USER" -p"$DB_PASSWORD" "$db_name" < "$file_path"; then
        info "Data import completed successfully"
    else
        error "Data import failed"
        return 1
    fi
}

# Function to display connection information
display_connection_info() {
    local endpoint=$1
    local db_name=$2
    
    cat << EOF

${GREEN}==================================================
Deployment Complete!
==================================================${NC}

Connection Information:
-----------------------
Endpoint:     $endpoint
Database:     $db_name
Port:         3306

To connect:
-----------
mysql -h $endpoint -u admin -p $db_name

Next Steps:
-----------
1. Test connectivity to the database
2. Verify data if imported
3. Update application configuration
4. Run smoke tests
5. Monitor CloudWatch metrics

Terraform Outputs:
------------------
Run 'terraform output' for more information

Documentation:
--------------
See MIGRATION_GUIDE.md for detailed instructions

EOF
}

# Main execution
main() {
    check_prerequisites
    deploy "$ENVIRONMENT"
}

main
