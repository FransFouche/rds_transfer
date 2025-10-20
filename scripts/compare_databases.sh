#!/bin/bash
set -euo pipefail

# Database Comparison Script
# Compares table row counts between two databases

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

usage() {
    cat << EOF
Usage: $0 --source-host HOST --source-db DB --target-host HOST --target-db DB [OPTIONS]

Compare table counts between source and target databases

Required arguments:
    --source-host       Source database host
    --source-db         Source database name
    --target-host       Target database host
    --target-db         Target database name

Optional arguments:
    --source-user       Source database username (default: admin)
    --target-user       Target database username (default: admin)
    --output            Output file for comparison results
    --help              Display this help message

Example:
    $0 --source-host old-db.rds.amazonaws.com --source-db dev_db \\
       --target-host new-db.rds.amazonaws.com --target-db devdb

EOF
    exit 1
}

# Parse arguments
SOURCE_HOST=""
SOURCE_DB=""
SOURCE_USER="admin"
TARGET_HOST=""
TARGET_DB=""
TARGET_USER="admin"
OUTPUT_FILE=""

while [[ $# -gt 0 ]]; do
    case $1 in
        --source-host)
            SOURCE_HOST="$2"
            shift 2
            ;;
        --source-db)
            SOURCE_DB="$2"
            shift 2
            ;;
        --source-user)
            SOURCE_USER="$2"
            shift 2
            ;;
        --target-host)
            TARGET_HOST="$2"
            shift 2
            ;;
        --target-db)
            TARGET_DB="$2"
            shift 2
            ;;
        --target-user)
            TARGET_USER="$2"
            shift 2
            ;;
        --output)
            OUTPUT_FILE="$2"
            shift 2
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
if [ -z "$SOURCE_HOST" ] || [ -z "$SOURCE_DB" ] || [ -z "$TARGET_HOST" ] || [ -z "$TARGET_DB" ]; then
    error "All database connection parameters are required"
    usage
fi

# Check for mysql client
if ! command -v mysql &> /dev/null; then
    error "mysql client not found. Please install MySQL client tools"
    exit 1
fi

# Get passwords
read -s -p "Enter password for source database ($SOURCE_USER@$SOURCE_HOST): " SOURCE_PASSWORD
echo
read -s -p "Enter password for target database ($TARGET_USER@$TARGET_HOST): " TARGET_PASSWORD
echo

# Test connections
info "Testing source database connection..."
if ! mysql -h "$SOURCE_HOST" -u "$SOURCE_USER" -p"$SOURCE_PASSWORD" -e "SELECT 1;" "$SOURCE_DB" &>/dev/null; then
    error "Failed to connect to source database"
    exit 1
fi

info "Testing target database connection..."
if ! mysql -h "$TARGET_HOST" -u "$TARGET_USER" -p"$TARGET_PASSWORD" -e "SELECT 1;" "$TARGET_DB" &>/dev/null; then
    error "Failed to connect to target database"
    exit 1
fi

info "Both connections successful"

# Get list of tables from source
info "Retrieving table list from source database..."
TABLES=$(mysql -h "$SOURCE_HOST" -u "$SOURCE_USER" -p"$SOURCE_PASSWORD" -N -s "$SOURCE_DB" -e "SHOW TABLES;")

if [ -z "$TABLES" ]; then
    error "No tables found in source database"
    exit 1
fi

TABLE_COUNT=$(echo "$TABLES" | wc -l)
info "Found $TABLE_COUNT tables to compare"

# Prepare output
TIMESTAMP=$(date +%Y-%m-%d\ %H:%M:%S)
OUTPUT="
================================================================================
Database Comparison Report
================================================================================
Generated: $TIMESTAMP

Source: $SOURCE_USER@$SOURCE_HOST/$SOURCE_DB
Target: $TARGET_USER@$TARGET_HOST/$TARGET_DB

================================================================================
"

# Compare tables
info "Comparing table counts..."
echo "$OUTPUT"

printf "%-30s %15s %15s %15s %10s\n" "Table" "Source" "Target" "Difference" "Match"
printf "%-30s %15s %15s %15s %10s\n" "-----" "------" "------" "----------" "-----"

OUTPUT="$OUTPUT
$(printf "%-30s %15s %15s %15s %10s\n" "Table" "Source" "Target" "Difference" "Match")
$(printf "%-30s %15s %15s %15s %10s\n" "-----" "------" "------" "----------" "-----")
"

MISMATCH_COUNT=0
MATCH_COUNT=0

while IFS= read -r table; do
    # Get source count
    SOURCE_COUNT=$(mysql -h "$SOURCE_HOST" -u "$SOURCE_USER" -p"$SOURCE_PASSWORD" -N -s "$SOURCE_DB" -e "SELECT COUNT(*) FROM \`$table\`;")
    
    # Get target count
    TARGET_COUNT=$(mysql -h "$TARGET_HOST" -u "$TARGET_USER" -p"$TARGET_PASSWORD" -N -s "$TARGET_DB" -e "SELECT COUNT(*) FROM \`$table\`;" 2>/dev/null || echo "N/A")
    
    if [ "$TARGET_COUNT" = "N/A" ]; then
        DIFF="N/A"
        MATCH="${RED}MISSING${NC}"
        OUTPUT_MATCH="MISSING"
        MISMATCH_COUNT=$((MISMATCH_COUNT + 1))
    else
        DIFF=$((TARGET_COUNT - SOURCE_COUNT))
        if [ "$DIFF" -eq 0 ]; then
            MATCH="${GREEN}✓${NC}"
            OUTPUT_MATCH="✓"
            MATCH_COUNT=$((MATCH_COUNT + 1))
        else
            MATCH="${RED}✗${NC}"
            OUTPUT_MATCH="✗"
            MISMATCH_COUNT=$((MISMATCH_COUNT + 1))
        fi
    fi
    
    # Print to console with colors
    printf "%-30s %15s %15s %15s %10b\n" "$table" "$SOURCE_COUNT" "$TARGET_COUNT" "$DIFF" "$MATCH"
    
    # Add to output without colors
    OUTPUT="$OUTPUT
$(printf "%-30s %15s %15s %15s %10s\n" "$table" "$SOURCE_COUNT" "$TARGET_COUNT" "$DIFF" "$OUTPUT_MATCH")"
    
done <<< "$TABLES"

# Summary
SUMMARY="
================================================================================
Summary
================================================================================
Total Tables:    $TABLE_COUNT
Matching:        $MATCH_COUNT
Mismatched:      $MISMATCH_COUNT
"

echo "$SUMMARY"
OUTPUT="$OUTPUT
$SUMMARY
"

# Save to file if specified
if [ -n "$OUTPUT_FILE" ]; then
    echo "$OUTPUT" > "$OUTPUT_FILE"
    info "Comparison results saved to: $OUTPUT_FILE"
fi

# Exit with error if there are mismatches
if [ $MISMATCH_COUNT -gt 0 ]; then
    warn "Found $MISMATCH_COUNT table(s) with mismatched counts"
    exit 1
else
    info "All tables match!"
    exit 0
fi
