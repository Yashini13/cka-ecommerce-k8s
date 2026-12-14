# Installing the ingress controller

The community `ingress-nginx` controller has been retired (no releases or security fixes
after March 2026), so this project used the F5 NGINX Ingress Controller via Helm.
Gateway API is the longer-term replacement and is part of the current CKA curriculum.

## Install Helm
```bash
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm version
```

## Install the controller (NodePort, because kubeadm has no cloud load balancer)
```bash
helm install nginx-ingress oci://ghcr.io/nginx/charts/nginx-ingress \
  --version 2.6.4 \
  --namespace nginx-ingress --create-namespace \
  --set controller.service.type=NodePort \
  --set controller.service.externalTrafficPolicy=Cluster \
  --set controller.replicaCount=2 \
  --skip-schema-validation
```

Why each flag matters:
- `--skip-schema-validation`: newer Helm refuses the chart's schema because it references a
  file on GitHub ("external schema $ref resolution is not supported").
- `externalTrafficPolicy=Cluster`: the chart defaults to `Local`, which makes a NodePort answer
  only on nodes that run a controller pod. With `Cluster`, every node answers.
- `replicaCount=2`: removes the single point of failure.

Check:
```bash
kubectl get pods,svc -n nginx-ingress
kubectl get ingressclass
```

## Reaching the app without opening the NodePort to the internet (SSH tunnel)
The HTTP NodePort was 31663.
```bash
# laptop: send shop.local to your own machine
echo "127.0.0.1  shop.local" | sudo tee -a /etc/hosts

# laptop: tunnel through the control-plane node
ssh -i <key>.pem -L 31663:<cp1-private-ip>:31663 ec2-user@<cp1-public-ip>
```
Then browse to http://shop.local:31663/ (plain http).

Test from inside the VPC:
```bash
curl -s -H "Host: shop.local" http://<node-private-ip>:31663/api/products
```
