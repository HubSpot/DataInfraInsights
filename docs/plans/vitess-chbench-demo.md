ABOUTME: Implementation plan for the Vitess CH-benCHmark demo assets.
ABOUTME: Guides contributors on files, tests, and workflow expectations.

# Vitess CH-benCHmark Demo Implementation Plan

Audience: engineers new to this repo, Kubernetes, and Vitess. Follow every step, keep commits small, and apply Test Driven Development (write/modify tests or verification scripts first, run them to fail, implement, re-run until green).

## 1. Orientation & Guardrails
- Read `AGENTS.md`, `README.md`, `JOURNAL.md`, and `docs/plans/DESIGN-chbench.md` before touching anything.
- Work on a feature branch off `setup-databases`; name it `wip/vitess-chbench-demo` unless Brett specifies otherwise.
- Record each decision or open question in `JOURNAL.md` under the current date. Never delete existing notes.
- Every code/config/doc file MUST start with two `ABOUTME:` lines explaining its purpose (for YAML/MD files, add HTML comments if needed).
- Prefer `kubectl apply --dry-run=client -f <file>` and `kubectl kustomize` for linting manifests; Brett needs runnable commands to validate in a sandbox.
- Commit frequently: after creating structure, after each manifest group, after scripts/tests, and after docs. Include instructions for Brett to reproduce verification commands in commit messages or adjacent docs.

## 2. Repository Structure Setup
1. Create `demos/vitess-chbench/` with subdirectories:
   - `manifests/base/` (namespace, RBAC, storage annotations)
   - `manifests/secrets/` (template Secrets with placeholder values)
   - `manifests/vitess/` (operator CR usage, services, custom tablet spec)
   - `manifests/monitoring/` (Prometheus, Grafana)
   - `manifests/loadtest/` (CH-benCHmark Deployment + ConfigMaps)
   - `scripts/` (deployment helpers, schema bootstrap, image build helpers)
   - `docs/` (README, metrics notes, manual init, dashboards description)
   - `docs/dashboards/` (Grafana JSON exports)
2. Add `demos/vitess-chbench/README.md` describing the demo, prerequisites, and how to run tests. Include a “Sandbox Test Checklist” with commands Brett can copy.

## 3. Secrets Templates (TDD focus)
Tasks:
- Files: `manifests/secrets/vt-mysql-auth.yaml`, `manifests/secrets/vt-app-auth.yaml`, `manifests/secrets/chbench-db-creds.yaml`, `manifests/secrets/monitoring-auth.yaml`.
- Start by writing fail-first kubectl dry-run instructions in `demos/vitess-chbench/docs/testing.md` (e.g., `kubectl apply --dry-run=client -f manifests/secrets/vt-mysql-auth.yaml` should fail until placeholders are replaced).
- Implement template Secrets using base64 placeholder strings (e.g., `changeme-root-password`). Document replacement procedure in README.
- Tests: Run the dry-run commands; document expected failure (due to namespace absence) and final success after namespace manifest exists.

## 4. Custom Tablet Image Prep
Tasks:
- Inspect `linked_repos/vitess-hubspot/docker/tablet/root/usr/bin/ps-collect-digest-query.sh`; copy required logic/comments into `demos/vitess-chbench/scripts/ps-collect-digest-query.sh` (include ABOUTME comment at top).
- Create `demos/vitess-chbench/scripts/build-tablet-image.sh` that builds/pushes an image inheriting from the upstream operator tablet image. Script should accept `IMAGE_TAG` and `REGISTRY` env vars.
- Provide Dockerfile snippet under `demos/vitess-chbench/scripts/Dockerfile.tablet` showing how to add the script and configure supervisor/entrypoint.
- Tests: Add instructions for running `docker build` locally and using `docker run --rm IMAGE ps-collect-digest-query.sh -h` to ensure script is executable. Since Brett validates in a sandbox, describe how to set a fake registry and run `docker build --target test` if available.

## 5. Base Namespace & RBAC
Tasks:
- File: `manifests/base/namespace.yaml` defines `vitess-demo`; include annotations helpful for kOps (e.g., ELB idle timeout) if needed.
- Add `manifests/base/rbac.yaml` for any ServiceAccounts/ClusterRoles (Prometheus scraping, vtctld access).
- Tests: `kubectl apply --dry-run=client -f manifests/base/namespace.yaml` etc. Provide commands in README.

## 6. Vitess Operator Usage
Tasks:
- File: `manifests/vitess/vitesscluster.yaml` referencing the custom tablet image, single keyspace, one replica.
- Include Services: vtgate LoadBalancer (`manifests/vitess/vtgate-service.yaml`) and vtctld access.
- PVC templates referencing default StorageClass; set sizes (e.g., 20Gi) and storage requests.
- Embed env vars for ps-collector (collection schema `_ps_collect`, intervals, credentials from Secrets).
- Provide kOps-friendly annotations for LoadBalancer (e.g., `service.beta.kubernetes.io/aws-load-balancer-type: "classic"`).
- Tests: Document `kubectl apply --dry-run=client` commands and `kubectl describe vitesscluster` once CR installed. Add `scripts/check-vitess.sh` to poll vtctld gRPC readiness using `vtctldclient --server <vtctld>:15999 ListAllTablets`.

## 7. Prometheus & Grafana
Tasks:
- Prometheus manifest: Deployment + PVC + ConfigMap with scrape configs for vtgate, tablets, ps-collector, load test. Service type LoadBalancer.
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
- `scripts/deploy.sh` orchestrates: namespace -> secrets -> base -> vitess -> monitoring -> schema job -> load generator. Add `set -euo pipefail` and logging.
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
