#!/bin/bash
set -euo pipefail

# Full teardown: destroy infrastructure and clean up kubeconfig

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="${SCRIPT_DIR}/../infra"

# Capture the current VKE context name before destroying
VKE_CONTEXT=$(kubectl config current-context 2>/dev/null || true)

echo "Running terraform destroy (requires confirmation)..."
(cd "$INFRA_DIR" && terraform destroy)

# Remove VKE context from kubeconfig if we captured one
if [[ -n "$VKE_CONTEXT" ]]; then
    echo ""
    echo "Removing kubeconfig context: ${VKE_CONTEXT}"
    kubectl config delete-context "$VKE_CONTEXT" 2>/dev/null || true
    kubectl config delete-cluster "$VKE_CONTEXT" 2>/dev/null || true
    kubectl config delete-user "$VKE_CONTEXT" 2>/dev/null || true
    echo "Kubeconfig cleaned up."
else
    echo "No VKE context found to remove."
fi

echo ""
echo "Teardown complete."
