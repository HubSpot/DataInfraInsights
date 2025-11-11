ABOUTME: Implementation plan for the Vitess CH-benCHmark demo assets.
ABOUTME: Guides contributors on files, tests, and workflow expectations.

# Vitess CH-benCHmark Demo Implementation Plan

Audience: engineers new to this repo, Kubernetes, and Vitess. Follow every step, keep commits small, and apply Test Driven Development (write/modify tests or verification scripts first, run them to fail, implement, re-run until green).

## 1. Orientation & Guardrails
- Read `AGENTS.md`, `README.md`, `JOURNAL.md`, and `docs/plans/DESIGN-chbench.md` before touching anything.
- Study `linked_repos/vitess/examples/operator/101_initial_cluster.yaml`; our Vitess resources must remain compatible with this baseline manifest (field names, required Secrets, image layout). Document any deviations in `JOURNAL.md` and explain why they’re necessary.
- Work on a feature branch off `setup-databases`; name it `wip/vitess-chbench-demo` unless Brett specifies otherwise.
- Record each decision or open question in `JOURNAL.md` under the current date. Never delete existing notes.
- Every code/config/doc file MUST start with two `ABOUTME:` lines explaining its purpose (for YAML/MD files, add HTML comments if needed).
- Prefer `kubectl apply --dry-run=client -f <file>` and `kubectl kustomize` for linting manifests; Brett needs runnable commands to validate in a sandbox.
- Commit frequently: after creating structure, after each manifest group, after scripts/tests, and after docs. Include instructions for Brett to reproduce verification commands in commit messages or adjacent docs.

## 2. Repository Structure Setup
1. Create `demos/vitess-chbench/` with subdirectories:
   - `manifests/base/` (namespace, RBAC, storage annotations)
   - `manifests/vitess/` (backup storage CR plus operator resources)
   - `manifests/monitoring/` (Prometheus, Grafana)
   - `manifests/loadtest/` (CH-benCHmark Deployment + ConfigMaps)
   - `scripts/` (deployment helpers, schema bootstrap, image build helpers)
   - `docs/` (README, metrics notes, manual init, dashboards description)
   - `docs/dashboards/` (Grafana JSON exports)
2. Add `demos/vitess-chbench/README.md` describing the demo, prerequisites, and how to run tests. Include a “Sandbox Test Checklist” with commands Brett can copy.

## 3. Vitess Bundle (backup storage + secret + cluster)
Tasks:
- Embed `example-cluster-config` (users.json, init_db.sql, rbac.yaml) directly into `manifests/vitess/vitesscluster.yaml`, mirroring `101_initial_cluster.yaml`.
- Embed the S3 backup configuration directly in `spec.backup.locations[]` (bucket `vitess-demo-backups`, region `us-east-1`, keyPrefix `vitess/chbench`). Document how to override.
- Tests: `kubectl apply --dry-run=client -f manifests/vitess/vitesscluster.yaml`.

## 4. Custom mysqld_exporter Configuration (Two-Exporter Strategy)
Tasks:
- Use pre-built custom mysqld_exporter image hosted at `public.ecr.aws/x8r9z8q2/mysqld-exporter:v0.14.0-bwarminski-fixed` (document arm64 tag alternative).
- Configure VitessCluster’s primary mysqld_exporter (the operator-managed one) with conservative collectors only: `global_status`, `global_variables`, `perf_schema.eventsstatements` (no digest metrics) so it stays fast. Keep debug logging optional via `extraFlags`.
- Inject a *second* mysqld_exporter container into each tablet pod via `sidecarContainers`. This sidecar runs the same image but only the ps-digest collectors (`collect.perf_schema.eventsstatements`, `collect.perf_schema.eventsstatements.digest_metrics`, tuned `limit`/`timelimit`, disable everything else). Expose it on containerPort `9105`.
- Ensure the operator allows arbitrary sidecars (VitessCluster spec supports `sidecarContainers`). Each sidecar must include `ABOUTME` comment notes in the manifest and resource requests/limits similar to the main exporter.
- Update Prometheus manifest:
  - Keep existing job scraping port `9104` for baseline metrics.
  - Add new job `mysqld_exporter_digest` scraping port `9105`.
  - Document new job in `README.md` and `docs/testing.md`, including curl commands for both ports.
- Tests: verify image accessibility (`docker pull`), check exporter flags (`mysqld_exporter --help`), `kubectl apply --dry-run=client -f manifests/vitess/vitesscluster.yaml`, and `kubectl port-forward` to both 9104/9105 to ensure metrics appear independently. Document Prometheus query commands for each job.

## 5. Base Namespace & RBAC
Tasks:
- File: `manifests/base/namespace.yaml` defines `vitess-demo`; include annotations helpful for kOps (e.g., ELB idle timeout) if needed.
- Add `manifests/base/rbac.yaml` for any ServiceAccounts/ClusterRoles (Prometheus scraping, vtctld access).
- Tests: `kubectl apply --dry-run=client -f manifests/base/namespace.yaml` etc. Provide commands in README.

## 6. Vitess Operator Usage (compatibility with 101_initial_cluster.yaml)
Tasks:
- Use `linked_repos/vitess/examples/operator/101_initial_cluster.yaml` as the authoritative reference. Start by copying it into `demos/vitess-chbench/manifests/vitess/vitesscluster.yaml` (adding ABOUTME comments) and modifying only what’s required for the demo (custom images, resource counts, keyspace naming). Keep field structure (e.g., `spec.images`, `cells`, `keyspaces[].partitionings[].shardTemplate`) intact unless Brett signs off on changes.
- Include Services: vtgate LoadBalancer (`manifests/vitess/vtgate-service.yaml`) and vtctld access.
- PVC templates referencing default StorageClass; set sizes (e.g., 20Gi) and storage requests.
- Embed env vars for mysqld_exporter (MySQL connection credentials from Secrets, collector flags).
- Provide kOps-friendly annotations for LoadBalancer (e.g., `service.beta.kubernetes.io/aws-load-balancer-type: "classic"`).
- Tests: Document `kubectl apply --dry-run=client` commands and `kubectl describe vitesscluster` once CR installed. Add `scripts/check-vitess.sh` to poll vtctld gRPC readiness using `vtctldclient --server <vtctld>:15999 ListAllTablets`.

## 7. Prometheus & Grafana
Tasks:
- Prometheus manifest: Deployment + PVC + ConfigMap with scrape configs for vtgate, tablets, mysqld_exporter, load test. Service type LoadBalancer.
- Grafana manifest: Deployment + PVC + ConfigMap for datasources, `docs/dashboards/*.json` auto-import. LoadBalancer Service.
- Add `docs/monitoring.md` describing dashboard IDs, queries, and ps-digest metrics fields.
- Tests: Provide `kubectl port-forward svc/prometheus -n vitess-demo 9090` instructions and `curl http://localhost:9090/-/healthy`. Same for Grafana (`kubectl get svc grafana -o wide`).

## 8. CH-benCHmark Load Generator
Tasks:
- Deployment manifest referencing PingCAP `go-tpc` image; mount ConfigMap `chbench-runner-config` containing `entrypoint.sh`, workload config, and sentinel file path.
- Provide environment variables for vtgate host/port from ConfigMap/Secret.
- Add `manifests/loadtest/serviceaccount.yaml` if RBAC needed.
- Tests: Document `kubectl logs deploy/chbench-runner -n vitess-demo --tail=100` and `kubectl exec deploy/chbench-runner -- ./entrypoint.sh --dry-run`.

## 9. Schema Initialization Paths
Tasks:
- Script `scripts/bootstrap-schema.sh` (bash) that runs vtctldclient commands via `kubectl exec` to load schema/data; begins with ABOUTME comments and TDD (write bats or shellcheck?).
- Doc `docs/manual-init.md` describing manual vtctl steps (ApplySchema, ApplyVSchema, workload import).
- Job manifest `manifests/loadtest/schema-bootstrap-job.yaml` that runs once automatically; include TTLSecondsAfterFinished.
- Tests: Provide instructions for `kubectl create job --from=... --dry-run=client -o yaml` and verifying vtgate tables via `kubectl exec deploy/vtgate ... mysql -e 'show tables'`.

## 10. Dashboards & Metrics Docs
Tasks:
- Place curated Grafana JSON in `docs/dashboards/ps-digest-overview.json` with ABOUTME header inside JSON comment (`// ABOUTME` not valid). Instead store README describing them and rely on Grafana’s provisioning.
- Document panel expectations in `docs/dashboards/README.md` with screenshots references (optional) and step-by-step import instructions.
- Tests: Validate JSON via `jq empty docs/dashboards/*.json` (document command) before committing.

## 11. Deployment Helper Script
Tasks:
- `scripts/deploy.sh` orchestrates: namespace -> vitess bundle (includes secret) -> monitoring -> schema job -> load generator. Add `set -euo pipefail` and logging.
- Script should offer `--dry-run` option that only prints kubectl commands.
- Include test instructions: run `./scripts/deploy.sh --dry-run` (should succeed) before actual apply.

## 12. Documentation & Testing Guide
Tasks:
- `docs/testing.md` centralizes every verification command Brett should run, grouped by component.
- Update top-level `README.md` to reference the demo and link to `demos/vitess-chbench/README.md`.
- Ensure each manifest/script README cross-links to testing instructions and states prerequisites (Vitess operator installed, docker registry access, AWS LoadBalancer support).

## 13. Final Checks
1. Run `git status`, ensure only intentional files changed.
2. Update `JOURNAL.md` with summary of work done and remaining TODOs.
3. Re-run all documented tests (dry-run applies, script dry-run, jq validation) and capture outputs for Brett.
4. Prepare final summary + next steps for Brett (e.g., metrics tuning, future resource classes) but do not implement extras (YAGNI).

Follow this plan sequentially; do not skip ahead. If any step requires new assumptions (e.g., additional tooling), pause and consult Brett before proceeding.
