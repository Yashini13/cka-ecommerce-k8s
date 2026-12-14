# Network policy tests

Allowed paths still work:
```bash
curl -s -m 5 -H "Host: shop.local" http://<node-private-ip>:31663/api/products

kubectl exec -n dev deploy/backend -- python -c "
import socket
for h,p in [('postgres',5432),('redis',6379)]:
    socket.create_connection((h,p),3); print(h,'OK')
"
```

Everything else must time out (a timeout means dropped; "connection refused" would mean it got through):
```bash
# another namespace calling the backend / the database directly
kubectl run attacker -n staging --rm -it --image=curlimages/curl --restart=Never -- \
  curl -s -m 5 http://backend.dev.svc.cluster.local:5000/healthz
kubectl run attacker -n staging --rm -it --image=curlimages/curl --restart=Never -- \
  curl -s -m 5 telnet://postgres.dev.svc.cluster.local:5432

# a pod inside dev with no allow rule
kubectl run intruder -n dev --rm -it --image=curlimages/curl --restart=Never -- \
  curl -s -m 5 http://backend:5000/healthz

# backend must not reach the frontend or plain HTTP on the internet
kubectl exec -n dev deploy/backend -- python -c "
import socket
for h,p in [('frontend',80),('1.1.1.1',80)]:
    try:
        socket.create_connection((h,p),3); print(h,p,'OPEN (bad)')
    except Exception as e:
        print(h,p,'blocked:',e)
"
```

The init container needs outbound HTTPS, so a rolling restart is the real test of the 443 rule:
```bash
kubectl rollout restart deploy/backend -n dev && kubectl rollout status deploy/backend -n dev
```
If you remove the 443 egress rule, new pods hang in `Init:0/1`.
