#!/bin/bash
set -euo pipefail

# Reset OTel demo: uninstall Helm release, wait for cleanup, re-deploy via Terraform

NAMESPACE="otel-demo"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="${SCRIPT_DIR}/../infra"

echo "Uninstalling Helm release otel-demo..."
helm uninstall otel-demo -n "$NAMESPACE" 2>/dev/null || echo "Helm release not found, continuing."

echo "Waiting for pods to terminate in ${NAMESPACE}..."
timeout=120
elapsed=0
while [[ $elapsed -lt $timeout ]]; do
    remaining=$(kubectl get pods -n "$NAMESPACE" --no-headers 2>/dev/null | wc -l | tr -d ' ')
    if [[ "$remaining" -eq 0 ]]; then
        echo "All pods terminated."
        break
    fi
    echo "  ${remaining} pods still terminating..."
    sleep 5
    elapsed=$((elapsed + 5))
done

if [[ $elapsed -ge $timeout ]]; then
    echo "WARNING: Some pods did not terminate within ${timeout}s. Proceeding anyway."
fi

echo ""
echo "Re-deploying via Terraform..."
(cd "$INFRA_DIR" && terraform apply -auto-approve -target=helm_release.otel_demo)

echo ""
echo "Running validation..."
"${SCRIPT_DIR}/validate-demo.sh"
