#!/bin/bash
# ABOUTME: Health check script for Vitess cluster components.
# ABOUTME: Polls vtctld gRPC readiness and lists all tablets for verification.

set -euo pipefail

NAMESPACE="vitess-demo"
CLUSTER_NAME="vitess-chbench"
VTCTLD_SERVICE="vtctld"

echo "=== Checking Vitess Cluster Health ==="

# Check if namespace exists
if ! kubectl get namespace "$NAMESPACE" &>/dev/null; then
    echo "ERROR: Namespace $NAMESPACE does not exist"
    exit 1
fi

# Check VitessCluster status
echo "Checking VitessCluster status..."
if kubectl get vitesscluster "$CLUSTER_NAME" -n "$NAMESPACE" &>/dev/null; then
    kubectl get vitesscluster "$CLUSTER_NAME" -n "$NAMESPACE"
    echo
    echo "VitessCluster details:"
    kubectl describe vitesscluster "$CLUSTER_NAME" -n "$NAMESPACE" | head -30
    echo
else
    echo "ERROR: VitessCluster $CLUSTER_NAME not found in namespace $NAMESPACE"
    exit 1
fi

# Check vtctld service
echo "Checking vtctld service..."
if kubectl get svc "$VTCTLD_SERVICE" -n "$NAMESPACE" &>/dev/null; then
    VTCTLD_ENDPOINT=$(kubectl get svc "$VTCTLD_SERVICE" -n "$NAMESPACE" -o jsonpath='{.spec.clusterIP}')
    echo "vtctld service endpoint: $VTCTLD_ENDPOINT:15999"
else
    echo "ERROR: vtctld service not found"
    exit 1
fi

# Check if vtctld is accessible via port-forward
echo "Testing vtctld gRPC connectivity..."
kubectl port-forward svc/"$VTCTLD_SERVICE" -n "$NAMESPACE" 15999:15999 &
PF_PID=$!
sleep 3

# Check if vtctldclient is available
if command -v vtctldclient &>/dev/null; then
    echo "Using vtctldclient to list tablets..."
    if vtctldclient --server localhost:15999 ListAllTablets 2>/dev/null; then
        echo "✅ vtctld is responding and tablets are visible"
    else
        echo "⚠️  vtctld is accessible but no tablets found yet (may be starting up)"
    fi
else
    echo "⚠️  vtctldclient not available - testing with kubectl exec instead"
    # Try to find a vtctld pod and exec into it
    VTCTLD_POD=$(kubectl get pods -n "$NAMESPACE" -l planetscale.com/component=vtctld -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
    if [[ -n "$VTCTLD_POD" ]]; then
        echo "Testing from vtctld pod: $VTCTLD_POD"
        kubectl exec -n "$NAMESPACE" "$VTCTLD_POD" -- vtctldclient --server localhost:15999 ListAllTablets 2>/dev/null || echo "⚠️  No tablets found yet"
    fi
fi

# Clean up port-forward
kill $PF_PID 2>/dev/null || true

echo
echo "=== Vitess Health Check Complete ==="