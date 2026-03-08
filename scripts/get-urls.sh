#!/bin/bash
set -euo pipefail

# Display OTel demo service URLs

NAMESPACE="otel-demo"

ip=$(kubectl get svc -n "$NAMESPACE" \
    -l app.kubernetes.io/component=frontendProxy \
    -o jsonpath='{.items[0].status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)

if [[ -z "$ip" ]]; then
    echo "LoadBalancer IP: pending"
    echo ""
    echo "The frontend-proxy service does not yet have an external IP."
    echo "Run again in a few moments."
    exit 0
fi

echo "LoadBalancer IP: ${ip}"
echo ""
echo "Service URLs:"
echo "  Frontend:   http://${ip}:8080/"
echo "  Jaeger UI:  http://${ip}:8080/jaeger/ui/"
echo "  Grafana:    http://${ip}:8080/grafana/"
echo "  Load Gen:   http://${ip}:8080/loadgen/"
