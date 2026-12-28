# Módulo NixOS de live-reload para CSS de usuário em GTK3 e GTK4.
# Aplica patches via `system.replaceDependencies` para evitar recompilar apps dependentes.
{ pkgs, ... }:

let
  gtk3Patched = pkgs.gtk3.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./patches/gtk3-user-css-live-reload.patch
    ];
  });

  gtk4Patched = pkgs.gtk4.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./patches/gtk4-user-css-live-reload.patch
    ];
  });
in
{
  # Compila apenas gtk3 e gtk4 com live reload e substitui no closure final,
  # evitando recompilar Firefox, Electron, WebKitGTK, QtWebEngine e GNOME.
  system.replaceDependencies.replacements = [
    {
      original = pkgs.gtk3;
      replacement = gtk3Patched;
    }
    {
      original = pkgs.gtk4;
      replacement = gtk4Patched;
    }
  ];
}
