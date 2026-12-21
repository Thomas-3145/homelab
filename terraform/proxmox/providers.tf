terraform {
  required_version = ">= 1.0"

  required_providers {
    proxmox = {
      source = "bpg/proxmox"
      # Pinned to the minor version this directory has actually been planned and
      # applied against. It was ">= 0.50.0" with the lock file gitignored, so a
      # fresh clone resolved to whatever was newest that day — which is how this
      # directory ended up on 0.95 while terraform/lia (removed 2026-12) sat on 0.111 from the
      # same constraint. The lock file is committed now; upgrading is a
      # deliberate `terraform init -upgrade` plus a reviewed plan, not a side
      # effect of cloning.
      version = "~> 0.95.0"
    }
  }
}

provider "proxmox" {
  endpoint  = var.proxmox_api_url
  api_token = "${var.proxmox_api_token_id}=${var.proxmox_api_token_secret}"

  # Endpoint moved from pve1 (sold 2026-11) to pve2. Verification is still off,
  # but the old blocker is gone: pve2's certificate carries IP:192.168.10.12 in
  # its SAN (checked 2026-11-29), so the name matches. What is missing is trust —
  # set cacert = file("~/.config/proxmox/pve-root-ca.pem") with the cluster CA
  # from /etc/pve/pve-root-ca.pem and drop insecure.
  insecure = true
}
