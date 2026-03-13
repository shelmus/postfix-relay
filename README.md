# Postfix Relay

Dockerized Postfix SMTP relay with SASL authentication, deployed to Kubernetes via FluxCD/Kustomize.

## Authentication

The relay supports the following SASL mechanisms, negotiated in order of preference:

| Mechanism | Description |
|-----------|-------------|
| SCRAM-SHA-256 | Challenge-response, preferred |
| SCRAM-SHA-1 | Challenge-response fallback |
| PLAIN | Plaintext over TLS |
| LOGIN | Plaintext over TLS (legacy) |

Clients negotiate the strongest mechanism they support. TLS (STARTTLS) is enforced on port 587.

## Managing Users

Both scripts modify `k8s/base/secret.yaml` directly. Commit and push for FluxCD to apply changes to the cluster.

### Bash (`scripts/manage-users.sh`)

Requires `openssl` for password generation.

```bash
# Add a user with auto-generated password (default type: scram-sha-256)
./scripts/manage-users.sh add --user alice

# Add a user with a specific password and auth type
./scripts/manage-users.sh add --user bob --password s3cret --type plain

# Remove a user
./scripts/manage-users.sh remove --user alice

# List all users
./scripts/manage-users.sh list
```

| Option | Required | Default | Description |
|--------|----------|---------|-------------|
| `--user` | Yes | — | Username for the SMTP account |
| `--password` | No | Auto-generated | Password (24-byte base64 if omitted) |
| `--type` | No | `scram-sha-256` | Auth mechanism: `scram-sha-256`, `scram-sha-1`, `plain`, `login` |

### PowerShell (`scripts/manage-users.ps1`)

Requires PowerShell 7+. No external dependencies — uses `System.Security.Cryptography` for password generation.

```powershell
# Add a user with auto-generated password (default type: scram-sha-256)
./scripts/manage-users.ps1 add -User alice

# Add a user with a specific password and auth type
./scripts/manage-users.ps1 add -User bob -Password s3cret -Type plain

# Remove a user
./scripts/manage-users.ps1 remove -User alice

# List all users
./scripts/manage-users.ps1 list
```

| Parameter | Required | Default | Description |
|-----------|----------|---------|-------------|
| `-User` | Yes | — | Username for the SMTP account |
| `-Password` | No | Auto-generated | Password (24-byte base64 if omitted) |
| `-Type` | No | `scram-sha-256` | Auth mechanism: `scram-sha-256`, `scram-sha-1`, `plain`, `login` |

### Output

Both scripts print client configuration after adding a user:

```
Added user 'alice' to secret.yaml.
Auth type: scram-sha-256

Client configuration:
  Server:    <relay-host>:587
  Username:  alice
  Password:  <generated-or-provided>
  Auth:      SCRAM-SHA-256
  TLS:       STARTTLS

Commit and push for FluxCD to apply.
```

## Where Variables Are Stored

| Variable | Location | Description |
|----------|----------|-------------|
| `RELAY_HOST` | `k8s/base/configmap.yaml` | Upstream relay server address |
| `RELAY_PORT` | `k8s/base/configmap.yaml` | Upstream relay port (default: `25`) |
| `MAIL_DOMAIN` | `k8s/base/configmap.yaml` | Domain used for SASL and Postfix identity |
| `MY_NETWORKS` | `k8s/base/configmap.yaml` | Trusted networks for Postfix, comma-separated CIDRs (default: `0.0.0.0/0`) |
| SMTP credentials | `k8s/base/secret.yaml` | `username:password` pairs under `stringData.users` |
| TLS certificate | `k8s/base/secret.yaml` | TLS cert and key under `stringData.tls.crt` / `stringData.tls.key` |

### ConfigMap (`k8s/base/configmap.yaml`)

```yaml
data:
  RELAY_HOST: "10.0.0.1"
  RELAY_PORT: "25"
  MAIL_DOMAIN: "relay.local"
  MY_NETWORKS: "10.0.0.0/24, 10.0.1.0/24"
```

These are injected as environment variables into the container and used by `docker/entrypoint.sh` to configure Postfix at startup.

### Secret (`k8s/base/secret.yaml`)

```yaml
stringData:
  users: |
    alice:changeme
    bob:s3cret
```

Mounted into the container at `/etc/postfix/credentials/users`. The entrypoint loads each line into Cyrus SASL's sasldb via `saslpasswd2` at startup.

## Build & Deploy

```bash
docker build -t postfix-relay docker/
kubectl apply -k k8s/base/
```

FluxCD reconciles changes automatically when committed to the repository. No manual `kubectl` commands are needed for ongoing operations.
