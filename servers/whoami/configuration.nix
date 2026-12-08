# Example server. Copy this directory to servers/<name>/ and add the name to servers/ips.json.
{
  # Must match `template` in main.tf.
  imports = [ ../../templates/nixos/base.nix ];

  virtualisation.oci-containers.containers.app = {
    image = "traefik/whoami:latest";
    ports = [ "80:80" ];
    # The app's CI pushes a new image under the same tag and restarts docker-app.service.
    pull = "always";
  };

  networking.firewall.allowedTCPPorts = [ 80 ];
}
