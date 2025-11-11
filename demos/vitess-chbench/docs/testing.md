# ABOUTME: Testing commands for validating Vitess CH-benCHmark demo components.
# ABOUTME: Run these commands to verify proper deployment and functionality in sandbox environments.

# Vitess CH-benCHmark Demo Testing Guide

This document contains verification commands that can be run to validate the demo deployment.

## Prerequisites

- kubectl configured with cluster access
- Vitess operator CRDs installed
- Default StorageClass available
- AWS LoadBalancer controller installed (for kOps clusters)

## Phase 1: Manifest Validation (Dry-run Tests)

### Namespace Creation
```bash
# Should succeed
kubectl apply --dry-run=client -f manifests/base/namespace.yaml

# Should show namespace would be created
kubectl apply --dry-run=server -f manifests/base/namespace.yaml
```

### VitessCluster Validation
```bash
# Should succeed once secrets are properly configured
kubectl apply --dry-run=client -f manifests/vitess/vitess-backupstorage.yaml
kubectl apply --dry-run=client -f manifests/vitess/vitesscluster.yaml
kubectl apply --dry-run=client -f manifests/vitess/vtgate-service.yaml
```

### Monitoring Stack Validation
```bash
kubectl apply --dry-run=client -f manifests/monitoring/prometheus.yaml
kubectl apply --dry-run=client -f manifests/monitoring/grafana.yaml
```

### Load Generator Validation
```bash
kubectl apply --dry-run=client -f manifests/loadtest/chbench-runner.yaml
kubectl apply --dry-run=client -f manifests/loadtest/schema-bootstrap-job.yaml
```

## Phase 2: Deployment Verification

### Verify mysqld_exporter Image
```bash
docker pull public.ecr.aws/x8r9z8q2/mysqld-exporter:v0.14.0-bwarminski-amd64
docker run --rm public.ecr.aws/x8r9z8q2/mysqld-exporter:v0.14.0-bwarminski-amd64 mysqld_exporter --help | grep perf_schema.eventsstatements.digest

# For Arm64 clusters, pull the ...-arm64 tag instead.
```

### Namespace and Base Resources
```bash
# Apply namespace first
kubectl apply -f manifests/base/namespace.yaml

# Verify namespace exists
kubectl get namespace vitess-demo
kubectl describe namespace vitess-demo
```

### Apply Vitess Bundle
```bash
# Apply the combined secret + VitessCluster manifest
kubectl apply -f manifests/vitess/vitesscluster.yaml
```

## Phase 3: Component Health Checks

### Vitess Cluster Status
```bash
# Check VitessCluster status
kubectl get vitesscluster -n vitess-demo
kubectl describe vitesscluster vitess-chbench -n vitess-demo

# Verify tablets are ready
kubectl get vttablet -n vitess-demo
kubectl describe vttablet -n vitess-demo

# Check vtgate service
kubectl get svc vtgate -n vitess-demo -o wide
```

### Monitoring Stack Health
```bash
# Check Prometheus
kubectl get svc prometheus -n vitess-demo -o wide
kubectl port-forward svc/prometheus -n vitess-demo 9090:9090 &
curl -f http://localhost:9090/-/healthy
curl -f http://localhost:9090/api/v1/targets

# Check Grafana
kubectl get svc grafana -n vitess-demo -o wide
kubectl port-forward svc/grafana -n vitess-demo 3000:3000 &
curl -f http://localhost:3000/api/health
```

### Load Generator Status
```bash
# Check CH-benCHmark runner
kubectl get deploy chbench-runner -n vitess-demo
kubectl logs deploy/chbench-runner -n vitess-demo --tail=50

# Verify schema bootstrap job
kubectl get job schema-bootstrap -n vitess-demo
kubectl logs job/schema-bootstrap -n vitess-demo

# Check runner pod health (uses exec probes, not HTTP; HTTP endpoint only exists if python3 is present)
kubectl describe pod -l app=chbench-runner -n vitess-demo | grep -A5 "Readiness\|Liveness"
kubectl get pods -l app=chbench-runner -n vitess-demo
```

## Phase 4: Functional Testing

### Database Connectivity
```bash
# Test vtgate connectivity
kubectl exec deploy/chbench-runner -n vitess-demo -- mysql -uuser -h vtgate -P 3306 -e "SHOW DATABASES;"

# Check CH-benCHmark tables exist
kubectl exec deploy/chbench-runner -n vitess-demo -- mysql -uuser -h vtgate -P 3306 -e "USE chbench; SHOW TABLES;"
```

### Metrics Endpoints
```bash
# Find a vttablet pod first
VTTABLET_POD=$(kubectl get pods -n vitess-demo -l planetscale.com/component=vttablet -o jsonpath='{.items[0].metadata.name}')
echo "Using vttablet pod: $VTTABLET_POD"

# Test mysqld_exporter metrics (raw /metrics stream)
kubectl port-forward -n vitess-demo $VTTABLET_POD 9104:9104 &
curl -s http://localhost:9104/metrics | grep mysql_perf_schema_events_statements_digest

# Test digest-only exporter sidecar (port 9105)
kubectl port-forward -n vitess-demo $VTTABLET_POD 9105:9105 &
curl -s http://localhost:9105/metrics | grep mysql_perf_schema_events_statements_digest

# Verify Prometheus scraped the exporter (use Prometheus API on port 9090)
PROM_FWD_PID=""
kubectl port-forward svc/prometheus -n vitess-demo 9090:9090 &
PROM_FWD_PID=$!
sleep 2
curl -s "http://localhost:9090/api/v1/query?query=mysql_perf_schema_events_statements_digest_count_pct" | jq .
curl -s "http://localhost:9090/api/v1/query?query=mysql_perf_schema_events_statements_digest_timer_pct" | jq .
kill $PROM_FWD_PID
```

### Custom mysqld_exporter Verification
```bash
# Get the vttablet pod name
VTTABLET_POD=$(kubectl get pods -n vitess-demo -l planetscale.com/component=vttablet -o jsonpath='{.items[0].metadata.name}')

# Verify custom mysqld_exporter is running with ps-digest collector
kubectl exec -n vitess-demo $VTTABLET_POD -c mysqld-exporter -- pgrep -f mysqld_exporter
kubectl logs -n vitess-demo $VTTABLET_POD -c mysqld-exporter --tail=20

# Optional: load the Grafana digest dashboard
kubectl port-forward svc/grafana -n vitess-demo 3000:3000 &
GRAFANA_PID=$!
sleep 2
echo "Import docs/dashboards/vitess-chbench-digest.json via Grafana UI (http://localhost:3000)"
kubectl apply -f manifests/monitoring/grafana-dashboards/vitess-chbench-digest.yaml
kill $GRAFANA_PID

# Verify the custom image is being used
kubectl describe pod -n vitess-demo $VTTABLET_POD | grep "mysqld-exporter" -A 2
```

## Phase 5: Two-Stage Schema Bootstrap Testing

### Test Two-Stage Schema Bootstrap Job (TDD - Should Fail Initially)
```bash
# Delete existing schema bootstrap job if it exists
kubectl delete job schema-bootstrap -n vitess-demo --ignore-not-found=true

# Apply the new two-stage schema bootstrap job
kubectl apply -f manifests/loadtest/schema-bootstrap-job.yaml

# Watch both containers in the job - SHOULD FAIL until tpcc-prepare container exists
kubectl logs job/schema-bootstrap -n vitess-demo -c schema-bootstrap --follow &
kubectl logs job/schema-bootstrap -n vitess-demo -c tpcc-prepare --follow &

# Wait for job completion
kubectl wait --for=condition=Complete job/schema-bootstrap -n vitess-demo --timeout=600s

# Verify data was loaded exactly once
kubectl exec deploy/chbench-runner -n vitess-demo -- \
  mysql -uuser -h vtgate -P 3306 -D chbench -e "SELECT COUNT(*) FROM warehouse;"
```

### Test Runner Idempotency (No Duplicate Key Errors)
```bash
# Restart chbench-runner deployment multiple times
kubectl rollout restart deployment/chbench-runner -n vitess-demo
kubectl logs -f deployment/chbench-runner -n vitess-demo --tail=50 | grep -i "duplicate\|error" || echo "No duplicate key errors found"

# Wait and restart again
sleep 30
kubectl rollout restart deployment/chbench-runner -n vitess-demo
kubectl logs -f deployment/chbench-runner -n vitess-demo --tail=50 | grep -i "duplicate\|error" || echo "No duplicate key errors found"

# Verify warehouse count remains stable across restarts
WAREHOUSE_COUNT_1=$(kubectl exec deploy/chbench-runner -n vitess-demo -- \
  mysql -uuser -h vtgate -P 3306 -D chbench -s -N -e "SELECT COUNT(*) FROM warehouse;")

sleep 60

WAREHOUSE_COUNT_2=$(kubectl exec deploy/chbench-runner -n vitess-demo -- \
  mysql -uuser -h vtgate -P 3306 -D chbench -s -N -e "SELECT COUNT(*) FROM warehouse;")

echo "Warehouse count 1: $WAREHOUSE_COUNT_1"
echo "Warehouse count 2: $WAREHOUSE_COUNT_2"
[[ "$WAREHOUSE_COUNT_1" == "$WAREHOUSE_COUNT_2" ]] && echo "✅ Data remains stable" || echo "❌ Data count changed - possible duplicate loading"
```

## Phase 6: Cleanup Testing

### Resource Cleanup
```bash
# Test deployment script dry-run
./scripts/deploy.sh --dry-run

# Test cleanup
kubectl delete namespace vitess-demo --dry-run=client
```

## Expected Outputs

### Two-Stage Schema Bootstrap
- **schema-bootstrap init container**: Should complete with "Schema bootstrap complete!"
- **tpcc-prepare main container**: Should complete with "Prepare complete!" after loading test data
- **Warehouse count**: Should be 10 (default) and remain stable across runner restarts
- **Runner logs**: Should NOT contain "Running go-tpc prepare" lines after the refactoring

### Runner Pod Health
- **Readiness/Liveness probes**: Use exec probes checking metrics server PID, not HTTP probes
- **Pod status**: Should remain "Running" without probe-related restarts
- **Probe failures**: Should be rare and related to actual process issues, not HTTP timeouts

Document the expected success/failure outputs for each command to help troubleshooting.
