# SPDX-License-Identifier: GPL-3.0-or-later
# Copied from https://github.com/metaspace/run-kernel
# Original from Andreas Hindborg <a.hindborg@kernel.org>

{
  description = "A trivial system expression for a kernel built from a tree";
  inputs = { nixpkgs.url = "nixpkgs/nixos-26.11"; };

  outputs = { self, nixpkgs, ... }:
  let
    pkgs = nixpkgs.legacyPackages.x86_64-linux;
    system = self.nixosConfigurations.vm.config.system.build.toplevel;
  in {
    # Fill each @mark@ of the units with a store path, which only the
    # build knows.
    packages.x86_64-linux.default = pkgs.runCommandLocal "kbuild" { } ''
      mkdir $out
      ln -s ${system} $out/system
      for unit in ${self}/*.service ${self}/*.socket; do
        substitute $unit $out/$(basename $unit) \
          --subst-var-by system ${system} \
          --subst-var-by params "$(<${system}/kernel-params)" \
          --subst-var-by qemu ${pkgs.qemu_kvm} \
          --subst-var-by virtiofsd ${pkgs.virtiofsd} \
          --subst-var-by socat ${pkgs.socat} \
          --subst-var-by systemd ${pkgs.systemd}
      done
    '';

    # What the kernel tasks run. A task's unit gets the shell's PATH and
    # none of the variables a Nix shell hands its compiler, so the
    # compiler's wrapper names the libraries itself: libelf for objtool,
    # and libcrypto for a configuration that signs modules.
    devShells.x86_64-linux.default = pkgs.mkShellNoCC {
      packages = [
        (pkgs.gcc.overrideAttrs (old: {
          postFixup = old.postFixup + ''
            echo "-idirafter ${pkgs.elfutils.dev}/include" \
              "-idirafter ${pkgs.openssl.dev}/include" >>$out/nix-support/cc-cflags
            echo "-L${pkgs.elfutils.out}/lib" \
              "-L${pkgs.openssl.out}/lib" >>$out/nix-support/cc-ldflags
          '';
        }))
        pkgs.bc
        pkgs.bison
        pkgs.flex
        pkgs.perl
        # depmod, which modules_install runs
        pkgs.kmod
        # tasks/common/task calls compgen, which the shell's own bash lacks
        pkgs.bashInteractive
      ];
    };

    nixosConfigurations.vm = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [

        ({ pkgs, lib, modulesPath, ... }: {
          imports = [ (modulesPath + "/profiles/minimal.nix") ];
          options = { };
          config = {
            # Silence nix warning
            system.stateVersion = "26.11";

            # Silence missing root warning
            fileSystems."/" = lib.mkImageMediaOverride {
              fsType = "tmpfs";
              options = [ "mode=0755" ];
            };

            # Mount the host's store, which virtiofsd shares with the tag "store"
            fileSystems."/nix/store" = {
              device = "store";
              fsType = "virtiofs";
              options = [ "ro" ];
            };

            # Mount the modules of the tree's kernel, which a second
            # virtiofsd shares with the tag "modules". The initrd mounts
            # them, so they are there when udev first asks for a driver.
            fileSystems."/lib/modules" = {
              device = "modules";
              fsType = "virtiofs";
              options = [ "ro" ];
              neededForBoot = true;
            };

            # The kernel that boots is the tree's, with the drivers that
            # mount the two shares built in. The modules of nixpkgs' kernel
            # do not fit it, so the initrd takes none of the default ones.
            boot.initrd.includeDefaultModules = false;

            # Disable early boot remount
            systemd.services.systemd-remount-fs.enable = lib.mkForce false;

            # Disable Grub
            boot.loader.grub.enable = false;

            networking.hostName = "";

            # Ensure DNS resolv works
            networking.networkmanager.enable = true;
            networking.resolvconf.enable = true;

            # The system is static.
            users.mutableUsers = false;

            # Empty password for root
            users.users.root.initialHashedPassword = "";

            # Log in root automatically
            services.getty.autologinUser = "root";

            # Disable the oom killer
            systemd.oomd.enable = false;

            # Disable firewall
            networking.firewall.enable = false;

            # The system cannot be rebuilt
            nix.enable = false;

            # No logical volume management
            services.lvm.enable = false;

            # Enable ssh and allow root login without password
            services.sshd.enable = true;
            services.openssh.settings.PermitRootLogin = "yes";
            services.openssh.settings.PermitEmptyPasswords = "yes";
            security.pam.services.sshd.allowNullPassword = true;

            environment.systemPackages = [ pkgs.coreutils pkgs.python3 pkgs.wget ];
          };
        })
      ];
    };
  };
}
