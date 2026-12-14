#!/usr/bin/env bash
# Prepare an Amazon Linux 2023 node for kubeadm. Run on ALL nodes (cp1, w1, w2).
# Set the hostname first, e.g.:  sudo hostnamectl set-hostname cp1
#
# Pick the Kubernetes minor version. To practise the upgrade later, install one minor
# below the latest (this project used v1.34 and upgraded to v1.35).
set -euo pipefail

K8S_MINOR="${K8S_MINOR:-v1.34}"

# Swap must be off (AL2023 has none by default; this should print nothing)
swapon --show

# Kernel modules and sysctl
cat <<EOF | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF
sudo modprobe overlay
sudo modprobe br_netfilter

cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sudo sysctl --system

# containerd with the systemd cgroup driver
sudo dnf install -y containerd iproute-tc conntrack-tools
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo systemctl enable --now containerd

# Kubernetes repo and packages (pinned minor; the exclude line prevents accidental upgrades)
cat <<EOF | sudo tee /etc/yum.repos.d/kubernetes.repo
[kubernetes]
name=Kubernetes
baseurl=https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/rpm/
enabled=1
gpgcheck=1
gpgkey=https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/rpm/repodata/repomd.xml.key
exclude=kubelet kubeadm kubectl cri-tools kubernetes-cni
EOF

# On Amazon Linux 2023 use --disableexcludes=kubernetes (NOT --setopt=disableexcludes=...)
sudo dnf install -y kubelet kubeadm kubectl --disableexcludes=kubernetes
sudo systemctl enable --now kubelet

echo "Node prepared. The kubelet restarts in a loop until kubeadm init/join runs; that is normal."
