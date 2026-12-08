# Example server. Copy this directory to servers/<name>/ and add the name to servers/ips.json.
{
  # Must match `template` in main.tf.
  imports = [ ../../templates/nixos/base.nix ];

  # One entry per project in compose/. Ports published by Compose are reachable without opening
  # them in networking.firewall: Docker adds its own iptables rules in front of the firewall.
  ri.compose.whoami = ./compose/whoami;
}
