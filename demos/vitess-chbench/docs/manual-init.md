# Manual Schema and Data Initialization

<!-- ABOUTME: Manual vtctl commands for CH-benCHmark schema and data initialization in Vitess. -->
<!-- ABOUTME: Provides step-by-step troubleshooting alternative to the two-stage automated Job and script. -->

This document provides manual instructions for initializing the CH-benCHmark schema and test data in your Vitess cluster using vtctldclient commands and go-tpc. Use these steps when troubleshooting the automated schema bootstrap job or script.

**Important**: Data loading now happens as part of the schema bootstrap process. The schema-bootstrap-job.yaml includes both schema creation (initContainer) and data preparation (main container) to prevent duplicate-key errors from the workload runner.

## Prerequisites

- VitessCluster deployed with healthy tablets
- kubectl access to the cluster
- vtctld pod running in target namespace
- Keyspace created and ready

## Step 1: Find and Access vtctld

Find the vtctld pod in your namespace:

```bash
export NAMESPACE=vitess-demo
export KEYSPACE=chbench

kubectl get pods -n $NAMESPACE -l app=vitess,component=vtctld
```

Identify the pod name (e.g., `example-cluster-vtctld-c5dcf7bc6-7qxmp`) and set it as a variable:

```bash
export VTCTLD_POD=<your-vtctld-pod-name>
```

## Step 2: Verify Cluster Readiness

Check that vtctld can see your keyspace:

```bash
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  vtctldclient --server vtctld:15999 GetKeyspace $KEYSPACE
```

Expected output should show keyspace details without errors.

List tablets to ensure they're healthy:

```bash
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  vtctldclient --server vtctld:15999 ListAllTablets
```

Look for tablets in the `chbench` keyspace with status `SERVING`.

## Step 3: Apply Schema

Create and apply the CH-benCHmark schema:

```bash
# Create schema file in the vtctld pod
kubectl exec -n $NAMESPACE $VTCTLD_POD -- bash -c 'cat > /tmp/chbench_schema.sql' << 'EOF'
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

# Apply the schema
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  vtctldclient --server vtctld:15999 \
  ApplySchema --sql-file /tmp/chbench_schema.sql $KEYSPACE
```

Expected output: `Successfully applied the schema to the keyspace chbench`

## Step 4: Apply VSchema

Create and apply the VSchema for the unsharded keyspace:

```bash
# Create VSchema file
kubectl exec -n $NAMESPACE $VTCTLD_POD -- bash -c 'cat > /tmp/chbench_vschema.json' << 'EOF'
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
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  vtctldclient --server vtctld:15999 \
  ApplyVSchema --vschema-file /tmp/chbench_vschema.json $KEYSPACE
```

Expected output: `Successfully applied the VSchema for keyspace chbench`

## Step 5: Verify Schema

Confirm tables were created successfully:

```bash
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  mysql -h vtgate -P 3306 -u user -D $KEYSPACE -e "SHOW TABLES;"
```

Expected output should list all 9 CH-benCHmark tables:
- customer
- district
- history
- item
- new_order
- order_line
- orders
- stock
- warehouse

## Step 6: Test Data Access (Optional)

You can test basic connectivity by running a simple query:

```bash
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  mysql -h vtgate -P 3306 -u user -D $KEYSPACE -e "SELECT COUNT(*) FROM warehouse;"
```

This should return `0` for a freshly initialized schema.

## Troubleshooting

### Schema Application Fails

If schema application fails:

1. Check tablet health:
   ```bash
   kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
     vtctldclient --server vtctld:15999 ListAllTablets
   ```

2. Check tablet logs:
   ```bash
   kubectl logs -n $NAMESPACE -l app=vitess,component=vttablet
   ```

### VSchema Application Fails

If VSchema application fails:

1. Verify the JSON syntax:
   ```bash
   kubectl exec -n $NAMESPACE $VTCTLD_POD -- cat /tmp/chbench_vschema.json | jq .
   ```

2. Check existing VSchema:
   ```bash
   kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
     vtctldclient --server vtctld:15999 GetVSchema $KEYSPACE
   ```

### Cannot Connect to vtctld

If vtctldclient commands fail:

1. Check vtctld pod is running:
   ```bash
   kubectl get pods -n $NAMESPACE -l component=vtctld
   ```

2. Check vtctld service:
   ```bash
   kubectl get svc -n $NAMESPACE vtctld
   ```

3. Test vtctld connectivity:
   ```bash
   kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
     vtctldclient --server vtctld:15999 GetKeyspaces
   ```

## Step 6: Data Loading with go-tpc

After schema and VSchema are applied, load test data using go-tpc:

```bash
# Wait for vtgate readiness
echo "Waiting for vtgate readiness..."
while ! kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  mysqladmin ping -h vtgate -P 3306 -u user --connect-timeout=5 --silent 2>/dev/null; do
  echo "vtgate not ready, waiting..."
  sleep 5
done
echo "vtgate is ready!"

# Run TPC-C data preparation (10 warehouses by default)
kubectl run go-tpc-prepare \
  --rm -i \
  --restart=Never \
  --namespace=$NAMESPACE \
  --image=public.ecr.aws/x8r9z8q2/go-tpc:latest \
  -- /go-tpc tpcc \
    -H vtgate \
    -P 3306 \
    -D $KEYSPACE \
    -U user \
    --warehouses 10 \
    --threads 4 \
    prepare
```

**Warning**: Only run data preparation once. Running it multiple times will cause duplicate key errors. If you need to reload data:

1. Delete existing tablets or drop/recreate the keyspace
2. Re-run the complete schema initialization process
3. Then run data preparation

## Verifying Data Load

Check that data was loaded successfully:

```bash
# Connect to vtgate directly to verify data load
kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  mysql -h vtgate -P 3306 -u user -D $KEYSPACE -e "SELECT COUNT(*) FROM warehouse;"

# Should return 10 (number of warehouses)

kubectl exec -n $NAMESPACE $VTCTLD_POD -- \
  mysql -h vtgate -P 3306 -u user -D $KEYSPACE -e "SELECT COUNT(*) FROM customer;"

# Should return 30000 (3000 customers per warehouse × 10 warehouses)
```

## Next Steps

Once schema and data initialization is complete:

1. The CH-benCHmark workload runner will only execute workload loops (no more data preparation)
2. Runner restarts will not cause duplicate key errors
3. Monitor table access patterns via Grafana dashboards
4. Verify performance_schema digest metrics are being collected
5. Check Prometheus targets for successful scraping

For automated alternatives, see:
- `scripts/bootstrap-schema.sh` for scripted execution with `--run-prepare` flag
- `manifests/loadtest/schema-bootstrap-job.yaml` for two-stage Kubernetes Job (initContainer + main container)

**Important Notes for Recovery**:
- Data loading is now part of the bootstrap process, not the runner
- Rerunning the schema-bootstrap job requires deleting old tablets first
- The chbench-runner deployment no longer includes prepare logic
