resource "proxmox_virtual_environment_container" "arr_stack" {
  node_name = "pve2"
  vm_id     = 200

  unprivileged = true

  features {
    nesting = true
  }

  initialization {
    hostname = "arr-stack"

    dns {
      servers = ["1.1.1.1", "8.8.8.8"]
    }

    ip_config {
      ipv4 {
        address = "192.168.10.40/24"
        gateway = "192.168.10.1"
      }
    }

    user_account {
      keys = [file(pathexpand(var.ssh_public_key_path))]
    }
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr0"
  }

  operating_system {
    template_file_id = "local:vztmpl/ubuntu-24.04-standard_24.04-2_amd64.tar.zst"
    type             = "ubuntu"
  }

  disk {
    datastore_id = var.vm_datastore
    size         = 32
  }

  mount_point {
    path   = "/mnt/media"
    volume = var.vm_datastore
    size   = "700G"
  }

  cpu {
    cores = 4
  }

  memory {
    dedicated = 6144
  }

  lifecycle {
    # Holds the media volume, which has no backup.
    prevent_destroy = true

    # template_file_id is only used at creation and can't be read back after an
    # import, so it would otherwise force replacement of the live container.
    ignore_changes = [initialization, operating_system]
  }
}

# AI lab: local Whisper, plus Ollama + Open WebUI until they move to the ollama LXC. Kept separate from the arr-stack LXC so
# AI experiments don't touch the media services; shares the Arc iGPU via /dev/dri.
resource "proxmox_virtual_environment_container" "ai_lab" {
  node_name = "pve2"
  vm_id     = 201

  unprivileged = true

  features {
    nesting = true
  }

  initialization {
    hostname = "ai-lab"

    dns {
      servers = ["1.1.1.1", "8.8.8.8"]
    }

    ip_config {
      ipv4 {
        address = "192.168.10.41/24"
        gateway = "192.168.10.1"
      }
    }

    user_account {
      keys = [file(pathexpand(var.ssh_public_key_path))]
    }
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr0"
  }

  operating_system {
    template_file_id = "local:vztmpl/ubuntu-24.04-standard_24.04-2_amd64.tar.zst"
    type             = "ubuntu"
  }

  disk {
    datastore_id = var.vm_datastore
    # Models, Open WebUI and its RAG store. A disk can only grow, so it stays at 180 GB
    # after Ollama moves.
    size = 180
  }

  cpu {
    cores = 6
  }

  # 52 GB cap so a large overnight model fits. It's a cap, not a reservation —
  # Ollama unloads at idle (keep_alive=0) so daytime usage stays low.
  #
  # pve2 RAM budget (62 GB usable): cp-02 6 + worker-02 6 + arr-stack 6
  # + ai-lab 52 = 70 GB of caps. That is deliberate overcommit, valid only because arr-stack
  # rarely reaches its cap and ai-lab holds RAM only while a model is loaded.
  # The LIA VM central-01 (105, 6 GB) was destroyed 2026-12-07, which is
  # what makes the remaining overcommit survivable. If a run ever OOMs the host,
  # shrink this cap first — cp-02 runs etcd.
  memory {
    dedicated = 53248
  }

  lifecycle {
    ignore_changes = [initialization, operating_system]
  }
}

# Ollama + Open WebUI, split from ai-lab so models get pve1's RAM and cores while Whisper
# stays on pve2. CPU only. Configured by ansible/playbooks/ai-lab.yaml.
#
# pve1 needs the template before the first apply:
#   pveam download local ubuntu-24.04-standard_24.04-2_amd64.tar.zst
resource "proxmox_virtual_environment_container" "ollama" {
  node_name = "pve1"
  vm_id     = 204

  unprivileged = true

  features {
    nesting = true
  }

  initialization {
    hostname = "ollama"

    dns {
      servers = ["1.1.1.1", "8.8.8.8"]
    }

    ip_config {
      ipv4 {
        address = "192.168.10.42/24"
        gateway = "192.168.10.1"
      }
    }

    user_account {
      keys = [file(pathexpand(var.ssh_public_key_path))]
    }
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr0"
  }

  operating_system {
    template_file_id = "local:vztmpl/ubuntu-24.04-standard_24.04-2_amd64.tar.zst"
    type             = "ubuntu"
  }

  # System, Docker and Open WebUI's data.
  disk {
    datastore_id = var.vm_datastore
    size         = 40
  }

  # Models. A mount point is left out of PBS backups by default, which is right here:
  # Ansible pulls them again.
  mount_point {
    path   = "/opt/ai-lab/ollama"
    volume = var.vm_datastore
    size   = "200G"
  }

  # Twice Ollama's threads. ansible/playbooks/ai-lab.yaml pins them to the physical cores.
  # The k3s VMs go first through the weight on qemu.slice.
  cpu {
    cores = 16
  }

  # A cap, not a reservation: Ollama unloads at idle. pve1 has 123 GB usable. Ollama sees all
  # of that and not this cap, so the two largest models must fit together (53 + 23 GB). At
  # 64 GB the kernel killed one of them (2027-01-01).
  memory {
    dedicated = 90112
  }

  lifecycle {
    ignore_changes = [initialization, operating_system]
  }
}
