# Self-healing, node failure and maintenance

## Self-healing
```bash
# Deployment pod: replaced by a NEW pod immediately
kubectl delete pod -n dev $(kubectl get pod -n dev -l app=backend -o name | head -1)

# StatefulSet pod: same name, same volume, same data
kubectl delete pod postgres-0 -n dev
kubectl wait --for=condition=Ready pod/postgres-0 -n dev --timeout=120s

# Container crash: restarted by the kubelet inside the same pod (RESTARTS goes up)
kubectl exec -n dev deploy/redis -- redis-cli shutdown nosave
```

## Real node failure
Stop a worker in the cloud console. Kubernetes marks it NotReady after ~40 s and, after the
default 5-minute `unreachable` toleration, evicts its pods; Deployments recreate them on the other node.
A single-replica ingress controller or a database pinned to the dead node is a single point of failure:
that is why the controller runs 2 replicas, and why Postgres (local PV on w1) stays Pending if w1 is down.

## Cordon and drain
```bash
kubectl cordon w2                                          # no new pods
kubectl drain w2 --ignore-daemonsets --delete-emptydir-data   # evict (PDBs are respected)
kubectl uncordon w2
```
`--delete-emptydir-data` is needed because the backend pods use an emptyDir.
Pods do not move back after `uncordon`; `kubectl rollout restart deploy/backend -n dev` rebalances.
Draining the node that holds the Postgres local volume leaves `postgres-0` Pending until uncordon.

## Taints, tolerations, node selection (default namespace has no quota or policies)
```bash
kubectl label node w2 disk=ssd
kubectl taint node w2 dedicated=batch:NoSchedule

cat <<'EOF' | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata: {name: tolerant}
spec:
  nodeSelector: {disk: ssd}
  tolerations:
  - {key: dedicated, operator: Equal, value: batch, effect: NoSchedule}
  containers:
  - {name: c, image: busybox:1.36, command: ["sleep","3600"]}
---
apiVersion: v1
kind: Pod
metadata: {name: plain}
spec:
  containers:
  - {name: c, image: busybox:1.36, command: ["sleep","3600"]}
EOF

kubectl get pods -o wide            # "tolerant" on w2; "plain" avoids w2
kubectl delete pod tolerant plain
kubectl taint node w2 dedicated=batch:NoSchedule-
kubectl label node w2 disk-
```
