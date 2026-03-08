variable "region" {
  description = "Vultr region"
  type        = string
  default     = "ewr"
}

variable "prefix" {
  description = "Resource name prefix"
  type        = string
  default     = "otel-demo"
}

variable "node_plan" {
  description = "VKE node plan"
  type        = string
  default     = "vc2-4c-8gb"
}

variable "node_count" {
  description = "Number of VKE nodes"
  type        = number
  default     = 2
}

variable "k8s_version" {
  description = "VKE Kubernetes version (check: curl -H 'Authorization: Bearer $VULTR_API_KEY' https://api.vultr.com/v2/kubernetes/versions)"
  type        = string
  default     = "v1.32.9+3"
}
