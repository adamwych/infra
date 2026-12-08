# The VM is named after this directory. Its IP comes from servers/ips.json.
module "vm" {
  source   = "../../modules/ri-vm"
  template = "nixos"
  cores    = 1
  memory   = 2048 # MiB
  disk     = 20   # GiB
}
