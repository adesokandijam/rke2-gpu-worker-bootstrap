# RKE2 GPU worker bootstrap

Join a fresh Ubuntu 24.04 amd64 GPU VM to an existing RKE2 cluster via Tailscale. Assumes a working NVIDIA driver, a reachable control plane, and an existing NVIDIA GPU Operator configured for host-installed drivers and toolkit. The manual procedure was verified with an A100 80 GB, driver 570.195.03 and RKE2 v1.36.6+rke2r1; the automated script has not been integration tested.

## Usage

On the control plane, retrieve the agent token privately (`sudo cat /var/lib/rancher/rke2/server/agent-token`). If reusing a node name, delete the old node only after confirming its VM is gone. Remove its stale Tailscale device if needed.

On the fresh GPU VM:

```sh
git clone https://github.com/adesokandijam/rke2-gpu-worker-bootstrap.git
cd rke2-gpu-worker-bootstrap
sudo env RKE2_SERVER=https://CONTROL_PLANE_IP:9345 RKE2_VERSION=v1.36.6+rke2r1 NODE_NAME=gpu-worker-01 bash bootstrap.sh
```

Replace the IP and version with your own. Authenticate Tailscale when prompted and enter the agent token privately. The script downloads upstream installers; review them before running. It refuses to overwrite existing RKE2 configuration; it is not a full reconciliation or upgrade tool. Ensure Tailscale ACLs and CNI networking permit cluster traffic in both directions. Do not expose cluster ports publicly.

## Validate from an authenticated kubectl terminal

```sh
kubectl get nodes -o wide
kubectl get pods -n gpu-operator -o wide
kubectl get node gpu-worker-01 -o jsonpath='{.status.allocatable.nvidia\.com/gpu}{"\n"}'
kubectl apply -f gpu-test.yaml
kubectl logs -f gpu-test
kubectl delete pod gpu-test
```

Adjust the node selector and CUDA image to match your environment. If runtime discovery fails, inspect the generated containerd config and `journalctl -u rke2-agent`; do not edit the generated config directly. The quoted runtime key may appear as `runtimes.'nvidia'`.
