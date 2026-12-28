---
name: check-bootstrap
description: >-
  Workflow /check-bootstrap ("teste do SSD formatado") para auditar reprodutibilidade
  do repositório NixOS arzon130, symlinks, atritos de flake/rebuild e sobrevivência
  sem ~/.cache/arzon ou ~/.local/state/arzon pré-existentes.
---

# Workflow `/check-bootstrap` — Auditoria "SSD Formatado"

> **Regra de segurança deste workflow:** esta é uma auditoria **somente leitura** por padrão. **NÃO** altere `flake.nix`, `hosts/arzon130/configuration.nix` nem `modules/home/home.nix` antes de apresentar o relatório e receber confirmação explícita do usuário sobre quais itens corrigir. **Nunca** execute `nh os switch`, `nh home switch`, `sudo`, `git commit` ou `git push`.

## Passos Obrigatórios

### 1. Auditoria de Estado do Repo e Symlinks
1. Rode `git -C ~/arzon130 status --short` e identifique arquivos untracked, pendentes ou temporários que não deveriam ser versionados.
2. Verifique symlinks quebrados em `~/.config/` e `~/.local/share/nautilus/scripts/`:
   ```bash
   find ~/.config -maxdepth 2 -type l ! -exec test -e {} \; -print 2>/dev/null || true
   ```
3. Compare os diretórios reais em `~/.config/` com os links declarados via `mkOutOfStoreSymlink` em `modules/home/home.nix` e `modules/home/quickshell.nix`, apontando configs importantes fora do repositório.
4. Verifique se há arquivos legados de instrução conflitantes na raiz (ex.: `GEMINI.md` desatualizado referenciando stack antiga).

### 2. Atritos de Rebuild Limpo na Flake
Inspecione `flake.nix`, `hosts/arzon130/configuration.nix` e `modules/home/home.nix` com `grep -n`:
1. **`allowUnfree` vs `nh home switch`:** verifique se `homeConfigurations.arzon130` usa `nixpkgs.legacyPackages.x86_64-linux` sem `config.allowUnfree = true` (o que pode exigir `--impure` caso pacotes unfree entrem em `modules/home/packages.nix`).
2. **Hostname vs `nixosConfigurations`:** compare `hostname` atual e `networking.hostName` em `hosts/arzon130/configuration.nix` com o nome do atributo em `flake.nix` (`nixosConfigurations.arzon130`) para detectar necessidade de `--hostname arzon130` ou `#arzon130`.
3. **Variáveis de sessão:** verifique com `grep -rnE "EDITOR|VISUAL" ~/arzon130/modules/ ~/arzon130/hosts/` se `EDITOR=nvim` / `VISUAL=nvim` estão definidos declarativamente.
4. **Parse Nix:** valide sintaxe com `nix-instantiate --parse` em `flake.nix`, `hosts/arzon130/configuration.nix`, `modules/home/home.nix`, `modules/home/packages.nix` e `modules/home/quickshell.nix`.

### 3. Teste de Sobrevivência Sem Cache/Estado Prévio
Simule/audite boot limpo sem `~/.cache/arzon/` nem `~/.local/state/arzon/`:
1. **Neovim:** teste boot headless com `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `XDG_DATA_HOME` e `XDG_STATE_HOME` temporários vazios (`ARZON_SKIP_LAZY_BOOTSTRAP=1 nvim --headless +qa`), confirmando que `theme.lua` usa o fallback dark sem erros Lua.
2. **Quickshell:** confirme via `grep -n` em `modules/home/dots/quickshell/Prefs.qml`, `Theme.qml` e `scripts/apply-palette.sh` que todos têm fallback seguro quando `matugen.json`, `qs-prefs.json` ou `settings.json` ainda não existem.
3. **Scripts:** verifique se os scripts críticos (`apply-palette.sh`, `media-ctl.sh`, `qs-lint.sh`) criam diretórios com `mkdir -p` e validam dependências antes de executar.

### 4. Relatório Priorizado e Confirmação
Entregue um relatório objetivo dividido em:
- **Crítico** (quebra rebuild limpo ou boot em máquina nova)
- **Recomendado** (elimina atrito manual no bootstrap/dia a dia)
- **Opcional** (higiene e conveniência)

Encerre perguntando explicitamente quais correções o usuário autoriza aplicar.
