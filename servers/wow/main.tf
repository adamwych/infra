# The VM is named after this directory.
module "vm" {
  source   = "../../modules/ri-vm"
  template = "nixos"
  ip       = "192.168.1.50"
  cores    = 1
  memory   = 1024 # MiB
  disk     = 20   # GiB
}
