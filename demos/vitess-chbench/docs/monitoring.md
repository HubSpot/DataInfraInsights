# ABOUTME: Documentation for Vitess CH-benCHmark monitoring stack and metrics.
# ABOUTME: Describes dashboard setup, ps-digest metrics fields, and key performance indicators.

# Vitess CH-benCHmark Monitoring Guide

## Overview

The monitoring stack consists of Prometheus for metrics collection and Grafana for visualization, both exposed via AWS LoadBalancer services.

## Access Information

### Prometheus
- **External Access**: `http://<prometheus-lb-endpoint>:9090`
- **Health Check**: `/api/v1/targets` to verify scrape targets
- **Internal Service**: `http://prometheus:9090` (within cluster)

### Grafana
- **External Access**: `http://<grafana-lb-endpoint>:3000`
- **Default Credentials**: `admin` / `admin123pass` (update the Secret in `manifests/monitoring/grafana.yaml` if you need something different)
- **Health Check**: `/api/health`

## Key Metrics

### Vitess Components

**vtgate Metrics** (Port 15001):
- `vitess_api_duration_seconds` - API call latencies
- `vitess_querypool_conns_*` - Connection pool metrics
- `vitess_query_count_total` - Query execution counts

**vttablet Metrics** (Port 15002):
- `vitess_mysql_*` - MySQL server metrics
- `vitess_tablet_query_*` - Tablet query performance
- `vitess_replication_lag_seconds` - Replication lag

### Custom ps-digest Metrics

**mysqld_exporter with ps-digest collector** (Port 9104):
- `mysql_perf_schema_events_statements_digest_count_pct` - Percentage of total queries by digest
- `mysql_perf_schema_events_statements_digest_timer_pct` - Percentage of total execution time by digest
- `mysql_perf_schema_events_statements_digest_avg_timer_wait_ms` - Average execution time per query in milliseconds
- `mysql_perf_schema_events_statements_digest_avg_rows_examined` - Average rows examined per execution
- `mysql_perf_schema_events_statements_digest_avg_rows_sent` - Average rows returned per execution

**Metric Labels**:
- `instance`: Pod name/IP
- `digest`: SQL fingerprint (first 32 chars of digest hash)
- `schema_name`: Database schema
- `query_sample_text`: Sample SQL statement (truncated)

### CH-benCHmark Application Metrics

**chbench-runner** (Port 8080):
- `chbench_transactions_total` - Transaction counts by type
- `chbench_transaction_duration_seconds` - Transaction latency histograms
- `chbench_connection_errors_total` - Database connection failures
- `chbench_workload_status` - Current workload phase (0=init, 1=running, 2=completed)

## Dashboard Setup

### Importing Dashboards

1. Access Grafana at the LoadBalancer endpoint
2. Login with admin credentials (update placeholder password first)
3. Navigate to Dashboards → Import
4. Use dashboard JSON from `docs/dashboards/` directory or import by ID

### Recommended Dashboard Layout

**Vitess Overview Dashboard**:
- vtgate QPS and latency trends
- Connection pool utilization
- Replication lag across tablets
- Error rate monitoring

**MySQL Performance Dashboard**:
- ps-digest top queries by execution time percentage
- Query latency distributions
- Rows examined vs rows sent ratios
- Schema-level query patterns

**CH-benCHmark Workload Dashboard**:
- Transaction throughput by type (NewOrder, Payment, etc.)
- Response time percentiles
- Error rates and connection issues
- Workload progression status

## Troubleshooting

### Common Issues

**No Metrics from mysqld_exporter**:
1. Verify custom image is being used: `kubectl describe pod -l planetscale.com/component=vttablet -n vitess-demo`
2. Check exporter logs: `kubectl logs -l planetscale.com/component=vttablet -c mysqld-exporter -n vitess-demo`
3. Confirm ps-digest collector is enabled in VitessCluster extraFlags

**Missing ps-digest Metrics**:
1. Ensure MySQL workload is active (queries must exist in performance_schema)
2. Check collector flag: `collect.perf_schema.eventsstatements.digest=true`
3. Verify MySQL user permissions for performance_schema access

**Dashboard Import Failures**:
1. Confirm Prometheus datasource is configured and reachable
2. Check metric name compatibility (ps-digest metrics use custom names)
3. Validate dashboard JSON syntax with `jq`

### Useful Commands

```bash
# Check Prometheus targets
kubectl port-forward svc/prometheus 9090 -n vitess-demo &
curl http://localhost:9090/api/v1/targets

# Verify ps-digest metrics
curl http://localhost:9090/api/v1/query?query=mysql_perf_schema_events_statements_digest_count_pct

# Test Grafana API
kubectl port-forward svc/grafana 3000 -n vitess-demo &
curl http://localhost:3000/api/health

# Check mysqld_exporter directly
kubectl port-forward -n vitess-demo svc/vttablet-primary 9104:9104 &
curl http://localhost:9104/metrics | grep mysql_perf_schema_events_statements_digest
```

## Performance Tuning

### Prometheus Configuration

For production environments, consider adjusting:
- `scrape_interval`: Default 15s may be too frequent for large deployments
- `storage.tsdb.retention.time`: Default 2h is minimal for demo purposes
- Resource limits based on metric cardinality and query load

### ps-digest Collector Tuning

The custom mysqld_exporter includes configuration options:
- Digest text truncation length (default: 120 chars)
- Schema filtering (focus on specific databases)
- Minimum execution count thresholds (reduce noise from infrequent queries)
