# Rolling update, bad release and rollback

Run an availability loop in a second terminal while you release (replace the IP/port):
```bash
while true; do curl -s -m 2 -o /dev/null -w "%{http_code} " \
  -H "Host: shop.local" http://<node-private-ip>:31663/api/version; sleep 0.3; done
```
It should only ever print 200 (`maxUnavailable: 0`).

## Release v2
```bash
kubectl annotate deploy backend -n dev kubernetes.io/change-cause="v1 initial" --overwrite
kubectl set env deploy/backend -n dev APP_VERSION=v2
kubectl annotate deploy backend -n dev kubernetes.io/change-cause="v2: APP_VERSION=v2" --overwrite
kubectl rollout status deploy/backend -n dev
kubectl rollout history deploy/backend -n dev
```
The rollout takes a minute or two because each new pod reruns the pip install.

## Bad release, then rollback
```bash
kubectl set image deploy/backend -n dev api=python:3.12-doesnotexist
kubectl get pods -n dev -l app=backend           # new pod: ImagePullBackOff, old pods keep serving
kubectl rollout status deploy/backend -n dev --timeout=30s   # times out: the rollout is stuck
kubectl rollout undo deploy/backend -n dev
# or: kubectl rollout undo deploy/backend -n dev --to-revision=1
```
After an undo, the old revision is re-used and renumbered as the newest one, so history can
show gaps (for example revisions 1, 3, 4).
