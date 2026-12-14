# CKA project notes: E-commerce platform on Kubernetes

*Lab run on 11 Dec 2026. Reference notes for CKA preparation.*

## 1. Goal and architecture

**Goal:** deploy a microservices-style e-commerce app on a self-built Kubernetes cluster, covering as many CKA topics as possible: workloads, services, storage, security, scaling, releases, backup and restore, node maintenance and a cluster upgrade.

**Application**
- Frontend: nginx serving a static page from a ConfigMap (a placeholder for a React build).
- Backend: Python Flask API. The code is mounted from a ConfigMap, and an init container installs the dependencies with pip.
- Database: PostgreSQL 16 as a StatefulSet.
- Cache: Redis 7 as a Deployment.
- Entry point: NGINX Ingress Controller, exposed as a NodePort.

**Environment**
- AWS region ap-south-1, one VPC, all three nodes in one public subnet.
- 3 EC2 instances (Amazon Linux 2023, t3.medium): cp1 (control plane), w1, w2.
- Cluster built with kubeadm, containerd, Calico v3.31.2 (VXLAN), metrics-server, Helm.
- Kubernetes started at v1.34.13 and was upgraded to v1.35.12.
- Access to the app was through an SSH tunnel (`ssh -L`), with no port opened to the internet.

## 2. What was built, phase by phase

| Phase | What was done |
|---|---|
| 0. Cluster | Prepared nodes (kernel modules, sysctl, containerd with the systemd cgroup driver), installed kubeadm, kubelet and kubectl, ran `kubeadm init`, installed Calico, joined the workers, installed metrics-server, took an etcd snapshot |
| 1. Namespaces and access | dev, staging, prod, a ResourceQuota and LimitRange per namespace, ServiceAccount, Role and RoleBinding, tested with `kubectl auth can-i` |
| 2. Data layer | ConfigMap, Secret, StorageClass (no-provisioner), local PV, PostgreSQL StatefulSet with volumeClaimTemplates, Redis Deployment, persistence tested by deleting the pod |
| 3. App tier | Backend (3 replicas) and frontend (2 replicas) Deployments, ClusterIP Services, requests and limits, startup, readiness and liveness probes, topology spread |
| 4. Access | Installed an ingress controller with Helm, Ingress routing `/` to the frontend and `/api` to the backend |
| 5. Scaling and releases | HPA (3 to 5 replicas at 50% CPU), rolling update, bad release and `rollout undo`, PodDisruptionBudgets |
| 6. Network security | Default-deny NetworkPolicy plus allow rules for ingress, DNS, backend to Postgres and Redis, and HTTPS egress for pip |
| 7. Operations | Backup CronJob with pg_dump to a separate PVC, node failure, kubeadm upgrade 1.34 to 1.35, recovery from a broken control plane |

## 3. CKA concepts used, by exam domain

**Cluster architecture, installation and configuration (25%)**
- kubeadm init, join and upgrade (`upgrade plan`, `upgrade apply`, `upgrade node`)
- Static pods and the manifests directory (`/etc/kubernetes/manifests`)
- kubelet configuration (`kubeadm-flags.env`, `config.yaml`)
- etcd backup (`etcdctl snapshot save`) and restore (`etcdutl snapshot restore`)
- RBAC (Role, RoleBinding, ServiceAccount, `auth can-i`)
- CNI, VXLAN, Helm

**Workloads and scheduling (15%)**
- Deployments, ReplicaSets, StatefulSets, CronJobs, Jobs
- Rolling updates, rollbacks, rollout history
- HPA, PodDisruptionBudgets
- Requests and limits, ResourceQuota, LimitRange
- ConfigMaps and Secrets (as env vars and as volumes)
- Taints, tolerations, nodeSelector, topology spread, cordon and drain
- Init containers

**Services and networking (20%)**
- ClusterIP, headless and NodePort Services, Endpoints, CoreDNS
- Ingress, IngressClass, externalTrafficPolicy
- NetworkPolicy (ingress and egress, namespace and pod selectors, ipBlock)

**Storage (10%)**
- StorageClass, PV, PVC, `volumeBindingMode: WaitForFirstConsumer`
- Local volumes with node affinity, reclaim policy, emptyDir

**Troubleshooting (30%)**
- describe, events, logs, `journalctl -u kubelet`
- Pod network and Service debugging, API server down, kubelet crash loop, node NotReady

## 4. Achievements (verified in the lab)
- Built a 3-node kubeadm cluster from scratch on AWS.
- Ran the full stack with data in PostgreSQL. The data survived pod deletion (persistent volume).
- Redis caching worked (first call `source: db`, second `source: cache`).
- Autoscaled the backend under load and scaled it back down.
- Zero-downtime rolling update, a deliberately bad image that stalled safely, and a clean rollback.
- NetworkPolicies proved that unauthorised traffic times out while legitimate traffic still works.
- A scheduled backup CronJob produced Completed runs.
- Upgraded the cluster 1.34.13 to 1.35.12 and recovered it from a broken state.
- Reached the app from a browser using an SSH tunnel.

## 5. Problems faced and solutions

**1. SSH "REMOTE HOST IDENTIFICATION HAS CHANGED"**
- Cause: AWS reuses public IPs, so known_hosts held a different machine's key.
- Fix: `ssh-keygen -f ~/.ssh/known_hosts -R <ip>`.

**2. `dnf install kubelet kubeadm kubectl`: "filtered out by exclude"**
- Cause: the repo file has `exclude=`, and `--setopt=disableexcludes` is not supported on Amazon Linux 2023.
- Fix: `--disableexcludes=kubernetes`.

**3. `kubeadm init` failed: RAM 913 MB, minimum 1700 MB**
- Cause: the instance was a t3.micro.
- Fix: stop it, change the instance type to t3.medium (2 vCPU, 4 GB), start it, retry. Do not use `--ignore-preflight-errors`.

**4. `<VERSION>: No such file` when installing Calico**
- Cause: the placeholder `<VERSION>` was pasted literally.
- Fix: use a real version (v3.31.2). Always replace placeholders before running (the same mistake gave `<T2-IP>` and `<ETCD-CONTAINER-ID>` errors).

**5. Pasted commands showed `^[[200~` and failed**
- Cause: bracketed paste in the terminal.
- Fix: `bind 'set enable-bracketed-paste off'`.

**6. metrics-server FailedDiscoveryCheck, `kubectl top` failing, and pod-to-pod ping across nodes 100% loss**
- Cause: Calico routed pod traffic directly between nodes in the same subnet, and AWS drops it (source/destination check).
- Fix: switch the IP pool to VXLAN (see `00-cluster/calico-vxlan-patch.md`). Alternative: disable the source/destination check on the instances.
- Lesson: nodes can all be Ready while cross-node pod traffic is broken, so always test pod to pod.

**7. `kubectl run --requests` unknown flag**
- Cause: the flag was removed from recent kubectl versions.
- Fix: use YAML or a Deployment for resource tests.

**8. RBAC check returned `no` when it should be `yes`**
- Cause: the Role and RoleBinding were never created (the paste was cut off).
- Fix: re-apply, then `kubectl get role,rolebinding` and `auth can-i`.

**9. `helm install` failed: "external schema $ref resolution is not supported"**
- Cause: the chart's schema points at a file on GitHub, and newer Helm refuses to fetch it.
- Fix: `--skip-schema-validation`.

**10. Ingress `Rejected: spec.rules[0].host: Required value`**
- Cause: the F5 NGINX controller requires a hostname on every rule.
- Fix: add `host: shop.local` and call with `-H "Host: shop.local"`.
- Note: the community ingress-nginx controller was retired (no releases or security fixes after March 2026), so use a maintained controller, or Gateway API.

**11. NodePort worked on some nodes and timed out on others**
- Cause: the controller Service had `externalTrafficPolicy: Local`, so only nodes running a controller pod answer remote clients.
- Fix: set it to `Cluster`, and run 2 controller replicas.
- Lesson: if a NodePort works on some nodes only, check the traffic policy before the firewall.

**12. Browser timed out reaching public-ip:31663**
- Cause: the security group had no rule for that port.
- Fix: an SSH tunnel: `ssh -L 31663:10.0.15.45:31663 ec2-user@<cp1-public-ip>`, plus `127.0.0.1 shop.local` in /etc/hosts.

**13. Control plane upgrade failed with "connection refused", then the kubelet crash-looped**
- Cause: the kubelet/kubeadm/kubectl packages were upgraded to 1.35 before `kubeadm upgrade apply`, while the API was down. Kubelet 1.35 rejects `--pod-infra-container-image`, which was still in `/var/lib/kubelet/kubeadm-flags.env`.
- Fix: remove the flag with sed, restart the kubelet, then run `kubeadm upgrade apply` on the control plane and `kubeadm upgrade node` on the workers.
- Lesson: follow the documented order (kubeadm, then `upgrade apply`, then the kubelet package). A kubelet must never be newer than the API server.

**14. API server never returned after stopping the control plane**
- Cause: `sudo mv /root/manifests-bak/*.yaml ...` fails for a non-root user, because the shell expands the `*` before sudo and cannot read /root.
- Fix: `sudo sh -c 'mv /root/manifests-bak/*.yaml /etc/kubernetes/manifests/'`.
- Lesson: an empty /etc/kubernetes/manifests means no API server, since static pods come from that directory.

**15. `kubectl apply` on a worker: "localhost:8080 connection refused"**
- Cause: workers have no kubeconfig.
- Fix: run kubectl on the control plane. Only node-local work (directories, kubelet) belongs on workers.

**16. etcd restore**
- Cause: etcdctl no longer supports snapshot restore in etcd 3.6.
- Fix: `etcdutl snapshot restore` (offline), then point the static pod at the restored data directory.
- Lesson: take a fresh snapshot before a restore exercise. A snapshot taken before the app existed would wipe the app on restore.

## 6. Command cheat sheet

**Cluster and nodes**
```bash
kubectl get nodes -o wide
kubectl cordon|uncordon <node>
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data
kubectl taint node <n> key=val:NoSchedule        # remove with a trailing -
kubectl label node <n> disk=ssd
kubeadm token create --print-join-command
```

**Upgrade (one minor at a time)**
```bash
# repo -> next minor, then on the control plane:
sudo dnf install -y 'kubeadm-1.35*' --disableexcludes=kubernetes
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply v1.35.x
kubectl drain cp1 --ignore-daemonsets
sudo dnf install -y 'kubelet-1.35*' 'kubectl-1.35*' --disableexcludes=kubernetes
sudo systemctl daemon-reload && sudo systemctl restart kubelet
kubectl uncordon cp1
# workers: install kubeadm, `sudo kubeadm upgrade node`, drain, install kubelet, restart, uncordon
```

**etcd**
```bash
etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /path/snap.db
etcdutl snapshot restore snap.db --data-dir /var/lib/etcd-new   # then fix the etcd.yaml hostPath
```

**Workloads**
```bash
kubectl create deploy web --image=nginx --replicas=3 --dry-run=client -o yaml
kubectl set image deploy/web nginx=nginx:1.27
kubectl rollout status|history|undo deploy/web [--to-revision=N]
kubectl autoscale deploy web --cpu-percent=50 --min=3 --max=5
kubectl create job --from=cronjob/<name> test-1
```

**Debugging**
```bash
kubectl describe pod <p>; kubectl logs <p> [-c container] [--previous]
kubectl get events -n <ns> --sort-by=.lastTimestamp
kubectl auth can-i list pods --as=system:serviceaccount:dev:dev-reader -n dev
sudo journalctl -u kubelet --no-pager | tail -30
kubectl get endpoints <svc>; kubectl exec <p> -- nslookup <svc>
```

## 7. Lessons and exam tips
- Work imperatively first, then generate YAML with `--dry-run=client -o yaml`. Speed matters on the exam.
- Read `describe` events before guessing. They explain most Pending, CrashLoopBackOff and ImagePull problems.
- A node Ready does not mean the network works. Test pod to pod and Service to pod.
- Know the control plane layout: static pods in `/etc/kubernetes/manifests`, the kubelet starts them, and `journalctl -u kubelet` is the first stop when the API server is down.
- Run kubectl only where your kubeconfig is.
- Never skip a minor version when upgrading. Keep the version skew rules in mind (kubelet never newer than the API server).
- Pin component versions and check docs for removed flags and tools between releases (kubelet flag, etcdctl restore, kubectl run flags).
- Quotas change how pods start: with a CPU or memory quota, every pod needs requests and limits (a LimitRange can supply defaults), and rolling updates need quota headroom for surge pods.
- Local volumes pin pods to a node. A single-replica database on a local PV cannot move, so draining that node means downtime.
- `kubectl delete pod` on a StatefulSet brings back the same identity and volume. A Deployment pod gets a new name.
- Replace placeholders before running commands, and paste multi-line heredocs as a single piece.

## 8. Not finished, next steps, and cost

**Not completed or not confirmed**
- Self-healing exercises, cordon and drain, and taints and tolerations were not shown with output.
- Restore from the pg_dump backup (drop the table, then pg_restore) was not run.
- The etcd restore was not done. The pre-restore snapshot existed, but the data directory was never replaced.
- Phase 8: Kustomize and Helm packaging, promoting dev to staging to prod, and troubleshooting drills (ImagePullBackOff, CrashLoopBackOff, wrong Service selector, Pending PVC, NotReady node).
- staging and prod namespaces have quotas but no workloads or NetworkPolicies.

**Practise next:** a clean etcd restore, a kubeadm upgrade in the documented order, Gateway API (the replacement direction for Ingress), TLS on the Ingress, and timed drills of the whole project using only imperative commands.

**Cost and teardown**
- Three t3.medium instances in Mumbai cost roughly $13 to $15 for 4 days if left running (t3.medium is about $0.0448 per hour on-demand in ap-south-1). Stopping instances when idle cuts compute cost.
- Teardown order: terminate the instances, delete leftover volumes, release Elastic IPs, delete the security group, delete the VPC, and check Billing the next day. Remove `shop.local` from /etc/hosts.
