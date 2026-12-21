{ config, pkgs, inputs, ... }:

{
  # === Imports ===
  imports = [
    ./hardware-configuration.nix
  ];

  # === Bootloader & Initrd ===
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.timeout = 1;
  boot.initrd.systemd.enable = true;

  # CachyOS kernel (Zen 3 / x86-64-v3 + Clang ThinLTO)
  boot.kernelPackages = inputs.nix-cachyos-kernel.legacyPackages.x86_64-linux.linuxPackages-cachyos-latest-lto-x86_64-v3;

  # === Networking & Host ===
  networking.hostName = "nixos";
  networking.networkmanager.enable = true;

  # Never block boot waiting for network-online targets
  systemd.services.NetworkManager-wait-online.enable = false;
  systemd.network.wait-online.enable = false;

  # Prevent USB Wi-Fi driver teardown (wlp2s0f0u8i2) from stalling shutdown for 25s
  systemd.services.wpa_supplicant.serviceConfig.TimeoutStopSec = "3s";
  systemd.services.NetworkManager.serviceConfig.TimeoutStopSec = "4s";

  # === Systemd & Session Shutdown Timeouts ===
  systemd.settings.Manager = {
    DefaultTimeoutStopSec = "5s";
  };

  systemd.user.extraConfig = ''
    DefaultTimeoutStopSec=5s
  '';

  services.logind.settings.Login.KillUserProcesses = true;

  # === Timezone & Locale ===
  time.timeZone = "America/Fortaleza";

  # System UI in English while preserving Brazilian regional formatting
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "pt_BR.UTF-8";
    LC_IDENTIFICATION = "pt_BR.UTF-8";
    LC_MEASUREMENT = "pt_BR.UTF-8";
    LC_MONETARY = "pt_BR.UTF-8";
    LC_NAME = "pt_BR.UTF-8";
    LC_NUMERIC = "pt_BR.UTF-8";
    LC_PAPER = "pt_BR.UTF-8";
    LC_TELEPHONE = "pt_BR.UTF-8";
    LC_TIME = "pt_BR.UTF-8";
  };

  # === Display, Desktop & Input ===
  services.displayManager.ly.enable = true;
  services.desktopManager.gnome.enable = true;

  services.xserver = {
    enable = true;
    windowManager.bspwm.enable = true;

    # Brazilian ABNT2 keyboard layout for X11
    xkb = {
      layout = "br";
      variant = "";
    };
  };

  # Touchpad/pointer input and virtual console ABNT2 keymap
  services.libinput.enable = true;
  console.keyMap = "br-abnt2";

  # Allow i3lock (X11) and hyprlock (Wayland) to authenticate via PAM
  security.pam.services.i3lock.enable = true;
  security.pam.services.hyprlock = {};

  # === Audio (PipeWire) ===
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # === Bluetooth, I2C (DDC/CI) & USB Mode Switching ===
  hardware.i2c.enable = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };
  services.blueman.enable = true;

  # Switch Realtek adapter from CD-ROM mode (0bda:1a2b) to Bluetooth/Wi-Fi mode (0bda:b851 / hci0)
  hardware.usb-modeswitch.enable = true;
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="0bda", ATTR{idProduct}=="1a2b", RUN+="${pkgs.usb-modeswitch}/bin/usb_modeswitch -K -v 0bda -p 1a2b"
  '';

  # === Printing & Remote Access ===
  services.printing.enable = true;
  services.tailscale.enable = true;
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true;
  };

  # === Users ===
  users.users."arzon130" = {
    isNormalUser = true;
    description = "ARZON130";
    shell = pkgs.zsh;
    extraGroups = [ "networkmanager" "wheel" "i2c" "video" ];
    packages = with pkgs; [ ];
  };

  # === System Programs & Packages ===
  programs.zsh.enable = true;

  programs.nh = {
    enable = true;
    flake = "/home/arzon130/arzon130";
    clean = {
      enable = true;
      extraArgs = "--keep-since 7d --keep 5";
    };
  };

  programs.gpu-screen-recorder.enable = true;

  programs.firefox.enable = true;

  programs.kdeconnect.enable = true;

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  programs.gamescope = {
    enable = true;
    capSysNice = false;
  };

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    gamescopeSession.enable = true;
  };

  environment.systemPackages = with pkgs; [
    helix
    tmux
    deadlock-mod-manager
    home-manager
  ];

  # === Nix & State Version ===
  nixpkgs.config.allowUnfree = true;
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
    substituters = [ "https://cache.lantian.pub/lantian" ];
    trusted-public-keys = [ "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ=" ];
  };

#  nix.gc = {
 #   automatic = true;
  #  dates = "weekly";
   # options = "--delete-older-than 14d";
  #};

  # Preserve initial NixOS state version for stateful data compatibility
  system.stateVersion = "26.05";

  services.flatpak.enable = true;

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config = {
      common.default = pkgs.lib.mkDefault "*";
      hyprland.default = [ "hyprland" "gtk" ];
    };
  };
programs.obs-studio = {
    enable = true;
    enableVirtualCamera = true;
    plugins = with pkgs.obs-studio-plugins; [
      obs-vaapi
      obs-pipewire-audio-capture
      obs-vkcapture
    ];
  };
}

