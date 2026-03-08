terraform {
  required_version = ">= 1.5"
  required_providers {
    vultr = {
      source  = "vultr/vultr"
      version = "~> 2.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.0"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

provider "vultr" {
  # API key sourced from VULTR_API_KEY environment variable
}

provider "helm" {
  kubernetes {
    host                   = local.kube_host
    client_certificate     = local.kube_client_cert
    client_key             = local.kube_client_key
    cluster_ca_certificate = local.kube_ca_cert
  }
}

provider "kubernetes" {
  host                   = local.kube_host
  client_certificate     = local.kube_client_cert
  client_key             = local.kube_client_key
  cluster_ca_certificate = local.kube_ca_cert
}

# ---------- IP detection ----------

data "http" "my_ip" {
  url = "https://checkip.amazonaws.com"
}

locals {
  my_ip = "${trimspace(data.http.my_ip.response_body)}/32"

  # Decode VKE kubeconfig (Vultr returns it base64-encoded)
  kubeconfig_raw  = base64decode(vultr_kubernetes.cluster.kube_config)
  kubeconfig_yaml = yamldecode(local.kubeconfig_raw)

  kube_host        = local.kubeconfig_yaml["clusters"][0]["cluster"]["server"]
  kube_ca_cert     = base64decode(local.kubeconfig_yaml["clusters"][0]["cluster"]["certificate-authority-data"])
  kube_client_cert = base64decode(local.kubeconfig_yaml["users"][0]["user"]["client-certificate-data"])
  kube_client_key  = base64decode(local.kubeconfig_yaml["users"][0]["user"]["client-key-data"])
}

# ---------- VKE cluster ----------

resource "vultr_kubernetes" "cluster" {
  region  = var.region
  label   = var.prefix
  version = var.k8s_version

  node_pools {
    node_quantity = var.node_count
    plan          = var.node_plan
    label         = "${var.prefix}-pool"
    auto_scaler   = true
    min_nodes     = 1
    max_nodes     = 3
  }
}

# ---------- Kubeconfig merge ----------

resource "local_file" "vke_kubeconfig" {
  content         = local.kubeconfig_raw
  filename        = "${path.module}/.vke-kubeconfig"
  file_permission = "0600"
}

resource "null_resource" "kubeconfig_merge" {
  depends_on = [local_file.vke_kubeconfig]

  triggers = {
    cluster_id = vultr_kubernetes.cluster.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail

      KUBECONFIG_DIR="$HOME/.kube"
      KUBECONFIG_FILE="$KUBECONFIG_DIR/config"
      TEMP_FILE="${local_file.vke_kubeconfig.filename}"

      mkdir -p "$KUBECONFIG_DIR"

      # Backup existing kubeconfig if it exists
      if [ -f "$KUBECONFIG_FILE" ]; then
        cp "$KUBECONFIG_FILE" "$KUBECONFIG_FILE.bak"
      fi

      # Merge kubeconfigs
      KUBECONFIG="$KUBECONFIG_FILE:$TEMP_FILE" kubectl config view --flatten > "$KUBECONFIG_DIR/config.merged"
      mv "$KUBECONFIG_DIR/config.merged" "$KUBECONFIG_FILE"
      chmod 600 "$KUBECONFIG_FILE"

      # Set context to VKE cluster
      CONTEXT=$(kubectl config get-contexts -o name | grep "${var.prefix}" | head -1)
      if [ -n "$CONTEXT" ]; then
        kubectl config use-context "$CONTEXT"
      fi
    EOT
  }
}

# ---------- Helm: OpenTelemetry Demo ----------

resource "helm_release" "otel_demo" {
  name             = "otel-demo"
  repository       = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart            = "opentelemetry-demo"
  namespace        = "otel-demo"
  create_namespace = true
  wait             = true
  timeout          = 600

  values = [
    file("${path.module}/../config/helm-values.yaml")
  ]

  depends_on = [vultr_kubernetes.cluster]
}

# ---------- IP-restrict the LoadBalancer ----------
# The OTel demo chart doesn't template loadBalancerSourceRanges,
# so we patch the service after Helm deploys it.

resource "null_resource" "lb_ip_restrict" {
  depends_on = [helm_release.otel_demo, null_resource.kubeconfig_merge]

  triggers = {
    my_ip = local.my_ip
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      kubectl patch svc otel-demo-frontendproxy -n otel-demo \
        --type merge \
        -p '{"spec":{"loadBalancerSourceRanges":["${local.my_ip}"]}}'
    EOT
  }
}
