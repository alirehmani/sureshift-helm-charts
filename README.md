# SureShift Sentinel Helm chart

This repository distributes deployment manifests for controlled Kubernetes evaluation. The API and console images require private registry access. No AWS credentials or Kubernetes configuration belong in this repository or its Actions settings.

## Install from a checkout

Use chart 1.6.0-uat.2 with a matching release bundle. The API image must support the prepare-collector command. Older builds cannot start this chart's agent.

1. Use Helm 3.19.4 and Kubernetes 1.29+ with Linux nodes. Confirm permissions for cluster-wide discovery, EndpointSlice lookup, NetworkPolicies and a read-only host mount of /var/log/pods.
2. Prepare the sentinel namespace and a registry pull Secret there. Ensure nodes can pull both private images and the pinned upstream NATS and OpenTelemetry images. Restricted clusters can override broker.image and collector.image with digest-pinned mirrors. Renew expiring pull credentials separately.
3. Choose a ReadWriteMany storage class with file locking for collector.queueStorageClass. The ledger and broker need ReadWriteOnce storage. Override storage.ledgerClass and storage.brokerClass if needed. Check sizes and retention before installation.
4. Keep the release values file outside the checkout. Set VALUES to its absolute path. It must supply images.api and images.ui as repository@sha256 digests. Set consoleArchitecture for single-architecture images. Both the console and node agent require the API image. Use multi-architecture builds for mixed node pools.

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

Open http://127.0.0.1:3000 on the jumpbox or use SSH local forwarding. The evaluation console grants local administrator access. Restrict port-forward permissions and keep it off public ingress. Review the current context before upgrading. Supply all overrides again on every upgrade.

The chart installs a console Deployment, a NATS JetStream Deployment, an OpenTelemetry DaemonSet, storage, RBAC, network policies and generated TLS material. The agent init container writes runtime configuration into a pod-local memory volume. The collector mounts it read-only. No existing telemetry stack is required for node log collection. CPU and memory depend on the Kubernetes Metrics API. Traces require a producer. Scope is limited to eligible nodes and workloads.

## Optional Helm repository

In GitHub Pages settings choose GitHub Actions as the source. Each push to main validates and packages the chart, then publishes the current package and index to Pages if validation succeeds. Pull requests, tags and other branches do not trigger this workflow. Manual dispatch is disabled. No AWS access or Git tags are needed. The site serves one version at a time. Archive previous packages privately for rollback and bump Chart.yaml before each release.

```bash
helm repo add sureshift "${PAGES_URL:?published Pages base URL}"
helm repo update sureshift
helm search repo sureshift/sentinel --devel
```

Replace ./charts/sentinel in the installation command with sureshift/sentinel --version 1.6.0-uat.2. Keep the same private overrides. Never publish release values, rendered manifests, certificates or credentials. Review every public change before pushing. Workflow checks occur after upload.
