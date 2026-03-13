# Postfix Relay

Dockerized Postfix SMTP relay with SASL authentication, deployed to Kubernetes via FluxCD/Kustomize.

## Project Structure
- `docker/` — Dockerfile and entrypoint script (Alpine-based Postfix with SASL)
- `k8s/base/` — Kustomize base: Deployment, Service, ConfigMap
- `scripts/manage-users.sh` — CLI to add/remove/list SMTP users in the K8s credentials secret

## Key Conventions
- SMTP credentials are stored in K8s secret `postfix-relay-credentials` with key `users` (format: `username:password` per line)
- Config (relay host, port, domain, mynetworks) is set via ConfigMap → env vars
- Postfix listens on port 587 (submission) with SASL auth required
- SASL mechanisms: SCRAM-SHA-256 (preferred), SCRAM-SHA-1, PLAIN, LOGIN
- No TLS to upstream relay; trust is via SASL, not network ACLs
- Restart the deployment after credential changes to pick up new users

## Build & Deploy
```bash
docker build -t postfix-relay docker/
kubectl apply -k k8s/base/
./scripts/manage-users.sh add --user <user> [--password <pass>] [--type scram-sha-256]
kubectl rollout restart deployment/postfix-relay
```
