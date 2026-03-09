output "cluster_id" {
  description = "VKE cluster ID"
  value       = vultr_kubernetes.cluster.id
}

output "cluster_endpoint" {
  description = "VKE cluster API endpoint"
  value       = local.kube_host
  sensitive   = true
}

output "access_note" {
  description = "How to access the OTel demo UIs"
  value       = "Run: ./scripts/get-urls.sh (starts port-forward and prints localhost URLs)"
}
