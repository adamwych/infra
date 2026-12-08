terraform {
  required_providers {
    proxmox = {
      source = "bpg/proxmox"
      # Exact version, because servers don't commit lock files.
      version = "0.125.1"
    }
  }
}

variable "template" {
  type = string

  validation {
    condition     = fileexists("${path.module}/../../templates/${var.template}/template.json")
    error_message = "template must be the name of a directory in templates/ that has a template.json."
  }
}

variable "cores" {
  type = number
}

variable "memory" {
  description = "MiB"
  type        = number
}

variable "disk" {
  description = "GiB"
  type        = number
}

locals {
  # The server directory is the tofu root, so its name names the VM and the NixOS host.
  name = basename(abspath(path.root))
  # Hardware settings must match the template: the provider does not inherit them on later
  # plans and would "fix" the VM back to its own defaults.
  tpl = jsondecode(file("${path.module}/../../templates/${var.template}/template.json"))
  ips = jsondecode(file("${path.root}/../ips.json"))
  ip  = lookup(local.ips, local.name, null)
}

module "site" {
  source = "../ri-site"
}

resource "proxmox_virtual_environment_vm" "this" {
  name      = local.name
  node_name = module.site.node
  tags      = ["tofu", var.template]
  on_boot   = true
  bios      = local.tpl.bios
  machine   = local.tpl.machine

  clone {
    vm_id = local.tpl.id
  }

  operating_system {
    type = local.tpl.type
  }

  # UEFI keeps its boot entries here. Settings match what Proxmox creates for Windows by default.
  dynamic "efi_disk" {
    for_each = local.tpl.bios == "ovmf" ? [1] : []
    content {
      datastore_id      = module.site.datastore
      type              = "4m"
      pre_enrolled_keys = true
    }
  }

  agent {
    enabled = true
  }

  cpu {
    cores = var.cores
    type  = "x86-64-v2-AES"
  }

  # Ballooning lets the guest report its real memory use to Proxmox, and lets Proxmox reclaim
  # unused memory when the host runs short. Setting floating = dedicated turns it on without a lower limit.
  memory {
    dedicated = var.memory
    floating  = var.memory
  }

  # NixOS grows its root partition to this size on boot. On Windows, Cloudbase-Init's
  # ExtendVolumesPlugin does the same, if it is turned on in the template.
  disk {
    interface    = local.tpl.disk
    datastore_id = module.site.datastore
    size         = var.disk
  }

  network_device {
    bridge = module.site.bridge
  }

  initialization {
    datastore_id = module.site.datastore
    ip_config {
      ipv4 {
        address = local.ip == null ? null : "${local.ip}/${module.site.prefix}"
        gateway = module.site.gateway
      }
    }
    dns {
      servers = module.site.dns
    }
  }

  lifecycle {
    precondition {
      condition     = local.ip != null
      error_message = "Add \"${local.name}\" to servers/ips.json."
    }
    # CI deploys NixOS to every server that has a configuration.nix.
    precondition {
      condition     = fileexists("${path.root}/configuration.nix") == strcontains(var.template, "nixos")
      error_message = "Servers on a NixOS template (name contains \"nixos\") need a configuration.nix. Other servers must not have one."
    }
    # Text check only, but it catches a template changed in main.tf and not in configuration.nix.
    precondition {
      condition     = !strcontains(var.template, "nixos") || strcontains(try(file("${path.root}/configuration.nix"), ""), "templates/${var.template}/base.nix")
      error_message = "configuration.nix must import ../../templates/${var.template}/base.nix."
    }
    precondition {
      condition     = length(distinct(values(local.ips))) == length(local.ips)
      error_message = "servers/ips.json has the same IP more than once."
    }
  }
}
