{ config, lib, pkgs, ... }:

let
  # Lightweight wrapper adding Qt6 QML/imageformat plugins to pkgs.quickshell
  # without touching nixpkgs.overlays (zero recompilation).
  quickshellWrapped = pkgs.symlinkJoin {
    name = "quickshell-arzon-${pkgs.quickshell.version}";
    paths = [ pkgs.quickshell ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/quickshell \
        --prefix QML_IMPORT_PATH : "${lib.makeSearchPath "lib/qt-6/qml" [
          pkgs.qt6.qt5compat
          pkgs.qt6.qtdeclarative
          pkgs.qt6.qtsvg
        ]}" \
        --prefix QML2_IMPORT_PATH : "${lib.makeSearchPath "lib/qt-6/qml" [
          pkgs.qt6.qt5compat
          pkgs.qt6.qtdeclarative
          pkgs.qt6.qtsvg
        ]}" \
        --prefix QT_PLUGIN_PATH : "${lib.makeSearchPath "lib/qt-6/plugins" [
          pkgs.qt6.qtimageformats
          pkgs.qt6.qtsvg
          pkgs.qt6.qtwayland
        ]}" \
        --prefix PATH : "${lib.makeBinPath [
          pkgs.libqalculate
          pkgs.fd
        ]}" \
        --set-default QT_WAYLAND_DISABLE_WINDOWDECORATION 1 \
        --set-default QT_WAYLAND_FRAME_CALLBACK_TIMEOUT 0
    '';
  };
in
{
  options.arzon.shell = lib.mkOption {
    type = lib.types.enum [ "eww" "quickshell" ];
    default = "eww";
    description = "Active Wayland desktop shell managed for user session.";
  };

  config = lib.mkMerge [
    # Always expose the active shell mode file and out-of-store symlink so
    # QML development & live testing work cleanly without colliding with ~/.config/hypr.
    {
      xdg.configFile."arzon/shell-mode".text = "${config.arzon.shell}\n";

      home.file.".config/quickshell".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/quickshell";
    }

    (lib.mkIf (config.arzon.shell == "quickshell") {
      home.packages = [
        quickshellWrapped
        pkgs.matugen
        pkgs.cava
        pkgs.libqalculate
        pkgs.fd
      ];
    })
  ];
}
