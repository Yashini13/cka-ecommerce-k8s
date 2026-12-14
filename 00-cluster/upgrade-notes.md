# Cluster upgrade with kubeadm (1.34 -> 1.35 in this project)

Rules:
- Only one minor version at a time. Skipping minors is unsupported.
- Control plane first, then workers one at a time.
- A kubelet must never be newer than the API server.
- Take an etcd snapshot first, and check `kubectl get nodes` works before you start.

## Correct order, control plane
```bash
sudo sed -i 's/v1.34/v1.35/g' /etc/yum.repos.d/kubernetes.repo
sudo dnf install -y 'kubeadm-1.35*' --disableexcludes=kubernetes
kubeadm version -o short

sudo kubeadm upgrade plan
sudo kubeadm upgrade apply $(kubeadm version -o short) -y

kubectl drain cp1 --ignore-daemonsets --delete-emptydir-data
sudo dnf install -y 'kubelet-1.35*' 'kubectl-1.35*' --disableexcludes=kubernetes
sudo systemctl daemon-reload
sudo systemctl restart kubelet
kubectl uncordon cp1
```

## Each worker (one at a time)
On the worker:
```bash
sudo sed -i 's/v1.34/v1.35/g' /etc/yum.repos.d/kubernetes.repo
sudo dnf install -y 'kubeadm-1.35*' --disableexcludes=kubernetes
sudo kubeadm upgrade node
```
On the control plane: `kubectl drain <worker> --ignore-daemonsets --delete-emptydir-data`
On the worker:
```bash
sudo dnf install -y 'kubelet-1.35*' 'kubectl-1.35*' --disableexcludes=kubernetes
sudo systemctl daemon-reload && sudo systemctl restart kubelet
```
On the control plane: `kubectl uncordon <worker>`

The worker that holds the Postgres local volume causes a short database outage while drained.

## What went wrong in this project, and why the order matters
1. The kubelet/kubeadm/kubectl packages were upgraded first, while the API server was down,
   so `kubeadm upgrade` could not run (connection refused on 6443).
2. Kubelet 1.35 then crash-looped: `unknown flag: --pod-infra-container-image`. The flag was left in
   `/var/lib/kubelet/kubeadm-flags.env` by the 1.34 install; `kubeadm upgrade` normally rewrites that file
   before the new kubelet ever runs. Fix on every node:
   ```bash
   sudo sed -i 's/ *--pod-infra-container-image=[^ "]*//' /var/lib/kubelet/kubeadm-flags.env
   sudo systemctl restart kubelet
   ```
3. The control plane was down because `/etc/kubernetes/manifests` was empty: the manifests had been moved to
   `/root/manifests-bak` and the move back failed (`sudo mv /root/...*.yaml` is expanded by the non-root shell).
   Fix: `sudo sh -c 'mv /root/manifests-bak/*.yaml /etc/kubernetes/manifests/'`.
4. Then: `kubeadm upgrade apply v1.35.x` on the control plane and `kubeadm upgrade node` on each worker.

Handy diagnostics:
```bash
sudo journalctl -u kubelet --no-pager | tail -30
sudo ls /etc/kubernetes/manifests/
sudo ls /var/log/pods/            # static pod logs are plain files here
sudo dnf install -y cri-tools --disableexcludes=kubernetes   # for crictl
```
