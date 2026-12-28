# Runtime do Quickshell (Qt6 QML/SVG/Wayland) sem overlays globais no nixpkgs.
# Cria wrapper com plugins Qt6, liga `~/.config/quickshell` via symlink mutável
# e instala `matugen` e `cava` para paleta Material 3 e visualizador de áudio.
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
          pkgs.fd
        ]}" \
        --set-default QT_WAYLAND_DISABLE_WINDOWDECORATION 1 \
        --set-default QT_WAYLAND_FRAME_CALLBACK_TIMEOUT 0
    '';
  };
in
{
  xdg.configFile."arzon/shell-mode".text = "quickshell\n";

  home.file.".config/quickshell".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/quickshell";

  home.packages = [
    quickshellWrapped
    pkgs.matugen
    pkgs.cava
  ];
}
