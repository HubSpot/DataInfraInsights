#!/bin/bash
# ABOUTME: Orchestrated deployment script for Vitess CH-benCHmark demo environment.
# ABOUTME: Applies manifests in correct order with dry-run support and health checks.

set -euo pipefail

# Configuration
NAMESPACE="vitess-demo"
DRY_RUN="false"
WAIT_TIMEOUT="300s"
SCRIPT_DIR="$(dirname "$0")"
DEMO_ROOT="$(dirname "$SCRIPT_DIR")"

function log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [deploy] $*" >&2
}

function usage() {
    echo "Usage: $0 [options]"
    echo ""
    echo "Options:"
    echo "  -h, --help      Show this help message"
    echo "  --dry-run       Show kubectl commands without executing them"
    echo "  --wait          Wait for resources to become ready (default: true)"
    echo "  --no-wait       Skip waiting for resource readiness"
    echo "  --timeout=TIME  Timeout for waiting (default: 300s)"
    echo ""
    echo "Environment variables:"
    echo "  NAMESPACE       Target namespace (default: vitess-demo)"
    echo ""
}

function validate_prerequisites() {
    log "Validating prerequisites"

    # Check kubectl
    if ! command -v kubectl >/dev/null 2>&1; then
        log "ERROR: kubectl not found in PATH"
        exit 1
    fi

    # Check cluster connectivity
    if ! kubectl cluster-info >/dev/null 2>&1; then
        log "ERROR: Cannot connect to Kubernetes cluster"
        exit 1
    fi

    log "Prerequisites validated"
}

function apply_manifest() {
    local manifest_path="$1"
    local description="${2:-$(basename "$manifest_path")}"

    log "Applying: $description"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "DRY RUN: kubectl apply -f $manifest_path"
    else
        kubectl apply -f "$manifest_path"
    fi
}

function apply_manifest_dir() {
    local dir_path="$1"
    local description="${2:-$(basename "$dir_path")}"

    if [[ ! -d "$dir_path" ]]; then
        log "WARNING: Directory $dir_path does not exist, skipping"
        return 0
    fi

    log "Applying directory: $description"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "DRY RUN: kubectl apply -f $dir_path/"
    else
        kubectl apply -f "$dir_path/"
    fi
}

function wait_for_rollout() {
    local resource_type="$1"
    local resource_name="$2"
    local namespace="${3:-$NAMESPACE}"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "DRY RUN: kubectl rollout status $resource_type/$resource_name -n $namespace --timeout=$WAIT_TIMEOUT"
        return 0
    fi

    log "Waiting for $resource_type/$resource_name to be ready"
    if ! kubectl rollout status "$resource_type/$resource_name" -n "$namespace" --timeout="$WAIT_TIMEOUT"; then
        log "WARNING: $resource_type/$resource_name did not become ready within $WAIT_TIMEOUT"
        return 1
    fi
}

function wait_for_vitess() {
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "DRY RUN: kubectl wait --for=condition=Ready pod -l planetscale.com/component=vttablet -n $NAMESPACE --timeout=$WAIT_TIMEOUT"
        return 0
    fi

    log "Waiting for Vitess tablets to be ready"
    if ! kubectl wait --for=condition=Ready pod -l planetscale.com/component=vttablet -n "$NAMESPACE" --timeout="$WAIT_TIMEOUT" 2>/dev/null; then
        log "WARNING: Vitess tablets did not become ready within $WAIT_TIMEOUT"
        log "Check tablet pods: kubectl get pods -l planetscale.com/component=vttablet -n $NAMESPACE"
        return 1
    fi
}

function deploy_phase_1_base() {
    log "=== Phase 1: Base Infrastructure ==="

    # Namespace first
    apply_manifest "$DEMO_ROOT/manifests/base/namespace.yaml" "namespace"

    # RBAC if it exists
    if [[ -f "$DEMO_ROOT/manifests/base/rbac.yaml" ]]; then
        apply_manifest "$DEMO_ROOT/manifests/base/rbac.yaml" "RBAC"
    fi

}

function deploy_phase_2_vitess() {
    log "=== Phase 2: Vitess Cluster ==="

    apply_manifest_dir "$DEMO_ROOT/manifests/vitess" "Vitess cluster"

    if [[ "$DRY_RUN" == "false" ]]; then
        # Wait for Vitess to come up
        sleep 10
        wait_for_vitess
    fi
}

function deploy_phase_3_monitoring() {
    log "=== Phase 3: Monitoring Stack ==="

    apply_manifest_dir "$DEMO_ROOT/manifests/monitoring" "monitoring"

    if [[ "$DRY_RUN" == "false" ]]; then
        # Wait for monitoring deployments
        sleep 5
        if kubectl get deployment prometheus -n "$NAMESPACE" >/dev/null 2>&1; then
            wait_for_rollout "deployment" "prometheus" "$NAMESPACE" || true
        fi
        if kubectl get deployment grafana -n "$NAMESPACE" >/dev/null 2>&1; then
            wait_for_rollout "deployment" "grafana" "$NAMESPACE" || true
        fi
    fi
}

function deploy_phase_4_workload() {
    log "=== Phase 4: Workload and Schema ==="

    # Schema initialization job first
    if [[ -f "$DEMO_ROOT/manifests/loadtest/schema-bootstrap-job.yaml" ]]; then
        apply_manifest "$DEMO_ROOT/manifests/loadtest/schema-bootstrap-job.yaml" "schema bootstrap job"

        if [[ "$DRY_RUN" == "false" ]]; then
            log "Waiting for schema bootstrap to complete"
            kubectl wait --for=condition=Complete job/schema-bootstrap -n "$NAMESPACE" --timeout="$WAIT_TIMEOUT" || true
        fi
    fi

    # Load test workload
    apply_manifest_dir "$DEMO_ROOT/manifests/loadtest" "load test workload"

    if [[ "$DRY_RUN" == "false" ]]; then
        # Wait for workload deployment
        sleep 5
        if kubectl get deployment chbench-runner -n "$NAMESPACE" >/dev/null 2>&1; then
            wait_for_rollout "deployment" "chbench-runner" "$NAMESPACE" || true
        fi
    fi
}

function show_status() {
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "DRY RUN: Deployment commands completed"
        return 0
    fi

    log "=== Deployment Status ==="

    echo ""
    echo "Namespace resources:"
    kubectl get all -n "$NAMESPACE" -o wide || true

    echo ""
    echo "Vitess-specific resources:"
    kubectl get vitesscluster -n "$NAMESPACE" || true
    kubectl get pods -l planetscale.com/component=vttablet -n "$NAMESPACE" || true

    echo ""
    echo "External access points:"
    kubectl get svc -n "$NAMESPACE" -o wide | grep LoadBalancer || echo "No LoadBalancer services found"

    echo ""
    log "Deployment completed! Check logs with:"
    echo "  kubectl logs -f deployment/chbench-runner -n $NAMESPACE"
    echo "  kubectl logs -f deployment/prometheus -n $NAMESPACE"
    echo "  kubectl logs -f deployment/grafana -n $NAMESPACE"
}

function main() {
    local WAIT_FOR_READY="true"

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                usage
                exit 0
                ;;
            --dry-run)
                DRY_RUN="true"
                shift
                ;;
            --wait)
                WAIT_FOR_READY="true"
                shift
                ;;
            --no-wait)
                WAIT_FOR_READY="false"
                shift
                ;;
            --timeout=*)
                WAIT_TIMEOUT="${1#*=}"
                shift
                ;;
            *)
                log "ERROR: Unknown option $1"
                usage
                exit 1
                ;;
        esac
    done

    log "Starting Vitess CH-benCHmark demo deployment"
    log "Configuration:"
    log "  Namespace: $NAMESPACE"
    log "  Dry run: $DRY_RUN"
    log "  Wait for ready: $WAIT_FOR_READY"
    log "  Timeout: $WAIT_TIMEOUT"

    # Validate before starting
    if [[ "$DRY_RUN" == "false" ]]; then
        validate_prerequisites
    fi

    # Deploy in phases
    deploy_phase_1_base
    deploy_phase_2_vitess
    deploy_phase_3_monitoring
    deploy_phase_4_workload

    # Show final status
    show_status

    log "Deployment script completed successfully!"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
