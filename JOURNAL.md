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
- Plan to build/publish custom Vitess tablet image embedding `ps-collect-digest-query.sh` sidecar logic.
- Implementation note: Brett wants explicit sandbox-friendly test instructions provided alongside features.
- Wrote end-to-end implementation plan (`docs/plans/vitess-chbench-demo.md`) covering files, tests, and workflow.
- Captured full architecture in `docs/plans/DESIGN-chbench.md`; implementors must read it before the plan.

### TODO
- Capture requirements for Vitess + CH-benCHmark demo environment (manifests, jobs, ps-export technique).
- Inspect Vitess operator in `linked_repos` to understand needed image changes for performance schema export.
- Verify if upstream `go-tpc` image supports CH-benCHmark loop; fallback to custom image if not.
- Draft minimal Prometheus/Grafana manifests tailored for this demo.
- Confirm integration point for `ps-collect-digest-query.sh` sidecar (likely alongside Vitess metrics exporter).
