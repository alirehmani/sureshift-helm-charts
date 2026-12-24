# SureShift Sentinel Helm chart

This repository distributes deployment manifests for controlled Kubernetes evaluation. The API and console images require private registry access. No AWS credentials or Kubernetes configuration belong in this repository or its Actions settings.

## Install from a checkout

Use chart 1.6.0-uat.6 with a matching release bundle. The images must support authenticated access and the API image must support the prepare-collector command. Select both image digests from the same build.

1. Use Helm 3.19.4 and Kubernetes 1.29+ with Linux nodes. Confirm permissions for cluster-wide discovery, EndpointSlice lookup, NetworkPolicies and a read-only host mount of /var/log/pods.
2. Prepare the sentinel namespace and a registry pull Secret there. Ensure nodes can pull both private images and the pinned upstream NATS and OpenTelemetry images. Restricted clusters can override broker.image and collector.image with digest-pinned mirrors. Renew expiring pull credentials separately.
3. Choose a ReadWriteMany storage class with file locking for collector.queueStorageClass. The ledger and broker need ReadWriteOnce storage. Override storage.ledgerClass and storage.brokerClass if needed. Check sizes and retention before installation.
4. Keep the release values file outside the checkout. Set VALUES to its absolute path. It must supply images.api and images.ui as repository@sha256 digests. Set consoleArchitecture for single-architecture images. Both the console and node agent require the API image. Use multi-architecture builds for mixed node pools.
5. For integration, provision an administrator Secret in the release namespace with your private administration tool. Set `auth.local.existingSecret` in the private values file. The default key `password-hash` contains a password verifier. Keep the password and verifier out of Helm values, logs and source control. Preserve this Secret across upgrades. For an existing production OIDC release, retain the identity settings and leave the local Secret reference empty.

When upgrading an older integration deployment, configure the Secret before rollout. Sign in as `admin` at the exact configured origin (default `http://127.0.0.1:3000`). The chart mounts the verifier in the API container only. Restart the console Deployment after an intentional password rotation.

From the checkout root on the jumpbox, with the intended context selected, run

```bash
set -euo pipefail
kubectl config current-context
: "${VALUES:?private release values path}" "${CLUSTER_ID:?stable cluster ID}"
: "${QUEUE_CLASS:?shared storage class}" "${PULL_SECRET:?existing registry secret name}"
helm upgrade --install sentinel ./charts/sentinel -n sentinel --reset-values \
  -f "$VALUES" --set-string "clusterID=$CLUSTER_ID" \
  --set-string "collector.queueStorageClass=$QUEUE_CLASS" \
  --set-string "imagePullSecrets[0]=$PULL_SECRET" --wait --timeout 10m
kubectl -n sentinel port-forward --address 127.0.0.1 deployment/sentinel-sre 3000:3000
```

Open http://127.0.0.1:3000 on the jumpbox or use SSH local forwarding. Restrict port-forward permissions and keep it off public ingress. Review the current context before upgrading. Supply all overrides again on every upgrade.

The chart installs a console Deployment, a NATS JetStream Deployment, an OpenTelemetry DaemonSet, storage, RBAC, network policies and generated TLS material. The agent init container writes runtime configuration into a pod-local memory volume. The collector mounts it read-only. No existing telemetry stack is required for node log collection. CPU and memory depend on the Kubernetes Metrics API. Traces require a producer. Scope is limited to eligible nodes and workloads.

## Optional Helm repository

In GitHub Pages settings choose GitHub Actions as the source. Each push to main validates and packages the chart, then publishes the current package and index to Pages if validation succeeds. Pull requests, tags and other branches do not trigger this workflow. Manual dispatch is disabled. No AWS access or Git tags are needed. The site serves one version at a time. Archive previous packages privately for rollback and bump Chart.yaml before each release.

```bash
helm repo add sureshift "${PAGES_URL:?published Pages base URL}"
helm repo update sureshift
helm search repo sureshift/sentinel --devel
```

Replace ./charts/sentinel in the installation command with sureshift/sentinel --version 1.6.0-uat.6. Keep the same private overrides. Never publish release values, rendered manifests, certificates or credentials. Review every public change before pushing. Workflow checks occur after upload.

## Authenticated live profile

Use matching API and UI images with authenticated live support. For the production profile, pass a separate private values file on every install and upgrade. Configure TLS termination at a trusted ingress, route all paths to the console Service on port 3000 and preserve the Host header. Allow network traffic to the configured issuer and its token and signing key endpoints. Register the browser callback at the exact origin plus /auth/callback. Pre-create a namespaced Secret with key client-secret. Map exact group claims to viewer, responder or administrator. Unmapped users have no access. Review access to the installation as a whole before granting any group.

```yaml
mode: production
auth:
  mode: oidc
identity:
  origin: https://console.example.org
  issuer: https://login.example.org
  clientID: example-client
  existingSecret: sentinel-oidc
  groups:
    example-readers: viewer
    example-responders: responder
    example-admins: administrator
network:
  ingressNamespace: gateway
  ingressLabels: {app: gateway}
  issuerCIDRs: ["192.0.2.10/32"]
```

All example values must be replaced. Do not expose the integration profile. Changes to identity and networking require a rollout. The integration profile remains the default for private, loopback-only evaluation. No ingress resource is created.

For approved targets the optional protocol is tcp, http, redis, postgres, mysql or kafka. HTTP requires an explicit safe health path. Only configure a target after confirming that protocol checks from the console are authorized. Keep private values outside this repository.

## Diagnostics and telemetry sources

The default `diagnostics.logs: true` permits the live profile to read bounded current and previous pod logs using scoped Kubernetes RBAC. No extra monitoring stack is needed. Existing collector/JetStream settings are unchanged. Sentinel discovers known telemetry components based on workload and endpoint evidence; source discovery does not authorize traffic.

Optional `diagnostics.sources` entries authorize a specific discovered Service, IPv4 ClusterIP and TCP service port. The operator verifies the service address and label names once per telemetry backend, not once per application. Example (replace all example values with your own):

```yaml
diagnostics:
  logs: true
  sources:
    - kind: loki
      namespace: observability
      service: logs
      ip: 10.2.1.3
      port: 3100
      uidLabel: pod_uid
      namespaceLabel: namespace
      containerLabel: container
      attemptLabel: restart_count
    - kind: prometheus-compatible
      namespace: observability
      service: metrics
      ip: 10.2.1.4
      port: 9090
      uidLabel: uid
      namespaceLabel: namespace
      containerLabel: container
```

These are illustrative ports and labels, not assumed defaults. Only ready EndpointSlice targets of the discovered provider qualify. Optional `tlsName` enables verified HTTPS via the approved IP; plain HTTP is suitable only for trusted internal query endpoints. Tenant/authenticated endpoints require a future credential adapter. NetworkPolicy behavior for Service-IP traffic is implementation-dependent; if connectivity cannot be established from Sentinel, report source unavailable/unknown and retain native collection. Keep `sources: []` for zero-configuration installation. OpenTelemetry Collector and Alloy are forwarders; integrations can continue exporting via the existing supported OTLP ingress. Discovery never silently modifies another collector or scraper configuration.
