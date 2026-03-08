output "cluster_id" {
  description = "VKE cluster ID"
  value       = vultr_kubernetes.cluster.id
}

output "cluster_endpoint" {
  description = "VKE cluster API endpoint"
  value       = local.kube_host
  sensitive   = true
}

output "frontend_proxy_note" {
  description = "How to get the frontend-proxy LoadBalancer IP"
  value       = "Run: kubectl -n otel-demo get svc otel-demo-frontendproxy -o jsonpath='{.status.loadBalancer.ingress[0].ip}' then open http://<IP>:8080"
}

output "my_ip" {
  description = "Detected public IP used for LoadBalancer source range restriction"
  value       = local.my_ip
}
