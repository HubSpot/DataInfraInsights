# Grafana Dashboards

<!-- ABOUTME: Documentation for Grafana dashboards included with the Vitess CH-benCHmark demo. -->
<!-- ABOUTME: Describes panel functionality, import process, and expected metrics for monitoring. -->

This directory contains Grafana dashboard configurations for monitoring the Vitess CH-benCHmark demo environment.

## Available Dashboards

### ps-digest-overview.json
A comprehensive dashboard for monitoring MySQL performance_schema digest metrics and Vitess cluster health during CH-benCHmark workload execution.

**Dashboard Sections:**

1. **Cluster Overview**
   - Vitess tablet health status
   - vtgate query rates and latency
   - Connection pool utilization

2. **Performance Schema Digest Metrics**
   - Top queries by execution count (`PCT_COUNT_STAR`)
   - Query execution time distribution (`PCT_TIMER_WAIT`)
   - Average query execution time (`AVG_TIMER_WAIT_MS`)
   - Per-query average performance metrics

3. **CH-benCHmark Workload**
   - Transaction rates by type (new order, payment, delivery, etc.)
   - Workload runner health and status
   - Database connection status

4. **Resource Utilization**
   - MySQL CPU and memory usage
   - Disk I/O patterns
   - Network throughput

**Key Metrics Explained:**

- `PCT_COUNT_STAR`: Percentage of total query executions for each digest
- `PCT_TIMER_WAIT`: Percentage of total execution time spent on each digest
- `AVG_TIMER_WAIT_MS`: Average execution time per query in milliseconds
- `mysql_perf_schema_eventsstatements_digest_*`: Custom metrics from ps-digest collector

## Dashboard Import Instructions

### Method 1: Automatic Provisioning (Recommended)

The Grafana deployment includes automatic dashboard provisioning. Dashboards are loaded automatically when the Grafana pod starts.

1. Verify dashboards are loaded:
   ```bash
   kubectl port-forward -n vitess-demo svc/grafana 3000:3000
   ```

2. Access Grafana at http://localhost:3000 (admin/admin)

3. Navigate to **Dashboards > Browse** and look for:
   - "Vitess CH-benCHmark Performance Overview"

### Method 2: Manual Import

If automatic provisioning fails, import manually:

1. Access Grafana UI
2. Click **+** (Create) > **Import**
3. Upload `ps-digest-overview.json` or copy/paste the JSON content
4. Configure data source: Select "Prometheus"
5. Click **Import**

### Method 3: API Import

Use the Grafana API for programmatic import:

```bash
# Get Grafana service endpoint
GRAFANA_URL=$(kubectl get svc grafana -n vitess-demo -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

# Import dashboard via API
curl -X POST \
  -H "Content-Type: application/json" \
  -d @docs/dashboards/ps-digest-overview.json \
  http://admin:admin@${GRAFANA_URL}:3000/api/dashboards/db
```

## Dashboard Validation

Validate dashboard JSON syntax before applying:

```bash
# Validate all dashboard JSON files
find docs/dashboards/ -name "*.json" -exec jq empty {} \;

# Check specific dashboard
jq empty docs/dashboards/ps-digest-overview.json && echo "Valid JSON"
```

## Expected Panel Behavior

### During Load Testing

1. **Query Count Distribution**: Should show TPC-C transaction patterns
   - High frequency: SELECT statements for inventory/customer lookups
   - Medium frequency: INSERT/UPDATE for order processing
   - Lower frequency: Complex reporting queries

2. **Execution Time Patterns**:
   - Fast queries (<10ms): Simple lookups, primary key selects
   - Medium queries (10-100ms): Multi-table joins, updates with indexes
   - Slow queries (>100ms): Complex aggregations, full table scans

3. **Workload Health**:
   - Steady transaction rates without errors
   - Consistent response times
   - No connection pool exhaustion

### Troubleshooting Indicators

- **No data in digest panels**: Check ps-digest collector is enabled on tablets
- **Missing workload metrics**: Verify chbench-runner deployment is healthy
- **High error rates**: Check tablet logs for MySQL errors
- **Flatlined metrics**: Confirm Prometheus is scraping all targets

## Customization

### Adding Custom Panels

To add custom monitoring panels:

1. Edit the dashboard in Grafana UI
2. Export the updated JSON
3. Replace the file in this directory
4. Redeploy Grafana or reimport manually

### Metric Queries

Common PromQL queries for custom panels:

```promql
# Top 10 queries by execution count
topk(10, mysql_perf_schema_eventsstatements_digest_count_star)

# Query latency 95th percentile
histogram_quantile(0.95, rate(mysql_perf_schema_eventsstatements_digest_timer_wait[5m]))

# vtgate query rate
rate(vtgate_api_count[1m])

# Tablet health status
up{job="vttablet"}
```

## Data Sources

The dashboards expect the following Prometheus data sources:

- **Prometheus**: Main metrics endpoint (default port 9090)
  - Vitess metrics (vtgate, vttablet)
  - Custom ps-digest metrics
  - Node/container metrics
  - CH-benCHmark workload metrics

Ensure all metric endpoints are configured as Prometheus scrape targets in the monitoring configuration.

## Refresh and Time Ranges

**Recommended Settings:**
- Refresh interval: 30s (for active monitoring) or 5m (for historical analysis)
- Default time range: Last 1 hour
- Max data points: 1000 (balances detail with performance)

**For Troubleshooting:**
- Use 5s refresh for real-time debugging
- Extend time range to 6-24h for trend analysis
- Enable auto-refresh during active incidents