# Runs Docker Compose projects as systemd services: ri.compose.<project> = ./compose/<project>;
# Each project is a directory with a compose.yml (plus any .env or config files it references).
# Several unrelated projects can share one server.
{
  config,
  lib,
  ...
}:
let
  docker = "${config.virtualisation.docker.package}/bin/docker";
in
{
  options.ri.compose = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    default = { };
    description = "Compose projects to run, by project name.";
  };

  config.systemd.services = lib.mapAttrs' (
    name: path:
    let
      # Interpolating copies the project into the Nix store, so the VM gets it too.
      dir = "${path}";
    in
    lib.nameValuePair "compose-${name}" {
      wantedBy = [ "multi-user.target" ];
      after = [ "docker.service" ];
      requires = [ "docker.service" ];
      # A changed project is reloaded, not restarted: `up` only recreates the containers that changed.
      reloadTriggers = [ dir ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        WorkingDirectory = dir;
        ExecStart = "${docker} compose -p ${name} up -d --remove-orphans";
        # App deploys reload the service to fetch images pushed under the same tag.
        ExecReload = "${docker} compose -p ${name} up -d --remove-orphans --pull always";
        ExecStop = "${docker} compose -p ${name} down";
      };
    }
  ) config.ri.compose;
}
