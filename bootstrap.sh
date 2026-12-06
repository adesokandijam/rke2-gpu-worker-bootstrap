#!/usr/bin/env bash
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run with sudo bash bootstrap.sh'; exit 1; }
: "${RKE2_SERVER:?Set RKE2_SERVER to https://<control-plane-IP>:9345}"
: "${RKE2_VERSION:?Set RKE2_VERSION to match the server}"
: "${NODE_NAME:?Set NODE_NAME to a unique Kubernetes node name}"
[[ $RKE2_SERVER =~ ^https://[a-zA-Z0-9.-]+:9345$ && $NODE_NAME =~ ^[a-z0-9][a-z0-9.-]*$ && $RKE2_VERSION =~ ^v[0-9]+\.[0-9]+\.[0-9]+\+rke2r[0-9]+$ ]] || { echo 'Invalid input'; exit 1; }
. /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 24.04 && $(uname -m) == x86_64 ]] || { echo 'Expected Ubuntu 24.04 amd64'; exit 1; }
if [[ -e /etc/rancher/rke2/config.yaml ]] || systemctl is-active --quiet rke2-server; then
  echo 'Existing RKE2 configuration or server detected; refusing to overwrite.'; exit 1
fi
command -v nvidia-smi >/dev/null && nvidia-smi || { echo 'Install a working NVIDIA driver first'; exit 1; }
apt-get update
apt-get install -y curl gpg ca-certificates netcat-openbsd
if ! command -v tailscale >/dev/null; then curl -fsSL https://tailscale.com/install.sh | sh; fi
systemctl enable --now tailscaled
tailscale up --hostname="$NODE_NAME"
NODE_IP=$(tailscale ip -4 | head -n1)
[[ $NODE_IP =~ ^[0-9.]+$ ]] || exit 1
host=${RKE2_SERVER#https://}; host=${host%:9345}
nc -z -w 10 "$host" 9345
nc -z -w 10 "$host" 6443
if ! command -v nvidia-container-runtime >/dev/null; then
  curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | gpg --batch --yes --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
  curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' > /etc/apt/sources.list.d/nvidia-container-toolkit.list
  apt-get update
  apt-get install -y nvidia-container-toolkit
fi
curl -sfL https://get.rke2.io | env INSTALL_RKE2_TYPE=agent INSTALL_RKE2_VERSION="$RKE2_VERSION" sh -
read -rsp 'RKE2 agent token: ' token; echo
[[ $token =~ ^[a-zA-Z0-9:._-]+$ ]] || { echo 'Unexpected token format'; exit 1; }
install -d -m 700 /etc/rancher/rke2
umask 077
printf 'server: "%s"\ntoken: "%s"\nnode-name: "%s"\nnode-ip: "%s"\n' "$RKE2_SERVER" "$token" "$NODE_NAME" "$NODE_IP" > /etc/rancher/rke2/config.yaml
unset token
systemctl enable --now rke2-agent
systemctl restart rke2-agent
config=/var/lib/rancher/rke2/agent/etc/containerd/config.toml
if ! grep -Eq "runtimes\.(nvidia|'nvidia'|\"nvidia\")" "$config"; then echo 'NVIDIA runtime not detected; inspect RKE2 logs and config'; exit 1; fi
echo 'Worker bootstrap complete. Validate GPU allocation from your control plane.'
