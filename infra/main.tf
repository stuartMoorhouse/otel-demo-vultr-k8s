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
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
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

locals {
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

# ---------- Wait for cluster API ----------
# VKE reports "created" before the API endpoint accepts connections.
# Poll until the API responds before proceeding.

resource "null_resource" "wait_for_api" {
  depends_on = [vultr_kubernetes.cluster]

  triggers = {
    cluster_id = vultr_kubernetes.cluster.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      echo "Waiting for VKE API to become reachable..."
      for i in $(seq 1 60); do
        if curl -sk --max-time 5 "${local.kube_host}/version" &>/dev/null; then
          echo "VKE API is ready."
          exit 0
        fi
        echo "  Attempt $i/60 — not ready yet..."
        sleep 10
      done
      echo "ERROR: VKE API did not become reachable within 10 minutes."
      exit 1
    EOT
  }
}

# ---------- Kubeconfig merge ----------

resource "local_file" "vke_kubeconfig" {
  content         = local.kubeconfig_raw
  filename        = "${path.module}/.vke-kubeconfig"
  file_permission = "0600"
}

resource "null_resource" "kubeconfig_merge" {
  depends_on = [local_file.vke_kubeconfig, null_resource.wait_for_api]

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

      # Merge kubeconfigs (VKE first so its "admin" user creds take priority)
      KUBECONFIG="$TEMP_FILE:$KUBECONFIG_FILE" kubectl config view --flatten > "$KUBECONFIG_DIR/config.merged"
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

  depends_on = [null_resource.wait_for_api]
}
