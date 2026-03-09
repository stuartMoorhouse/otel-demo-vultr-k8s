#!/bin/bash
set -euo pipefail

# Start port-forward and display OTel demo service URLs

NAMESPACE="otel-demo"
PORT=8080

# Check if port-forward is already running
if lsof -i ":${PORT}" &>/dev/null; then
    echo "Port ${PORT} is already in use (port-forward may already be running)."
    echo ""
    echo "Service URLs:"
    echo "  Frontend:   http://localhost:${PORT}/"
    echo "  Jaeger UI:  http://localhost:${PORT}/jaeger/ui/"
    echo "  Grafana:    http://localhost:${PORT}/grafana/"
    echo "  Load Gen:   http://localhost:${PORT}/loadgen/"
    exit 0
fi

echo "Starting port-forward to frontend-proxy on port ${PORT}..."
echo "Press Ctrl+C to stop."
echo ""
echo "Service URLs:"
echo "  Frontend:   http://localhost:${PORT}/"
echo "  Jaeger UI:  http://localhost:${PORT}/jaeger/ui/"
echo "  Grafana:    http://localhost:${PORT}/grafana/"
echo "  Load Gen:   http://localhost:${PORT}/loadgen/"
echo ""

kubectl port-forward -n "$NAMESPACE" svc/frontend-proxy "${PORT}:8080"
