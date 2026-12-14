# CKA practice project: highly available e-commerce platform on Kubernetes

A microservices-style shop deployed on a self-built **kubeadm** cluster (3 AWS EC2 nodes) to practise
most Certified Kubernetes Administrator topics end to end: cluster installation, workloads, storage,
networking, security, scaling, releases, backup and restore, node maintenance and a cluster upgrade.

## Architecture
```
 browser --(SSH tunnel / NodePort)--> NGINX Ingress Controller
                                          |  /        -> frontend (nginx, 2 replicas)
                                          |  /api     -> backend  (Flask, 3 replicas, HPA 3-5)
                                                            |-> Redis    (cache)
                                                            |-> Postgres (StatefulSet, local PV)
```
- Cluster: kubeadm, containerd, Calico (VXLAN), metrics-server, Helm
- Kubernetes v1.34.13, upgraded to v1.35.12
- Namespaces `dev`, `staging`, `prod` (quotas and limit ranges; the app runs in `dev`)

## Repository layout
| Folder | Contents |
|---|---|
| `00-cluster/` | node preparation script, kubeadm + Calico + VXLAN fix, upgrade notes |
| `01-namespaces-rbac/` | namespaces, ResourceQuota and LimitRange, ServiceAccount, Role, RoleBinding |
| `02-data/` | ConfigMap, example Secret, StorageClass and local PVs, Postgres StatefulSet, Redis |
| `03-app/` | backend (Flask code + Deployment) and frontend (static page + Deployment) |
| `04-ingress/` | ingress controller install (Helm) and the Ingress resource |
| `05-scaling/` | HPA, PodDisruptionBudgets, rolling update and rollback notes |
| `06-network-policies/` | default-deny plus allow rules, and how to test them |
| `07-operations/` | backup CronJob, restore Job, node maintenance, etcd backup and restore |
| `docs/project-notes.md` | goals, concepts, achievements, problems and solutions, cheat sheet |
| `deploy-dev.sh` | applies everything to `dev` in dependency order |

## CKA topics covered
Pods, ReplicaSets, Deployments, StatefulSets, Jobs and CronJobs, Services (ClusterIP, headless, NodePort),
Ingress and IngressClass, ConfigMaps and Secrets, PV/PVC/StorageClass, requests and limits, ResourceQuota,
LimitRange, probes, HPA, rolling updates and rollbacks, PodDisruptionBudgets, NetworkPolicies, RBAC,
taints and tolerations, node selection, cordon and drain, etcd backup and restore, kubeadm install and upgrade,
CNI, CoreDNS, Helm, and troubleshooting.

## How to run it
1. Build the cluster: see `00-cluster/node-prep.sh` and `00-cluster/calico-vxlan-patch.md`.
2. Install the ingress controller: `04-ingress/install-controller.md`.
3. Deploy: `export DB_PASSWORD='...' && ./deploy-dev.sh` (read the header of the script for the node
   directories it expects).
4. Browse the app through an SSH tunnel (see `04-ingress/install-controller.md`).

Never commit real passwords, key files or kubeconfigs (see `.gitignore`). `02-data/secret.example.yaml`
is an example only; `deploy-dev.sh` creates the real Secret from an environment variable.

## Notes and lab shortcuts
- The backend installs its Python dependencies in an init container at every start. That is a lab shortcut;
  a real image would bake them in, and the NetworkPolicy's HTTPS egress rule would not be needed.
- The frontend is a placeholder page; replace the image with a React build.
- Local PVs pin Postgres to node `w1`, so draining that node causes database downtime.
- The community `ingress-nginx` controller was retired in March 2026, so this project uses the F5 NGINX
  Ingress Controller; Gateway API is the direction to practise next.

## Problems solved (details in `docs/project-notes.md`)
Host key changes on reused IPs; `dnf` excludes on Amazon Linux 2023; undersized instances; Calico direct routing
blocked by AWS (VXLAN fix); Helm schema error; ingress controller requiring a hostname and
`externalTrafficPolicy: Local`; upgrade order mistakes and the removed kubelet flag; an empty static-pod manifests
directory; etcd 3.6 restore moving to `etcdutl`.

## Cost and teardown
Three `t3.medium` instances run roughly $13 to $15 for four days in ap-south-1. Stop instances when idle.
Teardown: terminate instances, delete leftover volumes, release Elastic IPs, delete the security group and the VPC.
