# Módulo NixOS de desempenho para desktop 180Hz e gaming (Ryzen 7 5700X + Radeon RX 7600).
# Configura zram zstd, Mesa/RADV/VA-API, GameMode, PipeWire sem xruns, sysctl BBR/VM e oomd.
{ ... }:

{
  # === Compressed In-RAM Swap (16 GB RAM + Ryzen 7 5700X) ===
  # zstd gives ~30-40% higher compression ratio than lzo-rle on Zen 3 with negligible CPU cost,
  # keeping browser/Vesktop pages in RAM longer before spilling to NVMe swap during gaming.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
    priority = 100;
  };

  # Periodic NVMe TRIM for Kingston NV3
  services.fstrim.enable = true;

  # === AMD Radeon RX 7600 (Navi 33) Graphics Stack ===
  # Explicit 64-bit & 32-bit Mesa/RADV/VA-API + early KMS in initrd
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };
  hardware.amdgpu.initrd.enable = true;

  # === GameMode (Per-Game CPU Performance Governor & Renice) ===
  # Triggered on-demand via `gamemoderun %command%`; no Hyprland hooks so Quickshell Game Mode never conflicts.
  programs.gamemode = {
    enable = true;
    enableRenice = true;
    settings = {
      general = {
        renice = 10;
        ioprio = 0;
        desiredgov = "performance";
        inhibit_screensaver = 1;
      };
    };
  };

  # Guarantee high open-file descriptor limits for Wine/Proton esync & fsync
  security.pam.loginLimits = [
    {
      domain = "@wheel";
      type = "soft";
      item = "nofile";
      value = "524288";
    }
    {
      domain = "@wheel";
      type = "hard";
      item = "nofile";
      value = "524288";
    }
  ];

  # === PipeWire Low-Latency / Zero-Xrun Tuning ===
  # Prevents sub-256 quantum drops (xruns/crackles under heavy game+browser+Vesktop load)
  # while keeping ~5.3ms minimum audio latency and preserving 48 kHz gpu-screen-recorder capture.
  services.pipewire.extraConfig = {
    pipewire."92-low-latency" = {
      "context.properties" = {
        "default.clock.rate" = 48000;
        "default.clock.allowed-rates" = [ 44100 48000 96000 ];
        "default.clock.quantum" = 1024;
        "default.clock.min-quantum" = 256;
        "default.clock.max-quantum" = 2048;
      };
    };
    pipewire-pulse."92-low-latency" = {
      "pulse.properties" = {
        "pulse.min.req" = "256/48000";
        "pulse.default.req" = "1024/48000";
        "pulse.min.quantum" = "256/48000";
        "pulse.max.quantum" = "2048/48000";
      };
    };
  };

  # Ensure BBR congestion control module is loaded before sysctl applies
  boot.kernelModules = [ "tcp_bbr" ];

  # Desktop, 180Hz gaming & low-latency network/VM tuning
  boot.kernel.sysctl = {
    # Network: BBR + fq cuts bufferbloat & jitter in online games; MTU probing avoids SSH/VPN stalls
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_mtu_probing" = 1;

    # Gaming / Proton / Anti-Cheat VM limits & stutter prevention
    "vm.max_map_count" = 2147483642;
    "kernel.split_lock_mitigate" = 0;
    "vm.compaction_proactiveness" = 0;

    # Memory & writeback: tune for zstd zram + NVMe without evicting hot game shader/asset caches
    "vm.swappiness" = 80;
    "vm.vfs_cache_pressure" = 50;
    "vm.page-cluster" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.dirty_background_bytes" = 67108864;
    "vm.dirty_bytes" = 268435456;
    "vm.dirty_writeback_centisecs" = 1500;
  };

  # Restrict systemd-oomd kills strictly to user app.slice so Hyprland (session.slice) survives RAM spikes
  systemd.oomd = {
    enable = true;
    enableRootSlice = false;
    enableSystemSlice = false;
    enableUserSlices = false;
  };

  systemd.user.slices."app" = {
    overrideStrategy = "asDropin";
    sliceConfig = {
      ManagedOOMMemoryPressure = "kill";
    };
  };
}
