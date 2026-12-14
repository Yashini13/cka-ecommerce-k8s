# Cluster bring-up: kubeadm, Calico (VXLAN), metrics-server

## AWS prerequisites
- VPC with one **public** subnet (no NAT gateway needed), internet gateway, route to it.
- 3 instances in that subnet: Amazon Linux 2023, **`t3.medium`** or larger (kubeadm needs >= 2 vCPU and ~1.7 GB RAM;
  a t3.micro fails the preflight check). Auto-assign a public IP.
- One shared security group:
  - all traffic from the group itself (node-to-node, including VXLAN UDP 4789 and the kubelet);
  - SSH (22) from your IP only.
- Use private IPs inside the cluster so stop/start does not break it.

## Control plane (cp1)
```bash
sudo kubeadm init \
  --pod-network-cidr=192.168.0.0/16 \
  --apiserver-advertise-address=$(hostname -I | awk '{print $1}')

mkdir -p $HOME/.kube
sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
```
The pod CIDR must not overlap the VPC range. Get the join command again with
`kubeadm token create --print-join-command`.

## Calico (operator install; use a REAL version, not the <VERSION> placeholder)
```bash
V=v3.31.2
kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/$V/manifests/operator-crds.yaml
kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/$V/manifests/tigera-operator.yaml
kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/$V/manifests/custom-resources.yaml
kubectl get pods -n calico-system -w
```

## Join the workers
```bash
sudo kubeadm join <cp-private-ip>:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>
```

## IMPORTANT FIX: force VXLAN on AWS
Symptom: all nodes Ready, but pods on different nodes cannot reach each other (ping 100% loss),
metrics-server shows `FailedDiscoveryCheck`, `kubectl top nodes` says "Metrics API not available".
Cause: Calico's default routes pod traffic directly between nodes in the same subnet, and AWS
drops it (source/destination check). Fix: encapsulate everything.
```bash
kubectl patch installation default --type=merge -p '{
  "spec": {"calicoNetwork": {"ipPools": [{
    "cidr": "192.168.0.0/16",
    "encapsulation": "VXLAN",
    "natOutgoing": "Enabled",
    "nodeSelector": "all()",
    "blockSize": 26
  }]}}
}'
```
(Alternative: disable the EC2 source/destination check on each instance.)

Test pod-to-pod across nodes:
```bash
kubectl run t1 --image=busybox:1.36 --restart=Never --overrides='{"spec":{"nodeName":"w1"}}' -- sleep 3600
kubectl run t2 --image=busybox:1.36 --restart=Never --overrides='{"spec":{"nodeName":"w2"}}' -- sleep 3600
kubectl exec t1 -- ping -c 3 $(kubectl get pod t2 -o jsonpath='{.status.podIP}')
kubectl delete pod t1 t2
```

## metrics-server (needed for the HPA)
```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl -n kube-system patch deploy metrics-server --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl top nodes
```
`--kubelet-insecure-tls` is for labs only (kubeadm kubelet certs are self-signed).

## Verify
```bash
kubectl get nodes -o wide      # 3 nodes Ready
kubectl get pods -A            # everything Running
```
