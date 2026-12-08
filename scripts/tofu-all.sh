#!/usr/bin/env bash
# CI entry point: ./scripts/tofu-all.sh plan|apply <base-commit>
# Plans or applies every server, and destroys the VMs of servers deleted since <base-commit>.
set -euo pipefail

action=$1
base=$2
if [[ $action == apply ]]; then
  destroy=(destroy -auto-approve -input=false)
else
  destroy=(plan -destroy -input=false)
fi

# Proxmox cannot shrink disks, and the provider only finds out half-way through apply.
shrunk_disks='
  .resource_changes[]
  | select(.type == "proxmox_virtual_environment_vm" and .change.before != null and .change.after != null)
  | (.change.before.disk | map({(.interface): .size}) | add) as $old
  | .change.after.disk[]
  | select(.size < ($old[.interface] // 0))
  | "\(.interface): \($old[.interface]) GiB -> \(.size) GiB"'

for tf in servers/*/main.tf; do
  dir=$(dirname "$tf")
  echo "::group::$dir"
  scripts/tofu.sh "$dir" plan -input=false -out=tfplan
  shrunk=$(scripts/tofu.sh "$dir" show -json tfplan | jq -r "$shrunk_disks")
  if [[ -n $shrunk ]]; then
    echo "::error::$dir: disks cannot be made smaller (${shrunk//$'\n'/, })"
    exit 1
  fi
  if [[ $action == apply ]]; then
    scripts/tofu.sh "$dir" apply -input=false tfplan
  fi
  echo "::endgroup::"
done

# A deleted server takes its state file with it, so destroy it from a checkout of the old commit.
removed=$(git diff --name-only --diff-filter=D "$base" HEAD -- 'servers/*/main.tf' | xargs -rn1 dirname)
[[ -z $removed ]] && exit 0
old=$(mktemp -d)
git worktree add -q --detach "$old" "$base"
for dir in $removed; do
  echo "::group::destroy $dir"
  scripts/tofu.sh "$old/$dir" "${destroy[@]}"
  echo "::endgroup::"
done
git worktree remove --force "$old"
