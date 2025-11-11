ABOUTME: Design reference for the Vitess CH-benCHmark demo environment.
ABOUTME: Implementors must read this before touching manifests, scripts, or docs.

# Vitess CH-benCHmark Demo Design

## Read Me First
- **Implementors MUST read this design end-to-end before following `vitess-chbench-demo.md`.**
- Capture any deviations or open questions in `JOURNAL.md` and get Brett’s approval before changing scope.

## Goals & Scope
- Provide a reproducible demo that provisions a Vitess keyspace (1 primary + 1 replica) on a kOps-managed AWS cluster and runs CH-benCHmark continuously.
- Export MySQL `performance_schema` digest metrics via a custom Vitess tablet image incorporating HubSpot’s `ps-collect-digest-query.sh` tooling.
- Ship minimal Prometheus/Grafana deployments plus curated dashboards, each exposed through AWS LoadBalancer Services (no ingress dependency).
- Deliver everything as raw Kubernetes manifests, scripts, and docs under `demos/vitess-chbench/` so users can run in generic clusters.

## Architectural Overview
1. **Namespace & Secrets**: All resources live in `vitess-demo`. Secrets use placeholder values so users can swap credentials safely.
2. **Vitess Operator Integration**: Users install upstream operator CRDs. Our `VitessCluster` manifest references a custom tablet image, default StorageClass PVCs, and exposes vtgate via ClusterIP + external LoadBalancer.
3. **Custom Tablet Image**: Derived from HubSpot’s operator image; bundles `ps-collect-digest-query.sh` and a small exporter so Prometheus can scrape digest metrics. Env vars control schema, intervals, and credentials pulled from Secrets.
4. **Monitoring Stack**: Standalone Prometheus + Grafana Deployments with PVCs. Prometheus scrapes vtgate, tablets, ps-collector, and the CH-benCHmark runner. Grafana includes demo dashboards auto-provisioned through ConfigMaps and is accessible through an ELB.
5. **Load Generation**: A long-running Deployment using PingCAP’s `go-tpc` image loops CH-benCHmark workloads. It waits for vtgate readiness, seeds schema/data if needed, and logs status for observability.
6. **Schema Initialization**: Provide both an automated Kubernetes Job and manual vtctl instructions. The Job runs after tablets are healthy; manual docs help troubleshoot.
7. **Helper Tooling**: `scripts/deploy.sh` orchestrates kubectl apply steps with `--dry-run` support. Additional scripts cover schema bootstrap, image builds, and readiness checks.

## Assumptions & Constraints
- Cluster already has: kubeconfig access, default StorageClass, AWS ELB support, Vitess operator CRDs installed, no ingress controller requirement.
- No Helm/Terraform. Only `kubectl`, shell scripts, and Docker/registry tooling.
- Grafana/Prometheus accessible via LoadBalancers; vtgate also exposed externally for workloads.
- Secrets are templates only; users fill values before running `kubectl apply`.

## Testing Expectations
- Every manifest/script addition must list kubectl dry-run or execution commands in `docs/testing.md` so Brett can reproduce in a sandbox.
- Use TDD mindset: document the failing check first (e.g., dry-run without namespace), then implement, then re-run to show success.
- Provide instructions for verifying metrics endpoints (`curl`, `kubectl port-forward`, Grafana login) and workload status (`kubectl logs chbench-runner`).

## Future Considerations (Out of Scope Now)
- Automated scaling / resource class definitions for LLM tooling.
- Alternative deployment methods (Helm, Terraform) or multi-shard Vitess topologies.
- Advanced alerting/recording rules for Prometheus.

Keep this design handy while implementing; the plan in `vitess-chbench-demo.md` references these sections explicitly.
