#!/bin/bash
# ABOUTME: Bash script that runs vtctldclient commands via kubectl exec to load CH-benCHmark schema/data.
# ABOUTME: Provides manual alternative to the automated schema-bootstrap-job.yaml with optional data preparation.

set -euo pipefail

# Configuration
NAMESPACE="${NAMESPACE:-vitess-demo}"
KEYSPACE="${KEYSPACE:-chbench}"
RUN_PREPARE="${RUN_PREPARE:-true}"
VTCTLD_POD=""
VTCTLD_ENDPOINT="vtctld:15999"
WAREHOUSES="${WAREHOUSES:-10}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Bootstrap CH-benCHmark schema and optionally prepare test data via vtctldclient.

OPTIONS:
    -n, --namespace NAMESPACE   Kubernetes namespace (default: vitess-demo)
    -k, --keyspace KEYSPACE     Vitess keyspace name (default: chbench)
    --run-prepare              Enable data preparation with go-tpc (default: true)
    --no-prepare               Skip data preparation step
    --warehouses COUNT         Number of warehouses for data prep (default: 10)
    --dry-run                  Print commands without executing
    -h, --help                 Show this help

EXAMPLES:
    $0                              # Use defaults (includes data prep)
    $0 --no-prepare                 # Schema/VSchema only, no data loading
    $0 --warehouses 20              # Custom warehouse count for data prep
    $0 -n my-demo -k mybench       # Custom namespace and keyspace
    $0 --dry-run                   # Show what would be executed

PREREQUISITES:
    - kubectl configured and connected to cluster
    - VitessCluster deployed and tablets healthy
    - vtctld pod running in target namespace
    - For data prep: vtgate accessible and go-tpc image available
EOF
}

find_vtctld_pod() {
    log_info "Looking for vtctld pod in namespace '$NAMESPACE'..."

    VTCTLD_POD=$(kubectl get pods -n "$NAMESPACE" -l app=vitess,component=vtctld -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

    if [[ -z "$VTCTLD_POD" ]]; then
        log_error "No vtctld pod found in namespace '$NAMESPACE'"
        log_error "Expected pod with labels: app=vitess,component=vtctld"
        kubectl get pods -n "$NAMESPACE" | head -5
        exit 1
    fi

    log_info "Found vtctld pod: $VTCTLD_POD"
}

wait_for_vtctld() {
    log_info "Checking vtctld readiness..."

    local max_attempts=30
    local attempt=1

    while [[ $attempt -le $max_attempts ]]; do
        if kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- vtctldclient --server "$VTCTLD_ENDPOINT" GetKeyspace "$KEYSPACE" &>/dev/null; then
            log_info "vtctld is ready and keyspace '$KEYSPACE' exists!"
            return 0
        fi

        log_warn "Attempt $attempt/$max_attempts: vtctld or keyspace not ready, waiting..."
        sleep 10
        ((attempt++))
    done

    log_error "vtctld readiness check timed out after $max_attempts attempts"
    exit 1
}

apply_schema() {
    log_info "Applying CH-benCHmark schema to keyspace '$KEYSPACE'..."

    local schema_sql="/tmp/chbench_schema.sql"

    # Create schema in pod
    kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- bash -c "cat > $schema_sql" << 'EOF'
CREATE TABLE IF NOT EXISTS warehouse (
  w_id int NOT NULL,
  w_name varchar(10) DEFAULT NULL,
  w_street_1 varchar(20) DEFAULT NULL,
  w_street_2 varchar(20) DEFAULT NULL,
  w_city varchar(20) DEFAULT NULL,
  w_state char(2) DEFAULT NULL,
  w_zip char(9) DEFAULT NULL,
  w_tax decimal(4,4) DEFAULT NULL,
  w_ytd decimal(12,2) DEFAULT NULL,
  PRIMARY KEY (w_id)
);

CREATE TABLE IF NOT EXISTS district (
  d_id int NOT NULL,
  d_w_id int NOT NULL,
  d_name varchar(10) DEFAULT NULL,
  d_street_1 varchar(20) DEFAULT NULL,
  d_street_2 varchar(20) DEFAULT NULL,
  d_city varchar(20) DEFAULT NULL,
  d_state char(2) DEFAULT NULL,
  d_zip char(9) DEFAULT NULL,
  d_tax decimal(4,4) DEFAULT NULL,
  d_ytd decimal(12,2) DEFAULT NULL,
  d_next_o_id int DEFAULT NULL,
  PRIMARY KEY (d_w_id,d_id)
);

CREATE TABLE IF NOT EXISTS customer (
  c_id int NOT NULL,
  c_d_id int NOT NULL,
  c_w_id int NOT NULL,
  c_first varchar(16) DEFAULT NULL,
  c_middle char(2) DEFAULT NULL,
  c_last varchar(16) DEFAULT NULL,
  c_street_1 varchar(20) DEFAULT NULL,
  c_street_2 varchar(20) DEFAULT NULL,
  c_city varchar(20) DEFAULT NULL,
  c_state char(2) DEFAULT NULL,
  c_zip char(9) DEFAULT NULL,
  c_phone char(16) DEFAULT NULL,
  c_since datetime DEFAULT NULL,
  c_credit char(2) DEFAULT NULL,
  c_credit_lim bigint DEFAULT NULL,
  c_discount decimal(4,4) DEFAULT NULL,
  c_balance decimal(12,2) DEFAULT NULL,
  c_ytd_payment decimal(12,2) DEFAULT NULL,
  c_payment_cnt smallint DEFAULT NULL,
  c_delivery_cnt smallint DEFAULT NULL,
  c_data text,
  PRIMARY KEY (c_w_id,c_d_id,c_id),
  KEY idx_customer (c_w_id,c_d_id,c_last,c_first)
);

CREATE TABLE IF NOT EXISTS history (
  h_c_id int DEFAULT NULL,
  h_c_d_id int DEFAULT NULL,
  h_c_w_id int DEFAULT NULL,
  h_d_id int DEFAULT NULL,
  h_w_id int DEFAULT NULL,
  h_date datetime DEFAULT NULL,
  h_amount decimal(6,2) DEFAULT NULL,
  h_data varchar(24) DEFAULT NULL,
  KEY idx_h_w_id (h_w_id),
  KEY idx_h_c_w_id (h_c_w_id,h_c_d_id,h_c_id)
);

CREATE TABLE IF NOT EXISTS new_order (
  no_o_id int NOT NULL,
  no_d_id int NOT NULL,
  no_w_id int NOT NULL,
  PRIMARY KEY (no_w_id,no_d_id,no_o_id)
);

CREATE TABLE IF NOT EXISTS orders (
  o_id int NOT NULL,
  o_d_id int NOT NULL,
  o_w_id int NOT NULL,
  o_c_id int DEFAULT NULL,
  o_entry_d datetime DEFAULT NULL,
  o_carrier_id int DEFAULT NULL,
  o_ol_cnt int DEFAULT NULL,
  o_all_local int DEFAULT NULL,
  PRIMARY KEY (o_w_id,o_d_id,o_id),
  KEY idx_order (o_w_id,o_d_id,o_c_id,o_id)
);

CREATE TABLE IF NOT EXISTS order_line (
  ol_o_id int NOT NULL,
  ol_d_id int NOT NULL,
  ol_w_id int NOT NULL,
  ol_number int NOT NULL,
  ol_i_id int DEFAULT NULL,
  ol_supply_w_id int DEFAULT NULL,
  ol_delivery_d datetime DEFAULT NULL,
  ol_quantity int DEFAULT NULL,
  ol_amount decimal(6,2) DEFAULT NULL,
  ol_dist_info char(24) DEFAULT NULL,
  PRIMARY KEY (ol_w_id,ol_d_id,ol_o_id,ol_number)
);

CREATE TABLE IF NOT EXISTS item (
  i_id int NOT NULL,
  i_im_id int DEFAULT NULL,
  i_name varchar(24) DEFAULT NULL,
  i_price decimal(5,2) DEFAULT NULL,
  i_data varchar(50) DEFAULT NULL,
  PRIMARY KEY (i_id)
);

CREATE TABLE IF NOT EXISTS stock (
  s_i_id int NOT NULL,
  s_w_id int NOT NULL,
  s_quantity int DEFAULT NULL,
  s_dist_01 char(24) DEFAULT NULL,
  s_dist_02 char(24) DEFAULT NULL,
  s_dist_03 char(24) DEFAULT NULL,
  s_dist_04 char(24) DEFAULT NULL,
  s_dist_05 char(24) DEFAULT NULL,
  s_dist_06 char(24) DEFAULT NULL,
  s_dist_07 char(24) DEFAULT NULL,
  s_dist_08 char(24) DEFAULT NULL,
  s_dist_09 char(24) DEFAULT NULL,
  s_dist_10 char(24) DEFAULT NULL,
  s_ytd decimal(8,0) DEFAULT NULL,
  s_order_cnt smallint DEFAULT NULL,
  s_remote_cnt smallint DEFAULT NULL,
  s_data varchar(50) DEFAULT NULL,
  PRIMARY KEY (s_w_id,s_i_id)
);
EOF

    # Apply schema
    kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- vtctldclient --server "$VTCTLD_ENDPOINT" ApplySchema --sql-file "$schema_sql" "$KEYSPACE"
    log_info "Schema applied successfully!"
}

apply_vschema() {
    log_info "Applying VSchema for unsharded keyspace '$KEYSPACE'..."

    local vschema_json="/tmp/chbench_vschema.json"

    # Create VSchema in pod
    kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- bash -c "cat > $vschema_json" << 'EOF'
{
  "sharded": false,
  "tables": {
    "warehouse": {},
    "district": {},
    "customer": {},
    "history": {},
    "new_order": {},
    "orders": {},
    "order_line": {},
    "item": {},
    "stock": {}
  }
}
EOF

    # Apply VSchema
    kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- vtctldclient --server "$VTCTLD_ENDPOINT" ApplyVSchema --vschema-file "$vschema_json" "$KEYSPACE"
    log_info "VSchema applied successfully!"
}

verify_schema() {
    log_info "Verifying schema deployment..."

    # Show tables via vtgate
    kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- mysql -h vtgate -P 3306 -u user -D "$KEYSPACE" -e "SHOW TABLES;"

    log_info "Schema verification complete!"
}

prepare_data() {
    if [[ "$RUN_PREPARE" != "true" ]]; then
        log_info "Skipping data preparation (RUN_PREPARE=false)"
        return 0
    fi

    log_info "Running TPC-C data preparation with $WAREHOUSES warehouses..."

    # Wait for vtgate readiness
    log_info "Waiting for vtgate readiness..."
    local max_attempts=30
    local attempt=1

    while [[ $attempt -le $max_attempts ]]; do
        if kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- mysqladmin ping -h vtgate -P 3306 -u user --connect-timeout=5 --silent 2>/dev/null; then
            log_info "vtgate is ready!"
            break
        fi

        log_warn "Attempt $attempt/$max_attempts: vtgate not ready, waiting..."
        sleep 10
        ((attempt++))
    done

    if [[ $attempt -gt $max_attempts ]]; then
        log_error "vtgate readiness check timed out"
        exit 1
    fi

    # Run go-tpc prepare
    log_info "Running go-tpc tpcc prepare..."
    kubectl run go-tpc-prepare \
        --rm -i \
        --restart=Never \
        --namespace="$NAMESPACE" \
        --image=public.ecr.aws/x8r9z8q2/go-tpc:latest \
        -- /go-tpc tpcc \
            -H vtgate \
            -P 3306 \
            -D "$KEYSPACE" \
            -U user \
            --warehouses "$WAREHOUSES" \
            --threads 4 \
            prepare

    log_info "Data preparation complete!"
}

main() {
    local dry_run=false

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -n|--namespace)
                NAMESPACE="$2"
                shift 2
                ;;
            -k|--keyspace)
                KEYSPACE="$2"
                shift 2
                ;;
            --run-prepare)
                RUN_PREPARE=true
                shift
                ;;
            --no-prepare)
                RUN_PREPARE=false
                shift
                ;;
            --warehouses)
                WAREHOUSES="$2"
                shift 2
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done

    log_info "CH-benCHmark Schema Bootstrap"
    log_info "Namespace: $NAMESPACE"
    log_info "Keyspace: $KEYSPACE"
    log_info "Run prepare: $RUN_PREPARE"
    log_info "Warehouses: $WAREHOUSES"
    log_info "Dry run: $dry_run"
    echo

    if [[ "$dry_run" == "true" ]]; then
        log_info "DRY RUN - Commands that would be executed:"
        echo "kubectl get pods -n $NAMESPACE -l app=vitess,component=vtctld"
        echo "kubectl exec -n $NAMESPACE <vtctld-pod> -- vtctldclient --server $VTCTLD_ENDPOINT GetKeyspace $KEYSPACE"
        echo "kubectl exec -n $NAMESPACE <vtctld-pod> -- vtctldclient --server $VTCTLD_ENDPOINT ApplySchema --sql-file /tmp/chbench_schema.sql $KEYSPACE"
        echo "kubectl exec -n $NAMESPACE <vtctld-pod> -- vtctldclient --server $VTCTLD_ENDPOINT ApplyVSchema --vschema-file /tmp/chbench_vschema.json $KEYSPACE"
        echo "kubectl exec -n $NAMESPACE <vtctld-pod> -- mysql -h vtgate -P 3306 -u user -D $KEYSPACE -e 'SHOW TABLES;'"
        if [[ "$RUN_PREPARE" == "true" ]]; then
            echo "kubectl run go-tpc-prepare --rm -i --image=public.ecr.aws/x8r9z8q2/go-tpc:latest -- go-tpc tpcc -H vtgate -P 3306 -D $KEYSPACE -U user --warehouses $WAREHOUSES prepare"
        fi
        return 0
    fi

    find_vtctld_pod
    wait_for_vtctld
    apply_schema
    apply_vschema
    verify_schema
    prepare_data

    log_info "Schema bootstrap completed successfully!"
}

main "$@"
