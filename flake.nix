# SPDX-License-Identifier: copyleft-next-0.3.1
{
  description = "kdevops-ng: Linux kernel development and test automation";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    dagu.url = "github:Joelgranados/dagu?ref=bd8aec0f6c7ca2463366b97234809d70c7c969bd";
    kfragments.url = "github:Joelgranados/kfragments?ref=b2c5d44b6aaec164a2824416c7fc4051a14fdab5";
  };

  outputs =
    {
      self,
      nixpkgs,
      dagu,
      kfragments,
      ...
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      checkers = pkgs: import ./checks.nix { inherit pkgs self; };
    in
    {
      packages = forAllSystems (pkgs: {
        dagu = dagu.packages.${pkgs.stdenv.hostPlatform.system}.dagu;
        kfragments = kfragments.packages.${pkgs.stdenv.hostPlatform.system}.kfragments;
        monitors = pkgs.callPackage ./nix/monitors/package.nix { };
        kdops = pkgs.stdenv.mkDerivation {
          pname = "kdops";
          version = "0";
          src = ./.;
          # The build's bash has no compgen, which a task calls.
          dontPatchShebangs = true;
          installPhase = ''
            # These read the checkout outside tasks/.
            rm tasks/nix/develop tasks/qemu-system/shape \
              tasks/libguestfs/blktests-setup tasks/kvcache/install \
              tasks/{fio,replay,kvcache}/{prepare,record} \
              tasks/knix/{closure,closure-tree}
            rm --recursive tasks/knix/build
            mkdir --parents $out/bin $out/share/kdevops-ng
            cp --recursive kdops tasks $out/share/kdevops-ng
            ln --symbolic ../share/kdevops-ng/kdops $out/bin/kdops
          '';
        };
        kdops-dagu = pkgs.symlinkJoin {
          name = "kdops-dagu";
          paths = [
            self.packages.${pkgs.stdenv.hostPlatform.system}.kdops
            self.packages.${pkgs.stdenv.hostPlatform.system}.dagu
            self.packages.${pkgs.stdenv.hostPlatform.system}.kfragments
          ];
        };
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.kdops;
      });

      devShells = forAllSystems (pkgs: {
        # What another distribution's developer builds from a tree, the shell
        # has built.
        default = pkgs.mkShell {
          packages = [
            pkgs.bashInteractive
            pkgs.coreutils
            pkgs.systemd
            # ProxyCommand runs it by name but it is not in bin
            (pkgs.runCommand "systemd-ssh-proxy" { } ''
              mkdir --parents $out/bin
              ln --symbolic ${pkgs.systemd}/lib/systemd/systemd-ssh-proxy $out/bin
            '')
          ]
          ++ (checkers pkgs).packages
          ++ [
            pkgs.nix
            pkgs.less
            pkgs.util-linux
            self.packages.${pkgs.stdenv.hostPlatform.system}.dagu
            self.packages.${pkgs.stdenv.hostPlatform.system}.monitors
            pkgs.git-subrepo # Syncs vendor/
            pkgs.curl
            pkgs.dracut
            pkgs.jq
            pkgs.nvme-cli
            pkgs.qemu
            pkgs.virtiofsd
            pkgs.socat
            pkgs.openssh_gssapi
          ]
          # nixpkgs has libguestfs' appliance for x86 alone.
          ++ pkgs.lib.optional (pkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.libguestfs-appliance) pkgs.guestfs-tools;
        };
      });

      checks = forAllSystems (pkgs: (checkers pkgs).checks);

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
