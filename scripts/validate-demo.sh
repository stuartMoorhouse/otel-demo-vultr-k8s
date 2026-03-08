#!/bin/bash
set -euo pipefail

# Post-deploy validation for OTel demo on Vultr VKE

NAMESPACE="otel-demo"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_JSON="${SCRIPT_DIR}/../shared/env.json"
LB_TIMEOUT=300  # 5 minutes
LB_INTERVAL=10
PASS_COUNT=0
FAIL_COUNT=0

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    printf "${GREEN}PASS${NC} %s\n" "$1"
}

fail() {
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf "${RED}FAIL${NC} %s\n" "$1"
}

info() {
    printf "${YELLOW}INFO${NC} %s\n" "$1"
}

# ---------- 1. VKE cluster with 2 healthy nodes ----------
check_nodes() {
    info "Checking VKE cluster nodes..."
    local node_output
    node_output=$(kubectl get nodes --no-headers 2>&1) || { fail "Cannot reach cluster: ${node_output}"; return; }

    local total ready
    total=$(echo "$node_output" | wc -l | tr -d ' ')
    ready=$(echo "$node_output" | grep -c ' Ready' || true)

    if [[ "$ready" -ge 2 ]]; then
        pass "VKE cluster has ${ready}/${total} nodes Ready"
    else
        fail "Only ${ready}/${total} nodes Ready (expected >= 2)"
    fi
}

# ---------- 2. All pods Running/Ready ----------
check_pods() {
    info "Checking pods in namespace ${NAMESPACE}..."
    local pod_output
    pod_output=$(kubectl get pods -n "$NAMESPACE" --no-headers 2>&1) || { fail "Cannot list pods: ${pod_output}"; return; }

    if [[ -z "$pod_output" ]]; then
        fail "No pods found in namespace ${NAMESPACE}"
        return
    fi

    local bad_pods
    bad_pods=$(echo "$pod_output" | grep -vE 'Running|Completed' || true)

    if [[ -n "$bad_pods" ]]; then
        fail "Unhealthy pods detected:"
        echo "$bad_pods"
    else
        local count
        count=$(echo "$pod_output" | grep -c 'Running' || true)
        pass "All ${count} pods are Running in ${NAMESPACE}"
    fi
}

# ---------- 3-6. Service URLs via LoadBalancer ----------
get_lb_ip() {
    local ip=""
    local elapsed=0

    info "Waiting for LoadBalancer IP (timeout ${LB_TIMEOUT}s)..."
    while [[ $elapsed -lt $LB_TIMEOUT ]]; do
        ip=$(kubectl get svc -n "$NAMESPACE" \
            -l app.kubernetes.io/component=frontendProxy \
            -o jsonpath='{.items[0].status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)

        if [[ -n "$ip" ]]; then
            echo "$ip"
            return 0
        fi
        sleep "$LB_INTERVAL"
        elapsed=$((elapsed + LB_INTERVAL))
    done
    return 1
}

check_url() {
    local label="$1"
    local url="$2"
    local http_code
    http_code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url" 2>/dev/null || echo "000")

    if [[ "$http_code" -ge 200 && "$http_code" -lt 400 ]]; then
        pass "${label} reachable at ${url} (HTTP ${http_code})"
    else
        fail "${label} unreachable at ${url} (HTTP ${http_code})"
    fi
}

check_services() {
    local ip
    ip=$(get_lb_ip) || { fail "LoadBalancer IP not assigned within ${LB_TIMEOUT}s"; return; }

    FRONTEND_URL="http://${ip}:8080/"
    JAEGER_URL="http://${ip}:8080/jaeger/ui/"
    GRAFANA_URL="http://${ip}:8080/grafana/"

    # 3. Frontend
    check_url "Frontend" "$FRONTEND_URL"

    # 4. Jaeger
    check_url "Jaeger UI" "$JAEGER_URL"

    # 5. Grafana
    check_url "Grafana" "$GRAFANA_URL"
}

# ---------- 7. Load generator running ----------
check_loadgenerator() {
    info "Checking load generator pod..."
    local lg_status
    lg_status=$(kubectl get pods -n "$NAMESPACE" --no-headers \
        -l app.kubernetes.io/component=loadgenerator 2>/dev/null | head -1 || true)

    if echo "$lg_status" | grep -q 'Running'; then
        pass "Load generator is Running"
    else
        fail "Load generator is not Running: ${lg_status}"
    fi
}

# ---------- 8. Kubeconfig context ----------
check_kubeconfig() {
    info "Checking kubeconfig context..."
    local ctx
    ctx=$(kubectl config current-context 2>&1) || { fail "No current kubeconfig context: ${ctx}"; return; }

    if [[ -n "$ctx" ]]; then
        pass "Kubeconfig context is set: ${ctx}"
    else
        fail "No kubeconfig context set"
    fi
}

# ---------- Update env.json ----------
update_env_json() {
    if [[ -f "$ENV_JSON" ]] && command -v python3 &>/dev/null; then
        python3 - "$ENV_JSON" "${FRONTEND_URL:-}" "${JAEGER_URL:-}" "${GRAFANA_URL:-}" <<'PYEOF'
import json, sys
path, frontend, jaeger, grafana = sys.argv[1:5]
with open(path) as f:
    data = json.load(f)
data["frontend_url"] = frontend
data["jaeger_url"] = jaeger
data["grafana_url"] = grafana
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PYEOF
        info "Updated ${ENV_JSON}"
    fi
}

# ---------- Main ----------
echo "========================================"
echo " OTel Demo Validation"
echo "========================================"
echo ""

check_nodes
check_pods
check_services
check_loadgenerator
check_kubeconfig
update_env_json

echo ""
echo "========================================"
printf "Results: ${GREEN}%d PASS${NC}, ${RED}%d FAIL${NC}\n" "$PASS_COUNT" "$FAIL_COUNT"
echo "========================================"

if [[ "$FAIL_COUNT" -gt 0 ]]; then
    exit 1
fi
exit 0
