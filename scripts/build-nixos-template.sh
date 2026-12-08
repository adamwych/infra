#!/usr/bin/env bash
# Builds a NixOS template image and registers it on Proxmox as the template that modules/ri-vm clones.
# Needs Nix on x86_64 Linux with KVM (the image is built inside a VM). Run from the repo root.
set -euo pipefail

template=${1:?usage: $0 <template> root@<proxmox-host> [storage]}
pve=${2:?usage: $0 <template> root@<proxmox-host> [storage]}
storage=${3:-local-lvm}
vmid=$(jq -r .id "templates/$template/template.json")

img=$(echo "$(nix build ".#$template" --no-link --print-out-paths)"/*.vma.zst)
scp "$img" "$pve:/var/lib/vz/dump/"
ssh "$pve" "qmrestore /var/lib/vz/dump/$(basename "$img") $vmid --storage $storage --unique 1 && qm template $vmid"
