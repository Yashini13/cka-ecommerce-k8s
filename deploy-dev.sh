#!/usr/bin/env bash
# Deploy the application stack into the "dev" namespace, in dependency order.
# Prerequisites (see 00-cluster/): a working cluster, Calico, metrics-server, and the ingress controller
# (04-ingress/install-controller.md). Run from the repo root on the control-plane node.
#
# Before running:
#   - on w1:  sudo mkdir -p /mnt/data/postgres-dev && sudo chown 999:999 /mnt/data/postgres-dev
#   - on w2:  sudo mkdir -p /mnt/data/pgbackup
#   - export DB_PASSWORD='<choose-a-password>'
set -euo pipefail

: "${DB_PASSWORD:?Set DB_PASSWORD first, e.g. export DB_PASSWORD='...'}"

kubectl apply -f 01-namespaces-rbac/namespaces.yaml
kubectl apply -f 01-namespaces-rbac/quota-limitrange.yaml
kubectl apply -f 01-namespaces-rbac/rbac.yaml

kubectl apply -f 02-data/configmap.yaml
kubectl create secret generic db-credentials -n dev \
  --from-literal=POSTGRES_PASSWORD="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f 02-data/storage.yaml
kubectl apply -f 02-data/postgres-statefulset.yaml
kubectl apply -f 02-data/redis.yaml
kubectl wait --for=condition=Ready pod/postgres-0 -n dev --timeout=180s

# Sample data for the demo
kubectl exec -n dev postgres-0 -- psql -U shop -d shopdb -c \
  "CREATE TABLE IF NOT EXISTS products(id serial, name text); INSERT INTO products(name) SELECT * FROM (VALUES ('laptop'),('phone')) v WHERE NOT EXISTS (SELECT 1 FROM products);"

kubectl create configmap backend-code -n dev --from-file=03-app/backend/app.py --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap frontend-html -n dev --from-file=03-app/frontend/index.html --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f 03-app/backend/deployment.yaml
kubectl apply -f 03-app/frontend/deployment.yaml
kubectl rollout status deploy/backend -n dev --timeout=300s
kubectl rollout status deploy/frontend -n dev --timeout=120s

kubectl apply -f 04-ingress/ingress.yaml
kubectl apply -f 05-scaling/hpa.yaml
kubectl apply -f 05-scaling/pdb.yaml

# Apply network policies last: they default-deny everything not explicitly allowed.
kubectl apply -f 06-network-policies/netpol.yaml
kubectl apply -f 07-operations/pg-backup-cronjob.yaml

kubectl get pods,svc,ingress,hpa,pdb,networkpolicy,cronjob -n dev
echo "Done. Browse via the SSH tunnel described in 04-ingress/install-controller.md"
