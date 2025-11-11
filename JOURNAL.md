# JOURNAL

## 2024-01-14
- Initial repo survey: primarily prompt templates plus documentation (`ai-prompts` with MySQL slow query filter template).
- Reminder: follow Brett's structured design process (ask single questions, prefer multiple choice).
- Deployment choice: use raw kubectl manifests over Helm/Kustomize for Vitess demo.
- Demo structure: single `demos/vitess-chbench/` folder with manifest/script/doc subdirectories.
- Vitess topology: single keyspace, one replica.
- Load generation: long-running Job/Deployment looping CH-benCHmark inside cluster.
- Plan Grafana dashboards tailored to ps-digest metrics and provide import instructions later.
- Provide sample Secret manifests with placeholders for Vitess, workload, and monitoring credentials.
- Document both automated Job and manual vtctl workflows for CH-benCHmark schema initialization.
- Assume cluster default `StorageClass` for Vitess PVCs sized inside manifests.
- Target kOps-managed AWS clusters; include LoadBalancer services/node selectors suitable for that setup.
- Expose Grafana via AWS LoadBalancer Service for easy demo access.
- Expose Prometheus via LoadBalancer Service (no ingress dependency).
- Provide helper `deploy.sh` script that applies manifests sequentially plus manual fallback steps.
- Use single namespace (e.g., `vitess-demo`) to keep sample simple.
- Document ps-exporter integration inline with key script snippets/variables since linked repo stays private.
- Plan to build/publish custom Vitess tablet image embedding `ps-collect-digest-query.sh` sidecar logic. (SUPERSEDED: final approach uses stock tablets with custom mysqld_exporter only)
- Implementation note: Brett wants explicit sandbox-friendly test instructions provided alongside features.
- Wrote end-to-end implementation plan (`docs/plans/vitess-chbench-demo.md`) covering files, tests, and workflow.
- Captured full architecture in `docs/plans/DESIGN-chbench.md`; implementors must read it before the plan.
- Updated implementation plan to enforce compatibility with `linked_repos/vitess/examples/operator/101_initial_cluster.yaml` (VitessCluster spec + secrets).
- Cloned upstream `prom/mysqld_exporter` to `linked_repos/mysqld_exporter` to compare perf_schema digest metrics with our custom exporter.
- Dropped `_ps_collect` historical requirement entirely; implemented real-time ps-digest derived metrics in `prom/mysqld_exporter` fork without any dependency on historical collection tables.

### ps-collect-digest Analysis (2024-11-09)
- Found ps-collect scripts in `linked_repos/vitess-hubspot/docker/`:
  - `ps-collect-digest-save.sh`: Creates daily tables (_ps_collect schema) to store MySQL performance_schema digest data
  - `ps-collect-digest-query.sh`: Query tool for analyzing collected digest data with time intervals
  - `ps-collect-digest-purge.sh`: Cleanup script for old digest data
- Current collectd integration: Uses `collectd_mysql` Python plugin with `PsDigestStatsByDigest` enabled
- Data structure: Creates run, query, data, and sample tables daily for space optimization and easy purging
- Key insight: ps-collect-digest-save.sh already aggregates performance_schema.events_statements_summary_by_digest
- For Prometheus: Need to create custom exporter that reads from _ps_collect tables or performance_schema directly

### Vitess CH-benCHmark Demo Implementation Progress (2024-11-09)
- ✅ Created directory structure: demos/vitess-chbench/ with manifests/{base,secrets,vitess,monitoring,loadtest}, scripts/, docs/
- ✅ Namespace and secrets templates with placeholder base64 values (validated with Brett's dry-run tests)
- ✅ ps-collect-digest-query.sh: Full implementation restored from HubSpot source with complete digest analysis
- ✅ ps-prometheus-exporter.sh: Prometheus exporter with proper SCRAPE_INTERVAL honoring and metric caching
- ✅ build-tablet-image.sh: Fixed Docker build with proper BASE_IMAGE arg passing and permanent Dockerfile.tablet
- ✅ deploy.sh: Complete orchestrated deployment script with dry-run support and health checks
- ✅ README.md: Complete orientation guide with sandbox test checklist for validation
- ✅ Testing framework in docs/testing.md with proper TDD fail-first approach

### Secrets Compatibility Update (2024-11-09)
- 🔄 **Redesigned secrets to mirror 101_initial_cluster.yaml baseline**:
  - `example-cluster-config`: Main secret with users.json, init_db.sql, rbac.yaml (matches baseline structure)
  - `grafana-credentials`: Grafana admin username/password (defaults to admin/admin123pass)
- 🔄 **Implemented fail-first TDD approach**: All secrets use invalid-base64-* placeholders that cause kubectl validation failures until replaced
- 🔄 **Updated all documentation**: README, testing.md, deploy.sh now reflect invalid base64 placeholder behavior

### Task 4 Implementation Complete (2024-11-09)
- ✅ **Implemented custom mysqld_exporter with ps-digest derived metrics**:
  - Created `perf_schema_events_statements_digest.go` collector with real-time PCT_COUNT_STAR, PCT_TIMER_WAIT, AVG_TIMER_WAIT_MS, and per-query averages
  - Registered new collector in main exporter (perf_schema.eventsstatements.digest)
  - No dependency on _ps_collect historical tables - computes percentages from current performance_schema data
- ✅ **Updated build infrastructure for GitHub fork approach**: (SUPERSEDED by exporter-only approach)
  - Modified `build-tablet-image.sh` to clone from configurable GitHub fork instead of linked_repos
  - Updated Dockerfile.tablet to use Go binary instead of Bash scripts
  - Created mysqld-exporter-supervisor.conf for proper process management
  - Removed old ps-collect Bash scripts and supervisor configs
- ✅ **Cleaned up _ps_collect references**:
  - Updated implementation plan to remove historical collection requirements
  - Modified secrets templates for mysqld_exporter configuration
  - Documented approach in JOURNAL.md

### Final Update: Simplified Exporter-Only Approach (2024-11-09)
- ✅ **Removed custom tablet builds entirely**: Now uses stock vitess/lite images only
- ✅ **Pre-built mysqld_exporter**: Uses fork's automated crossbuild images instead of local builds
- ✅ **VitessCluster integration**: Configured to pull custom mysqld_exporter via spec.images.mysqldExporter
- ✅ **Documentation cleanup**: Removed all build scripts, ps-collect references, and custom tablet documentation
- ✅ **Exporter flags documented**: VitessCluster manifest shows extraFlags configuration for ps-digest collector
- ✅ **Applied 101_initial_cluster secret inline**: Vitess manifest now ships with ready-to-use `example-cluster-config` and no placeholder editing.
- ✅ **Added S3 backup storage**: Vitess bundle now includes a `VitessBackupStorage` object referencing an S3 bucket plus tablet pool/backup location wiring.

### Next Steps
- Create VitessCluster manifest based on 101_initial_cluster.yaml baseline ✅ DONE
- Verify if upstream `go-tpc` image supports CH-benCHmark loop; fallback to custom image if not
- Draft minimal Prometheus/Grafana manifests tailored for this demo

### 2025-11-10 Deploy Script Fix
- `kubectl wait` was targeting CR `vttablet`, which isn’t registered on fresh clusters; switched to waiting on pods labeled `planetscale.com/component=vttablet` in `demos/vitess-chbench/scripts/deploy.sh`.
- `show_status` now lists Vitess pods instead of failing on missing CRDs.

### 2025-11-10 Metrics Exporter Auth
- Added dedicated `vt_metrics@'%'` user in `init_db.sql`, pointed `mysqldExporter` at it, and disabled `config.my-cnf` so CLI flags provide creds (prevents “no user specified” validation errors).

### 2025-11-10 Load Prep Relocation
- Runner restart triggered duplicate-key errors because go-tpc `prepare` loops inside `chbench-runner` (`demos/vitess-chbench/manifests/loadtest/chbench-runner.yaml:11-56`)
- Need to move prepare/data-load logic into the one-shot schema bootstrap path (`demos/vitess-chbench/manifests/loadtest/schema-bootstrap-job.yaml`) so the deployment job remains idempotent while the runner only executes workload loops.
