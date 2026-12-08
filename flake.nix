{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { nixpkgs, ... }:
    let
      lib = nixpkgs.lib;
      nixos =
        modules:
        lib.nixosSystem {
          system = "x86_64-linux";
          inherit modules;
        };
      dirs =
        path: pred:
        lib.attrNames (lib.filterAttrs (n: t: t == "directory" && pred n) (builtins.readDir path));
      # Same rule as modules/ri-vm: a template is NixOS when its name contains "nixos".
      templates = dirs ./templates (lib.hasInfix "nixos");
      # Servers on a NixOS template have a configuration.nix that imports their template's base.nix.
      servers = dirs ./servers (name: builtins.pathExists ./servers/${name}/configuration.nix);
    in
    {
      nixosConfigurations = lib.genAttrs servers (name: nixos [ ./servers/${name}/configuration.nix ]);

      # One Proxmox image per NixOS template: nix build .#<template>
      packages.x86_64-linux = lib.genAttrs templates (
        name:
        (nixos [
          ./templates/${name}/base.nix
          { proxmox.qemuConf.name = name; }
        ]).config.system.build.VMA
      );
    };
}
