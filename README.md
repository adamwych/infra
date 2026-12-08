# Proxmox infra

OpenTofu creates NixOS or Windows Server VMs on Proxmox. On NixOS VMs, NixOS runs each
server's apps as Docker Compose projects.
GitHub Actions does all changes. It reaches Proxmox and the VMs through NetBird.

```
servers/<name>/main.tf             VM: template, IP, cores, memory, disk
servers/<name>/configuration.nix   NixOS only: system config, lists the Compose projects
servers/<name>/compose/<project>/  NixOS only: one Compose project (compose.yml and config files, no secrets)
templates/<name>/template.json     template VM ID and the hardware it needs
templates/<nixos*>/base.nix        NixOS template config, imported by its servers
templates/<nixos*>/main.tf         uploads the image and creates the template (nixos-template workflow)
modules/ri-site/main.tf            Proxmox host settings (node, storage, network)
```

The directory name is the VM name. Each server has its own state, stored encrypted in a separate
state repo (`servers/<name>.json`) through [terraform-backend-git](https://github.com/plumber-cd/terraform-backend-git),
which also locks it while a run uses it. `scripts/tofu.sh` sets this up.

## Add a server

1. Copy `servers/whoami/` to `servers/<name>/`. In `main.tf`, set `template` (a directory in
   `templates/`), `ip`, `cores`, `memory` and `disk`. Keep `ip` a plain string: CI reads it
   from the file. The plan fails if an IP is used twice; `rg 'ip\s*=' servers` lists the IPs in use.
2. NixOS: put each app in `compose/<project>/compose.yml` and list it in `configuration.nix`
   as `ri.compose.<project> = ./compose/<project>;`. A server can run several unrelated
   projects, which saves resources for small services. The `imports` line must point to the same
   template as `main.tf`. Windows: delete `configuration.nix` and `compose/`.
3. Open a PR. CI shows the plan. On merge, CI creates the VM and deploys NixOS to it.

Apply stops if a plan would replace a VM (this wipes its disk), for example after a change of
`template`. To do it anyway, run the `infra` workflow on `main` with `allow_replace`.

Each project runs as the systemd service `compose-<project>`. When its files change, the deploy
reloads it, and Compose recreates only the containers that changed.

To deploy a new image from the app repo, push it to the registry, then call `deploy-app.yml`
(see the comment at the top of that file). It reloads the project, which pulls the images again.

## Secrets

Files in `compose/` end up in the Nix store, which every user on the VM can read. List a
project's secret keys in `compose/<project>/.env.sample`, with empty values. Put each value in the
GitHub secret `<SERVER>_<PROJECT>_<KEY>` (upper case, `-` becomes `_`) in the `infra` environment.
On each `infra` run on `main`, CI writes them to `/var/lib/secrets/<project>.env` on the VM (root
only) and reloads the project if the file changed. A missing secret stops the deploy. The
project's systemd service loads the file, so `compose.yml` can use its values as `${VAR:?}` (`:?`
stops Compose if the value is missing). Deleting `.env.sample` leaves the file on the VM.

## One-time setup

1. Generate a CI SSH key. Put the public key into `templates/nixos/deploy-key.pub`.
2. Edit `modules/ri-site/main.tf` to match your Proxmox host and network.
3. In Proxmox, allow the "Import" content type on the `local` storage (Datacenter → Storage).
   Template images are uploaded there through the API.
4. Create two Proxmox API tokens. One for apply: besides managing VMs, it needs
   `Datastore.AllocateTemplate` on the `local` storage to upload template images. One for PR
   plans, read-only (`PVEAuditor` role).
5. In NetBird, make a reusable, ephemeral setup key for CI. Make the Proxmox network
   reachable through a network route.
6. Create a private state repo (e.g. `infra-state`) with a `main` branch and one commit (for
   example, tick "Add a README" when you create it). An empty repo fails with
   `remote repository is empty`. Add two SSH deploy keys to it: one with write access, one read-only.
7. Add these to GitHub. PR plans run the PR's code, so everything they can read is read-only;
   the write credentials are in an environment that only `main` can use.
   - Org level (app repos use `deploy-app.yml` with `secrets: inherit`): secrets `NETBIRD_SETUP_KEY`,
     `DEPLOY_SSH_KEY`; variable `NETBIRD_MANAGEMENT_URL` (only if you self-host NetBird).
   - Repo level: secrets `TOFU_STATE_PASSPHRASE` (16+ chars), `PROXMOX_VE_API_TOKEN` (read-only token),
     `STATE_REPO_SSH_KEY` (read-only deploy key); variables `PROXMOX_VE_ENDPOINT`,
     `PROXMOX_VE_INSECURE` (`true` for a self-signed cert), `STATE_REPO`
     (e.g. `git@github.com:<org>/infra-state.git`).
   - Environment `infra` (Settings → Environments), limited to the `main` branch: secrets
     `PROXMOX_VE_API_TOKEN` (apply token) and `STATE_REPO_SSH_KEY` (write deploy key). These
     override the repo-level secrets of the same name. Add required reviewers if applies
     should wait for approval.
8. Let other repos use this repo's workflows and actions: Settings → Actions → General → Access.
9. Run the `nixos-template` workflow (Actions tab). It builds the image, uploads it and creates
   the template. Run it again to update the template; existing servers are not affected.
10. Windows: make the template by hand, see `templates/windows/README.md`.

`PROXMOX_VE_API_TOKEN` must have the following format: <USER>@<REALM>!<TOKENID>=<TOKEN>

## Remove a server

Delete `servers/<name>/`, then merge.
CI destroys the VM, using the server as it was at the `last-applied` tag, which CI moves after
each successful apply. If an apply fails, the next one destroys it. Its (now empty) state stays
in the state repo.

## Run tofu locally

`scripts/tofu.sh servers/<name> plan` (any tofu command works). Install
[terraform-backend-git](https://github.com/plumber-cd/terraform-backend-git/releases), export the
same env vars as CI (`TOFU_STATE_PASSPHRASE`, `PROXMOX_VE_*`, `STATE_REPO`) and join NetBird. Git
access to the state repo uses your `ssh-agent`, or the key in `SSH_PRIVATE_KEY`.

A run that finds the state locked fails at once. If a run crashed and left a lock behind, remove
the lock branch (`locks/servers/<name>.json`) in the state repo.

## Known limitations

`template.json` is not validated. A missing key or a wrong value (e.g. a typo in `bios`) shows
up only as a tofu or provider error during plan or apply, or not at all. Typed checks would need
the settings moved into a tofu module, because tofu cannot pick a module source from a variable.

Every `infra` run on `main` runs `nixos-rebuild switch` on every NixOS server, even when nothing
changed. The VMs only receive missing files, so they are barely touched. But each run starts on
a fresh runner, which downloads the whole system (about 1–2 GB) from `cache.nixos.org` again.
Two small fixes, if this gets slow:

1. Skip unchanged servers: compare
   `nix eval --raw .#nixosConfigurations.<name>.config.system.build.toplevel.outPath`
   (no build needed) with `readlink /run/current-system` on the VM.
2. Build on the VM instead of the runner: add `--build-host root@<ip>` to `nixos-rebuild`.
   Each VM then downloads only the packages it is missing.
