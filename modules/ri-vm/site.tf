# Settings of the Proxmox host. Same for every server VM.
locals {
  node      = "pve"
  datastore = "local-zfs"
  bridge    = "vmbr0"
  prefix    = 24
  gateway   = "192.168.1.1"
  dns       = ["192.168.1.1"]
}
