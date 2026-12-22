# Ansible

Ansible handles everything between Terraform provisioning and k3s being ready — node configuration, hardening, and cluster installation.

## Role structure

| Role | Applied to | Purpose |
|---|---|---|
| `common` | All VMs and LXCs | DNS, SSH hardening (port 22456, no password auth), fail2ban, unattended-upgrades, Tailscale |
| `k3s_node` | Control plane + workers | Swap off, hostname, node DNS, k3s `config.yaml`, Longhorn data disk |
| `node_exporter` | pve2, pve3 | Prometheus metrics exporter (k3s nodes get theirs from kube-prometheus-stack) |
| `glances` | pve2, pve3 | Host stats for the Homepage dashboard |
| `proxmox` | pve2, pve3 | Host-level hardening (SSH, NIC fixes, kernel pins, power limit), opt-in NUT and Tailscale |
| `pbs` | pbs | Proxmox Backup Server: datastore, prune, GC and verify jobs |
| `arr_stack` | arr-stack | Media stack (Docker Compose) |
| `ai_lab` | ai-lab | Ollama, Open WebUI and Whisper (OpenVINO) |
| `whisper` | whisper | Whisper on CPU, fallback |
| `gitlab_runner` | gitlab-runner | GitLab Runner with Docker executor |

The `common` role runs on every VM and LXC. Roles are composable — a k3s node gets `common` + `k3s_node`, a service host gets `common` plus its own role. Run playbooks from `ansible/`, since `ansible.cfg` is only read from there.

## Inventory

Hosts are organized into groups that reflect their actual role:

```
proxmox_vms/
├── k3s_control_plane/
│   ├── k3s_init        # Bootstraps cluster with --cluster-init
│   └── k3s_servers     # Join via token from init node
├── k3s_workers
├── services            # arr-stack, ai-lab, whisper, gitlab-runner (LXC), pbs (VM)
└── test                # Empty, for temporary VMs
physical_hosts/         # pve2, pve3 — managed separately
```

## Secrets

Sensitive values (Tailscale auth key, etc.) are stored as SOPS-encrypted vault files in `ansible/inventory/group_vars/` and decrypted at runtime via the `community.sops` collection.
