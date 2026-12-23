{ ... }:

{
  # Compressed in-RAM swap (low fault latency with lzo-rle, capped at 50% RAM)
  zramSwap = {
    enable = true;
    algorithm = "lzo-rle";
    memoryPercent = 50;
    priority = 100;
  };

  # Ensure BBR congestion control module is loaded before sysctl applies
  boot.kernelModules = [ "tcp_bbr" ];

  # Desktop, 180Hz gaming & low-latency network/VM tuning
  boot.kernel.sysctl = {
    # Network: BBR + fq cuts bufferbloat & jitter in online games; MTU probing avoids SSH/VPN stalls
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_mtu_probing" = 1;

    # Memory & writeback: tune for zram and cap dirty page flush bursts to avoid I/O micro-stutters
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
