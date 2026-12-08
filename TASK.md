# Proxmox infra with OpenTofu and NixOS: summary for review

## Goal

Provision VMs on a Proxmox VE host with OpenTofu. Servers run NixOS (apps as Docker Compose
projects) or Windows Server. Developers add a server by copying a folder. GitHub Actions does all
changes; nobody works on the VMs by hand.

## Layout

```
servers/ips.json                    IP of every server, in one file (plan fails on duplicates)
servers/<name>/main.tf              VM: template, cores, memory, disk (one module call)
servers/<name>/configuration.nix    NixOS servers only: imports the template base, lists Compose projects
servers/<name>/compose/<project>/   one Docker Compose project
templates/<name>/template.json      template VM ID and hardware (BIOS, machine, OS type, disk slot)
templates/<nixos*>/base.nix         NixOS config of the template and of its servers
templates/<nixos*>/compose.nix      ri.compose.<project> option: one systemd service per project
templates/<nixos*>/main.tf          uploads the image and creates the template
templates/windows/README.md         manual steps for the Windows template
modules/ri-site                     Proxmox host settings (node, storages, network)
modules/ri-vm                       server VM: clone of a template
modules/ri-nixos-template           template VM from an uploaded image
scripts/tofu.sh                     runs tofu in one folder: encryption + state backend
scripts/tofu-all.sh                 CI: plan/apply all servers, destroy deleted ones
flake.nix                           NixOS config per server + one image per NixOS template
.github/workflows/infra.yml         plan on PR; apply + NixOS deploy when run on main
.github/workflows/nixos-template.yml  build a NixOS image and create/replace its template
.github/workflows/deploy-app.yml    called by app repos: reload a Compose project
```

The folder name is the VM name and the NixOS host name. Each server and template folder is its
own OpenTofu root with its own state.

## How things flow

- **Add a server:** copy a server folder, set the template and sizes, add the IP to `ips.json`,
  open a PR. CI shows the plan. Running `infra` on `main` creates the VM (clone of the template,
  IP and hostname through cloud-init), then runs `nixos-rebuild switch` on every NixOS server.
- **Remove a server:** delete the folder and its IP. CI finds the deleted folder by comparing with
  the base commit and destroys the VM from a worktree of that commit.
- **Deploy an app:** the app repo pushes its image under the same tag, then calls
  `deploy-app.yml` with `host` and `project`. It runs `systemctl reload compose-<project>`, which
  pulls and recreates only the changed containers.
- **NixOS template:** the `nixos-template` workflow builds a qcow2 image on the runner (KVM),
  uploads it through the Proxmox API (`import` content type) and creates the template VM. A new
  image has a new file name (Nix hash), which replaces the template. Servers are full clones and
  are not affected.
- **OS updates:** update `flake.lock`, merge, run `infra`. Every NixOS server gets the new system.
- **State:** stored encrypted (OpenTofu state encryption, pbkdf2 + AES-GCM) in a separate private
  repo through `terraform-backend-git`, which also locks it with a `locks/...` branch. CI reaches
  that repo with a deploy key.

## Decisions worth a look

- **Per-folder OpenTofu roots** instead of one root: all files of a server live in one folder.
  Encryption and backend are set in `tofu.sh`, so a server's `main.tf` is one module call. Cost:
  one `init` per server per run.
- **Hardware settings are always set explicitly** from `template.json` (`bios`, `machine`,
  `operating_system`). The provider keeps the template's values on clone, but on later plans
  compares them with its own defaults and would "fix" a Windows UEFI VM back to SeaBIOS.
- **Template replacement via `replace_triggered_by`:** the provider never re-imports the disk of
  an existing VM.
- **NixOS-ness by name:** a template is NixOS when its name contains `nixos`. The plan fails if a
  NixOS server has no `configuration.nix`, if a non-NixOS server has one, or if
  `configuration.nix` imports another template's `base.nix` (plain text check).
- **Compose reloads instead of restarts:** `reloadTriggers` on the project folder, so a change
  recreates only the changed containers. Projects are copied into the Nix store (`"${path}"`),
  otherwise the unit would point at a path on the CI runner.
- **Ballooning on** (`floating = dedicated`), so Proxmox shows real guest memory use.
- **Shrinking a disk is blocked at plan time:** `tofu-all.sh` saves each plan, compares old and new
  disk sizes in it, and applies exactly that saved plan.
- **Exact provider version (bpg/proxmox 0.125.1)** instead of lock files, because there is one
  root per folder.

## Verified

Without a real Proxmox, GitHub or NetBird:

- OpenTofu: `fmt`, `validate` and plans for NixOS and Windows servers and for the template, with
  the real provider. All plan-time checks fire as expected (duplicate IP, missing IP, unknown
  template, `configuration.nix` rules, disk shrink).
- State: encryption with special characters in the passphrase, wrong passphrase rejected. The git
  backend was tested end to end against a local git server: storing, locking (a second run fails
  while the first holds the lock), destroying a deleted server, `MIGRATE=1`.
- NixOS: every server config and template image evaluates. Compose units checked for one and
  for two projects on one server.
- Workflows: `actionlint` passes.

In real runs so far: the image build on GitHub (after a file-name fix in the qcow2 step), and
creating and deploying a server.

## Not verified / open

- Private registry images: the VMs have no registry login. Needs a secrets solution (sops-nix or
  agenix).
- Security: CI and every app repo use one root SSH key for all VMs.
- Ports published by Docker bypass the NixOS firewall.
- Every `infra` run deploys every NixOS server and downloads the full system on the runner. Two
  small fixes are described in the README ("Known limitations").

