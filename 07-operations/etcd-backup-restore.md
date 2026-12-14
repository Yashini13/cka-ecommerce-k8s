# etcd backup and restore (kubeadm, stacked etcd, etcd 3.6)

In etcd 3.6, `etcdctl snapshot restore` no longer exists: save with `etcdctl`, restore with `etcdutl`.

## Take a snapshot
```bash
kubectl -n kube-system exec etcd-cp1 -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /var/lib/etcd/snapshot.db
sudo cp /var/lib/etcd/snapshot.db ~/etcd-snapshot-$(date +%F).db
```
Take a FRESH snapshot before a restore exercise. A snapshot from before the app existed
would restore the cluster to a state without the app.

## Get etcdutl (matching the etcd image version)
```bash
ETCD_IMG=$(sudo grep -m1 'image:' /etc/kubernetes/manifests/etcd.yaml | awk '{print $2}')
ETCD_VER=v$(echo $ETCD_IMG | sed 's/.*://; s/-.*//')
curl -fsSL https://github.com/etcd-io/etcd/releases/download/${ETCD_VER}/etcd-${ETCD_VER}-linux-amd64.tar.gz -o /tmp/etcd.tgz
tar xzf /tmp/etcd.tgz -C /tmp --strip-components=1 etcd-${ETCD_VER}-linux-amd64/etcdutl
sudo mv /tmp/etcdutl /usr/local/bin/etcdutl
```

## Restore (single control-plane node)
```bash
# 1. stop the control plane: the kubelet stops static pods whose manifests disappear
sudo mkdir -p /root/manifests-bak
sudo mv /etc/kubernetes/manifests/*.yaml /root/manifests-bak/
sleep 25

# 2. restore into a fresh data dir, keeping the old one
NODE_IP=$(hostname -I | awk '{print $1}')
sudo mv /var/lib/etcd /var/lib/etcd.bak
sudo /usr/local/bin/etcdutl snapshot restore ~/etcd-snapshot.db \
  --data-dir /var/lib/etcd \
  --name cp1 \
  --initial-cluster cp1=https://${NODE_IP}:2380 \
  --initial-advertise-peer-urls https://${NODE_IP}:2380

# 3. start the control plane again
#    NOTE: the glob must be expanded by root, so use sh -c. Plain `sudo mv /root/...*.yaml` fails
#    because your own shell expands the * and cannot read /root.
sudo sh -c 'mv /root/manifests-bak/*.yaml /etc/kubernetes/manifests/'
until kubectl get ns >/dev/null 2>&1; do echo waiting...; sleep 5; done
```
Verify with a marker: create a namespace after taking the snapshot; it must be gone after the restore.

Rollback if etcd does not come back: move the manifests out again, `rm -rf /var/lib/etcd`,
`mv /var/lib/etcd.bak /var/lib/etcd`, move the manifests back.
An empty `/etc/kubernetes/manifests` means there is no API server (static pods come from that directory).
