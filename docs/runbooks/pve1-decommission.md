# Runbook — Decommission pve1 (sold 2026-11)

pve1 is sold before its replacement (the AM5 node) exists, so the cluster runs on
**two Proxmox hosts** until then. Nothing on pve1 is rebuilt — its VMs are
migrated with Terraform (`migrate = true`), so k3s, etcd and Longhorn keep their
identities and no data is re-replicated.

| Guest | From | To | How |
|---|---|---|---|
| 107 k3s-cp-01 | pve1 | pve2 | Terraform `node_name` change → offline migration |
| 106 k3s-worker-01 | pve1 | pve3 | Terraform `node_name` change → live migration |
| 110 pbs | pve1 | pve3 | Terraform `node_name` change (300 GB datastore crosses the wire) |
| 9000 ubuntu template | pve1 | pve3 | `qm migrate` (templates are not in Terraform) |
| 9002 debian-13 template | pve1 | pve3 | `qm migrate` |
| 9001 almalinux template | pve1 | — | deleted (LIA lab) |
| 104 source-01 | pve1 | — | deleted via `terraform/lia` |

Placement: two of three etcd members sit on pve2 because pve2 is on the UPS
(pve3 died hard in the 2026-08-31 power cut). PBS sits on pve3 so it is not on
the same host as arr-stack/ai-lab (LXC 200/201), which it backs up.

## 1. Templates

```bash
ssh root@pve1 'qm migrate 9000 pve3 && qm migrate 9002 pve3 && qm destroy 9001'
```

Template 9000 carried a stale `unused0: local-lvm:base-9000-disk-0` pointing at a
volume that did not exist, which aborted the migration. Deleting that one line
from `/etc/pve/qemu-server/9000.conf` fixed it.

## 2. Migrate the VMs

worker-01 and PBS go to pve3, which has the same CPU as pve1 (i5-11500T), so they
migrate live. **cp-01 must migrate offline**: the VMs run `cpu: host`, and pve2's
Core Ultra 5 235 lacks AVX-512 that the i5-11500T exposes — a live move can crash
the guest. The plan also corrected PBS from `qemu64` to `host`, which reboots it.

```bash
cd terraform/proxmox
terraform plan    # expect in-place updates only, 0 destroy
terraform apply -target='proxmox_virtual_environment_vm.k3s_workers["k3s-worker-01"]' \
                -target='proxmox_virtual_environment_vm.services["pbs"]'

kubectl drain k3s-cp-01 --ignore-daemonsets --delete-emptydir-data
ssh root@pve1 'qm shutdown 107'
terraform apply   # cp-01 offline → pve2, started again; the rest is state-only
kubectl uncordon k3s-cp-01
```

Done 2026-11-29. Timings: worker-01 29 min (live), cp-01 17 min (offline, 116 MB/s on
pve2's 1G link), PBS ~85 min — the live mirror copies the full 300 GB datastore. That
overran `timeout_migrate = 3600`, so Terraform errored while Proxmox kept migrating;
bpg had already written `node_name = "pve3"` to state, so no import was needed. Check
`terraform state show` before reaching for `terraform import` next time. Draining cp-01
left four Longhorn volumes degraded until it returned; all nine were healthy again
within minutes.

Verify: `kubectl get nodes` all Ready, Longhorn volumes healthy, PBS UI on
`192.168.10.30:8007`, and the 04:00 backup job (storage `pbs`, same IP) succeeds.

## 3. LIA source-01

```bash
cd terraform/lia
terraform plan    # expect exactly 1 destroy: source-01
terraform apply
```

## 4. Remove pve1 from the cluster

pve1 must be empty (`qm list` shows nothing) and powered off before this — it
must never rejoin with its old config.

```bash
ssh root@pve1 'tailscale logout; shutdown -h now'
ssh root@pve2 'pvecm delnode pve1; rm -rf /etc/pve/nodes/pve1'
ssh root@pve2 'pvesm set vmdata --nodes pve2,pve3'   # storage.cfg still listed pve1
ssh root@pve2 'sed -i "/^pve1[ ,]/d; /^192\.168\.10\.11[ ,]/d" /etc/pve/priv/known_hosts'
ssh root@pve2 'pvecm status'   # Expected votes: 2, Quorate: Yes
```

`delnode` prints `Could not kill node (error = CS_ERR_NOT_EXIST)` when the node is
already off — expected, the removal still goes through. Done 2026-11-29.

Then: remove pve1 from the Tailscale admin console, and drop its entries from
`~/.ssh/known_hosts`.

## 5. Wipe before sale

Boot pve1 into the HP BIOS (F10) → Security → **Secure Erase** on both NVMe
drives. The boot disk holds corosync keys, SSH host keys, the Tailscale identity
and the PVE API certificates.

Done 2026-11-30 differently: both disks were zero-filled instead of Secure Erase.

## Running on two nodes

Proxmox has had three votes since the new pve1 joined 2027-01-01, so one host can be down
without this. The etcd limit at the end still applies.

Votequorum needs 2 of 2 votes. When one host is down (crash, reboot, maintenance)
the survivor keeps running its guests but `/etc/pve` turns read-only: no VM start,
no config changes. On the surviving node:

```bash
pvecm expected 1
```

It resets itself when the other node returns. There are no HA resources, so no
node fences itself. Reboot hosts one at a time and wait for `Quorate: Yes`.

Likewise for k3s: two of three etcd members are on pve2, so if pve2 is down the
Kubernetes API is down until it returns. pve3 alone is not enough.

## Longhorn zones

`topology.kubernetes.io/zone` is left at `pve1` on k3s-cp-01 and k3s-worker-01
even though they now run on pve2/pve3. Longhorn is configured with strict zone
anti-affinity and 3 replicas; relabelling to the real host would leave two zones
for three replicas and no volume could rebuild a lost replica. With the old labels
each volume still has one replica in zone pve2 (on pve2) and one in zone pve3 (on
pve3), so both pve2 and pve3 hold a copy.

The AM5 node joined as `pve1` 2027-01-01. **Still do not relabel**: the label becomes true for
a VM when that VM moves to pve1. worker-01 moved 2027-01-01. cp-01 follows after 2–3 days
without problems, although pve1 is not on the UPS battery (decided 2027-01-01): it ends the
situation where losing pve2 takes etcd down.

Moves to pve1 must be offline (Intel → AMD with `cpu: host`). As done for worker-01, 6 min for
100 GB over 2.5G:

1. `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`, then wait until all pods
   are ready. authentik restarts when its database moves.
2. `qm shutdown <id>` and wait for `stopped`. It can take over 50 s.
3. `qm migrate <id> pve1 --with-local-disks 1` on the source host.
4. Check that both disks exist on pve1, `qm start <id>`, check that `/var/lib/longhorn-vda` is
   mounted, then `kubectl uncordon <node>`. Wait for all volumes to be healthy.
5. Change `node_name` in `terraform.tfvars`. `terraform plan` must show no changes.
