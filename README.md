# Proxmox infra

OpenTofu creates NixOS or Windows Server VMs on Proxmox. On NixOS VMs, NixOS runs each
server's apps as Docker containers.
GitHub Actions does all changes. It reaches Proxmox and the VMs through NetBird.

```
servers/ips.json                  IP of every server VM, in one place
servers/<name>/main.tf            VM: template, cores, memory, disk
servers/<name>/configuration.nix  NixOS only: what runs on the VM (containers, firewall)
servers/<name>/terraform.tfstate  encrypted state, committed by CI
templates/<name>/template.json    template VM ID and the hardware it needs
templates/<nixos*>/base.nix       NixOS template config, imported by its servers
modules/ri-vm/site.tf             Proxmox host settings (node, network)
```

The directory name is the VM name. Each server has its own state.

## Add a server

1. Copy `servers/whoami/` to `servers/<name>/`. In `main.tf`, set `template` (a directory in
   `templates/`), `cores`, `memory` and `disk`. Do not copy `terraform.tfstate`.
2. Add `"<name>": "<ip>"` to `servers/ips.json`. The plan fails if an IP is used twice.
3. NixOS: edit `configuration.nix`. Its `imports` must point to the same template as `main.tf`.
   Windows: delete it.
4. Open a PR. CI shows the plan. On merge, CI creates the VM and deploys NixOS to it.

To deploy a new image from the app repo, push it to the registry, then call `deploy-app.yml`
(see the comment at the top of that file). It restarts the container, which pulls the image again.

## One-time setup

1. Generate a CI SSH key. Put the public key into `templates/nixos/deploy-key.pub`.
2. Edit `modules/ri-vm/site.tf` to match your Proxmox host and network.
3. Build and upload the NixOS template (needs Nix on x86_64 Linux with KVM):
   `scripts/build-nixos-template.sh nixos root@<proxmox-host>`
4. Windows: make the template by hand, see `templates/windows/README.md`.
5. Create a Proxmox API token for OpenTofu.
6. In NetBird, make a reusable, ephemeral setup key for CI. Make the Proxmox network
   reachable through a network route.
7. Add these to GitHub (org level, so app repos can use `deploy-app.yml` with `secrets: inherit`):
   - secrets: `TOFU_STATE_PASSPHRASE` (16+ chars), `PROXMOX_VE_API_TOKEN`, `NETBIRD_SETUP_KEY`, `DEPLOY_SSH_KEY`
   - variables: `PROXMOX_VE_ENDPOINT`, `PROXMOX_VE_INSECURE` (`true` for a self-signed cert),
     `NETBIRD_MANAGEMENT_URL` (only if you self-host NetBird)
8. Let other repos use this repo's workflows: Settings → Actions → General → Access.
9. Let `github-actions` push to `main` (CI commits the encrypted state file).

## Remove a server

Delete `servers/<name>/` and its line in `servers/ips.json`, then merge.
CI destroys the VM, using the server as it was in the previous commit.

## Run tofu locally

`scripts/tofu.sh servers/<name> plan` (any tofu command works). Export the same env vars
as CI (`TOFU_STATE_PASSPHRASE`, `PROXMOX_VE_*`) and join NetBird.
Do not apply locally while CI runs: the state in git has no lock.
