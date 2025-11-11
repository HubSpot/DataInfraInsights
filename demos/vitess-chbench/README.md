# ABOUTME: Entry point README for Vitess CH-benCHmark demo environment.
# ABOUTME: Orients new contributors and provides sandbox test checklist for Brett's validation.

# Vitess CH-benCHmark Demo

A complete demonstration environment showing Vitess with continuous CH-benCHmark load generation and MySQL performance schema monitoring using a custom mysqld_exporter with ps-digest derived metrics.

## Prerequisites

Before starting, ensure you have:

- kubectl configured with cluster access
- Vitess operator CRDs installed in the cluster
- Default StorageClass available
- AWS LoadBalancer controller installed (for kOps clusters)
- Access to pre-built mysqld_exporter image with ps-digest metrics
- An S3 bucket accessible via the nodes' IAM role. By default the manifests use `vitess-demo-backups` in `us-east-1`. You can override the bucket/region in `manifests/vitess/vitesscluster.yaml`.

### Creating the S3 bucket and IAM permissions (example)

```bash
aws s3api create-bucket \
  --bucket vitess-demo-backups \
  --region us-east-1 
```

Attach a policy to the worker node IAM role (or instance profile) granting read/write to that bucket:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject",
        "s3:ListBucket"
      ],
      "Resource": [
        "arn:aws:s3:::vitess-demo-backups",
        "arn:aws:s3:::vitess-demo-backups/*"
      ]
    }
  ]
}
```

Apply it to the node IAM role (e.g., `nodes.democluster.dbinsightskubecon.link`) using your usual tooling (`aws iam put-role-policy ...` or via kOps).

## Required Reading

**MUST READ BEFORE IMPLEMENTATION:**
- `../../docs/plans/DESIGN-chbench.md` - Complete architecture and design decisions
- `../../docs/plans/vitess-chbench-demo.md` - Step-by-step implementation plan
- `../../JOURNAL.md` - Recent decisions and progress notes

## Quick Start

1. **Ensure Vitess Operator Is Installed**
   ```bash
   kubectl get pods -n vitess-demo -l planetscale.com/component=vtctld
   ```
   The namespace must contain a fresh operator install before applying the demo manifests.

2. **Create Namespace + Apply VitessCluster Bundle**
   ```bash
   kubectl apply -f manifests/base/namespace.yaml
   kubectl apply -f manifests/vitess/vitesscluster.yaml
   ```
   This single file includes the `example-cluster-config` secret from `101_initial_cluster.yaml` plus the S3 backup configuration. (Current release targets amd64 nodes; Arm64 support will follow.)

3. **Deploy Demo Environment**
   ```bash
   ./scripts/deploy.sh
   ```

4. **Access Monitoring**
   - Grafana: `kubectl get svc grafana -n vitess-demo -o wide`
   - Prometheus: `kubectl get svc prometheus -n vitess-demo -o wide`

## Sandbox Test Checklist

**For Brett's validation in sandbox environment:**

### Phase 1: Manifest Validation
```bash
# Should succeed - namespace creation
kubectl apply --dry-run=client -f manifests/base/namespace.yaml

kubectl apply --dry-run=client -f manifests/vitess/vitesscluster.yaml
kubectl apply --dry-run=client -f manifests/monitoring/
kubectl apply --dry-run=client -f manifests/loadtest/
```

### Phase 2: Script Testing
```bash
# Verify that the custom exporter image is accessible (amd64 default)
docker pull public.ecr.aws/x8r9z8q2/mysqld-exporter:v0.14.0-bwarminski-amd64
docker run --rm public.ecr.aws/x8r9z8q2/mysqld-exporter:v0.14.0-bwarminski-amd64 mysqld_exporter --help | grep perf_schema.eventsstatements.digest

# Expected: Shows the custom collector flag
```

### Phase 3: Deployment Script
```bash
# Should show all kubectl commands without executing
./scripts/deploy.sh --dry-run

# Verify jq can parse any JSON dashboards
find docs/dashboards/ -name "*.json" -exec jq empty {} \; 2>/dev/null || echo "No dashboards yet"
```

### Expected Results
- **VitessCluster dry-run**: May fail if Vitess operator CRDs not installed
- **Namespace dry-run**: "namespace/vitess-demo created (dry run)"
- **Script help commands**: Should show usage information
- **Deploy script --dry-run**: Should list all kubectl commands
- **Image build --dry-run**: Should work, may fail without registry access

### Before Real Deployment
- Verify Vitess operator CRDs installed: `kubectl get crd vitessclusters.planetscale.com`
- Ensure `manifests/vitess/vitesscluster.yaml` references the correct mysqld_exporter image tag for your architecture.

Note: mysqld_exporter configuration is handled automatically by the Vitess operator using Unix socket authentication.

## Directory Structure

```
demos/vitess-chbench/
├── README.md                          # This file - start here
├── docs/
│   ├── testing.md                     # Detailed test validation commands
│   ├── usage.md                       # Usage guide (to be created)
│   └── dashboards/                    # Grafana dashboard definitions
├── manifests/
│   ├── base/                          # Namespace, RBAC
│   ├── vitess/                        # VitessCluster, services
│   ├── monitoring/                    # Prometheus, Grafana
│   └── loadtest/                      # CH-benCHmark runner, schema init
└── scripts/
    └── deploy.sh                      # Orchestrated deployment
```

## Components Overview

- **Stock Vitess Tablets**: Uses standard vitess/lite images with custom mysqld_exporter
- **Custom mysqld_exporter**: Separate image with ps-digest derived metrics
- **CH-benCHmark Load**: Continuous TPC-C/TPC-H mixed workload via go-tpc (connects through vtgate user `user`, which Vitess maps to MySQL account `vt_app`)
- **Monitoring Stack**: Prometheus + Grafana with curated dashboards
- **Performance Analysis**: Real-time MySQL digest percentages and rates as Prometheus metrics

## Custom mysqld_exporter Details

The demo uses a custom mysqld_exporter image that includes ps-digest derived metrics. This image is built separately and configured via the VitessCluster manifest.

### Pre-built Image

The custom mysqld_exporter image is available from the fork's automated builds:
1. **Source**: Fork of `prom/mysqld_exporter` with additional ps-digest collector
2. **Custom Metrics**: Real-time calculation of percentages and averages from performance_schema
3. **Integration**: Uses Vitess operator's native `spec.images.mysqldExporter` configuration
4. **Authentication**: Automatic Unix socket authentication (no passwords needed)
5. **Architecture**: Current manifest targets amd64 nodes only. Arm64 support will be documented later.

### Available Metrics

The custom collector `perf_schema.eventsstatements.digest` provides:
- `mysql_perf_schema_events_statements_digest_count_pct` - Percentage of total query count by digest
- `mysql_perf_schema_events_statements_digest_timer_pct` - Percentage of total query time by digest
- `mysql_perf_schema_events_statements_digest_avg_timer_ms` - Average query time in milliseconds
- Plus additional averages for rows affected/sent/examined per query

### VitessCluster Configuration

The operator automatically:
- Pulls the custom mysqld_exporter image
- Configures Unix socket authentication via DATA_SOURCE_NAME
- Applies extraFlags specified in the tablet pool configuration
- Manages the exporter container lifecycle alongside tablets

## Testing and Validation

For comprehensive validation and verification commands, see:
- **`docs/testing.md`** - Complete testing guide with verification commands for all components
- **`docs/manual-init.md`** - Manual schema initialization steps for troubleshooting
- **`docs/dashboards/README.md`** - Dashboard configuration and import instructions

## Troubleshooting

See `docs/testing.md` for detailed validation commands and expected outputs.

Common issues:
1. **Secret validation errors**: Reapply `manifests/vitess/vitesscluster.yaml` or edit the embedded `example-cluster-config` block if you need custom credentials.
2. **CRD not found**: Install Vitess operator CRDs first
3. **Image pull fails**: Verify access to the mysqld_exporter image registry
4. **Backup failures**: Ensure the `vitess-demo-backups` bucket exists in `us-east-1` (or update `vitess-backupstorage.yaml`) and that worker IAM roles can read/write to it.

## Next Steps After Deployment

1. Check workload status: `kubectl logs -f deploy/chbench-runner -n vitess-demo`
2. Verify metrics: `kubectl port-forward svc/prometheus -n vitess-demo 9090:9090`
   - Look for metrics starting with `mysql_perf_schema_events_statements_digest_`
3. Access Grafana: Use LoadBalancer IP or port-forward
4. Test custom collector: `docker run --rm public.ecr.aws/x8r9z8q2/mysqld-exporter:v0.14.0-bwarminski-amd64 mysqld_exporter --help | grep perf_schema.eventsstatements.digest`
