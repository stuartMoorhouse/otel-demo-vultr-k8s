# OTel Demo Configuration

## helm-values.yaml

Helm values override for the `open-telemetry/opentelemetry-demo` chart.

Overrides applied:

- Sets the `frontendProxy` service to type `LoadBalancer` on port 8080 (the chart default).
- Restricts access via `loadBalancerSourceRanges` to the deployer's IP.

All other chart defaults are left intact.

### Terraform integration

The file contains `${my_ip}`, a Terraform `templatefile()` variable. In the `helm_release` resource, reference it as:

```hcl
values = [templatefile("../config/helm-values.yaml", {
  my_ip = trimspace(data.http.my_ip.response_body)
})]
```

Terraform substitutes `${my_ip}` with the detected public IP at plan/apply time.
