#!/bin/bash
set -euo pipefail

# Database Backup Script
# Creates logical backups of RDS databases

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

usage() {
    cat << EOF
Usage: $0 -h HOST -d DATABASE [OPTIONS]

Create a logical backup of an RDS database

Required arguments:
    -h, --host          Database host/endpoint
    -d, --database      Database name

Optional arguments:
    -u, --user          Database username (default: admin)
    -o, --output        Output directory (default: ./backups)
    -c, --compress      Compress the backup file
    --help              Display this help message

Examples:
    $0 -h mydb.abc.rds.amazonaws.com -d devdb
    $0 -h mydb.abc.rds.amazonaws.com -d devdb -u dbuser -o /backups --compress

EOF
    exit 1
}

# Parse arguments
HOST=""
DATABASE=""
USER="admin"
OUTPUT_DIR="./backups"
COMPRESS=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--host)
            HOST="$2"
            shift 2
            ;;
        -d|--database)
            DATABASE="$2"
            shift 2
            ;;
        -u|--user)
            USER="$2"
            shift 2
            ;;
        -o|--output)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        -c|--compress)
            COMPRESS=true
            shift
            ;;
        --help)
            usage
            ;;
        *)
            error "Unknown option: $1"
            usage
            ;;
    esac
done

# Validate required arguments
if [ -z "$HOST" ] || [ -z "$DATABASE" ]; then
    error "Host and database are required"
    usage
fi

# Check for mysqldump
if ! command -v mysqldump &> /dev/null; then
    error "mysqldump not found. Please install MySQL client tools"
    exit 1
fi

# Create output directory
mkdir -p "$OUTPUT_DIR"

# Generate filename
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
FILENAME="${DATABASE}-backup-${TIMESTAMP}.sql"
FILEPATH="${OUTPUT_DIR}/${FILENAME}"

# Get password
read -s -p "Enter database password for user '$USER': " PASSWORD
echo

# Test connection
info "Testing database connection..."
if ! mysql -h "$HOST" -u "$USER" -p"$PASSWORD" -e "SELECT 1;" "$DATABASE" &>/dev/null; then
    error "Failed to connect to database"
    exit 1
fi
info "Connection successful"

# Create backup
info "Starting backup of database '$DATABASE'..."
info "This may take a while depending on database size..."

if mysqldump -h "$HOST" \
    -u "$USER" \
    -p"$PASSWORD" \
    --single-transaction \
    --routines \
    --triggers \
    --events \
    --set-gtid-purged=OFF \
    --verbose \
    "$DATABASE" > "$FILEPATH" 2>&1; then
    
    info "Backup completed successfully"
    
    # Get file size
    SIZE=$(du -h "$FILEPATH" | cut -f1)
    info "Backup size: $SIZE"
    
    # Compress if requested
    if [ "$COMPRESS" = true ]; then
        info "Compressing backup..."
        gzip "$FILEPATH"
        FILEPATH="${FILEPATH}.gz"
        SIZE=$(du -h "$FILEPATH" | cut -f1)
        info "Compressed size: $SIZE"
    fi
    
    info "Backup saved to: $FILEPATH"
    
    # Generate checksum
    info "Generating checksum..."
    if command -v sha256sum &> /dev/null; then
        sha256sum "$FILEPATH" > "${FILEPATH}.sha256"
        info "Checksum saved to: ${FILEPATH}.sha256"
    fi
    
    # Display summary
    cat << EOF

${GREEN}==================================================
Backup Summary
==================================================${NC}

Database:     $DATABASE
Host:         $HOST
Timestamp:    $TIMESTAMP
Backup File:  $FILEPATH
Size:         $SIZE
Compressed:   $COMPRESS

To restore:
-----------
EOF
    
    if [ "$COMPRESS" = true ]; then
        echo "gunzip -c $FILEPATH | mysql -h <host> -u <user> -p <database>"
    else
        echo "mysql -h <host> -u <user> -p <database> < $FILEPATH"
    fi
    
else
    error "Backup failed"
    exit 1
fi
