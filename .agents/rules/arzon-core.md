---
trigger: always_on
description: Regras centrais do setup NixOS + Hyprland + Quickshell + Neovim 0.12 (arzon130).
---

# Regras Centrais — `arzon130`

## Mapa Real do Repositório (`~/arzon130/`)
- `flake.nix`: Flake NixOS `26.05` (`nixosConfigurations.arzon130` e `homeConfigurations.arzon130`).
- `hosts/arzon130/configuration.nix` e `hosts/arzon130/hardware-configuration.nix`: sistema base NixOS (`hostname = nixos`).
- `modules/nixos/`: módulos de sistema (`gtk-overlay.nix`, `performance.nix`, `tailscale.nix`).
- `modules/home/home.nix`: configuração Home Manager + symlinks mutáveis via `config.lib.file.mkOutOfStoreSymlink`.
- `modules/home/packages.nix`: pacotes de usuário (CLI, apps, LSPs, formatadores e `tree-sitter`/`gcc`).
- `modules/home/quickshell.nix` e `modules/home/hypr-plugins.nix`: runtime do Quickshell e plugins Hyprland.
- `modules/home/dots/`: configs mutáveis (`alacritty`, `fastfetch`, `hypr`, `nautilus`, `nvim`, `quickshell`, `rofi`, `wal`).
- `modules/home/dots/quickshell/scripts/apply-palette.sh`: motor unificado de paleta Material 3 (Wallpaper Dynamic via `matugen` + Fixed Schemes).

## Protocolo de Exploração (Economia de Contexto)
- Sempre localize linhas, símbolos e arquivos com `grep -n` / `grep -rn` ou `find` **antes** de abrir arquivos grandes.
- Leia apenas os trechos relevantes; nunca carregue arquivos inteiros sem necessidade.
- Em edições múltiplas, agrupe leituras e alterações independentes em paralelo.

## Arquitetura Híbrida NixOS
- **Binários declarativos:** CLI, LSPs, formatadores e ferramentas de sistema entram em `modules/home/packages.nix`.
- **Validação obrigatória de atributo Nix:** antes de adicionar qualquer pacote em `.nix`, valide o nome exato no `nixpkgs` da flake:
  ```bash
  nix eval --impure --raw --expr '(builtins.getFlake "/home/arzon130/arzon130").inputs.nixpkgs.legacyPackages.x86_64-linux.<attr>.name'
  ```
- **Configs mutáveis:** ficam em `modules/home/dots/<app>/` e são linkadas em `modules/home/home.nix` com `mkOutOfStoreSymlink` (`xdg.configFile."<app>"` ou `home.file.".config/<app>"`) para aplicar edições ao vivo sem rebuild.
- **Estado em runtime:** caches e estados voláteis vão para `~/.cache/arzon/` e `~/.local/state/arzon/` (nunca sujar arquivos rastreados no repo).

## Identidade Visual & Idioma
- **Modo escuro nativo**, estética **Material 3 Expressive** com superfícies translúcidas/vidro coerentes com o blur do Hyprland e cantos arredondados.
- Sempre que um app suportar cores customizadas, integrar ao `modules/home/dots/quickshell/scripts/apply-palette.sh` com escrita atômica (`write_file_atomic`) e fallback dark seguro.
- **UI 100% em inglês** em todo texto visível do Quickshell e Neovim (rótulos, menus, notificações, descrições de keymaps). Respostas e documentação interna para o usuário em português técnico direto.

## Limites Operacionais Invioláveis
- **NUNCA** executar `nh os switch`, `nh home switch`, `nixos-rebuild`, `sudo`, `git commit` ou `git push`.
- Sempre validar alterações localmente (`nix-instantiate --parse`, `bash -n`, `qs-lint.sh`, boot headless) antes de encerrar.
- Ao final de cada tarefa, entregar os comandos exatos prontos para o usuário aplicar e testar ao vivo.
