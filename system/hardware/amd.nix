{
  config,
  pkgs,
  lib,
  ...
}: let
  autofdo-kernel = pkgs.cachyosKernels.linux-cachyos-rc-lto.override (old: {
    autofdo = ../../kernel.afdo;
    processorOpt = "zen4";
  });

  autofdo-profile = pkgs.writeScriptBin "autofdo-profile" ''
    #!${pkgs.runtimeShell}
    WORKING_DIR=$(mktemp -d)
    sudo sh -c "echo 0 > /proc/sys/kernel/kptr_restrict"
    sudo sh -c "echo 0 > /proc/sys/kernel/perf_event_paranoid"

    perf record -e cpu/event=0xc4,umask=0x0,name=br_inst_retired.taken/ -a -N -b -c 500009 -o $WORKING_DIR/kernel.data -- time sh -c "nix build nixpkgs#linux_xanmod_latest --rebuild --log-format internal-json -v |& nom --json"

    ${pkgs.llvm}/bin/llvm-profgen --kernel --binary=${config.boot.kernelPackages.kernel.dev}/vmlinux --perfdata=$WORKING_DIR/kernel.data -o /home/cassandra/src/github.com/cassandracomar/nix-config/kernel.afdo
  '';

  kernelModuleLLVMOverride = kernelPackages_:
    kernelPackages_.extend (
      _final: prev:
        lib.mapAttrs (
          n: v:
            if
              builtins.elem "LLVM=1" kernelPackages_.kernel.commonMakeFlags
              && !(builtins.elem n ["kernel"])
              && lib.isDerivation v
              && ((v.overrideAttrs or null) != null)
            then
              v.overrideAttrs (old: {
                makeFlags = (old.makeFlags or []) ++ kernelPackages_.kernel.commonMakeFlags;
                postPatch =
                  (
                    if (old.postPatch or null) == null
                    then ""
                    else old.postPatch
                  )
                  + ''
                    if [ -f Makefile ]; then
                      substituteInPlace Makefile --replace "gcc" "cc"
                    fi
                  '';
              })
            else v
        )
        prev
    );
  corefreq = config.boot.kernelPackages.corefreq.overrideAttrs (old: {
    version = "2.1.2";
    src = pkgs.fetchFromGitHub {
      owner = "cyring";
      repo = "CoreFreq";
      tag = "2.1.2";
      sha256 = "sha256-nCkQ03/h3uP0KcX1sTaOdaB1Eh9tBZgLnJu8AoRAa04=";
    };
    patches = [../../packages/corefreq-fix.patch];
    makeFlags =
      (old.makeFlags or [])
      ++ [
        "CORE_COUNT=1024"
        "-j"
      ];
  });
in {
  boot.initrd.availableKernelModules = ["nvme" "xhci_pci" "uas" "usbhid" "sd_mod" "sdhci_pci"];
  boot.initrd.kernelModules = [];
  boot.kernelModules = ["amd_pstate" "kvm_amd" "cpuid" "i2c-dev" "zenpower" "corefreqk"];
  boot.kernelParams = ["amdgpu.backlight=0" "acpi_backlight=video" "initcall_blacklist=acpi_cpufreq_init" "amd_pstate=active" "usbcore.autosuspend=-1" "amdgpu.gpu_recovery=1" "amdgpu.lockup_timeout=5000,60000,5000,5000"];
  boot.kernelPackages = lib.mkForce (kernelModuleLLVMOverride (pkgs.mkCachyPackageSet autofdo-kernel));
  boot.extraModulePackages = with config.boot.kernelPackages; [corefreq];

  boot.kernelPatches = [
    {
      name = "lact-max-clocks";
      patch = pkgs.fetchpatch {
        url = "https://gitlab.com/fpsflow/power_limit_removal/-/raw/main/highest_clocks.patch";
        sha256 = "sha256-nbtUv7ty36xqdIDvBJAPh/2Bl92oYZdTkSwp0ctPhPI=";
      };
    }
  ];

  environment.systemPackages = with pkgs; [lact perf autofdo-profile];
  programs.corefreq = {
    enable = true;
    package = corefreq;
  };
  services.xserver.deviceSection = ''Option "TearFree" "true"'';
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_lavd";
    package = pkgs.scx.rustscheds;
  };

  powerManagement.cpuFreqGovernor = pkgs.lib.mkDefault "powersave";
  services.auto-epp = {
    enable = true;
    settings.Settings = {
      epp_state_for_AC = "balance_performance";
      epp_state_for_BAT = "balance_performance";
    };
  };

  services.lact = {
    enable = true;
  };
  hardware.amdgpu = {
    opencl.enable = true;
    overdrive.enable = true;
    initrd.enable = false;
  };
}
