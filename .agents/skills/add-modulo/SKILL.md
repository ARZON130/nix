---
name: add-modulo
description: >-
  Workflow /add-modulo para construir e integrar um novo app, ferramenta ou módulo
  ao setup NixOS arzon130 com validação de pacote no nixpkgs, symlink mutável,
  tema Material 3 e bateria completa de validação.
---

# Workflow `/add-modulo` — Integrar Novo Módulo ao Setup

**Entrada:** nome do app, ferramenta, serviço ou widget solicitado pelo usuário (ex.: `yazi`, `kanata`, `btop`, `tmux`, novo painel Quickshell).

## Passos Obrigatórios

### 1. Auditoria Prévia (Sem Duplicação)
1. Rode `grep -rn "<alvo>" ~/arzon130/modules/ ~/arzon130/hosts/` para confirmar se o pacote ou config já existe.
2. Valide o atributo exato no `nixpkgs` da flake antes de tocar qualquer `.nix`:
   ```bash
   nix eval --impure --raw --expr '(builtins.getFlake "/home/arzon130/arzon130").inputs.nixpkgs.legacyPackages.x86_64-linux.<attr>.name'
   ```
3. Se for ferramenta com binários específicos (LSP, CLI, plugin), verifique em qual output (`out`, `bin`, etc.) o executável reside.

### 2. Mini-Plano Antes de Editar (5–8 linhas)
Apresente um plano curto e objetivo indicando exatamente o que será alterado em:
- `modules/home/packages.nix` (binários novos validados);
- `modules/home/home.nix` (`mkOutOfStoreSymlink` para `modules/home/dots/<app>`);
- `modules/home/dots/<app>/` (configuração enxuta, modo escuro, UI em inglês);
- `modules/home/dots/quickshell/scripts/apply-palette.sh` (apenas se o app suportar tema dinâmico Material 3);
- Keybinds em `modules/home/dots/hypr/hyprland.conf` ou `modules/home/dots/nvim/lua/arzon/keymaps.lua` (se aplicável).

### 3. Implementação Cirúrgica
- Aplique as edições preservando estética Material 3 Expressive, transparência/bordas arredondadas, 0% CPU em idle e UI 100% em inglês.
- Nunca deixe arquivos temporários ou estado de runtime dentro do repositório (use `~/.cache/arzon/` ou `~/.local/state/arzon/`).
- **Nunca** rode `nh os switch`, `nh home switch`, `sudo`, `git commit` ou `git push`.

### 4. Gate de Validação & Loop de Correção Automática
Execute todas as checagens relevantes às áreas tocadas:
- **Nix:** `nix-instantiate --parse ~/arzon130/modules/home/home.nix ~/arzon130/modules/home/packages.nix` + avaliação da flake:
  ```bash
  nix eval --raw ~/arzon130#homeConfigurations.arzon130.config.home.homeDirectory
  ```
- **Scripts `.sh`:** `bash -n <script.sh>` em todo script criado/editado.
- **Quickshell (se tocado):** `~/arzon130/modules/home/dots/quickshell/scripts/qs-lint.sh` (exit 0) e boot `timeout 6 quickshell -v -p ~/arzon130/modules/home/dots/quickshell`.
- **Neovim (se tocado):** sintaxe LuaJIT (`nvim --headless -u NONE` com `loadfile`) + boot headless (`nvim --headless +qa`).

> **Loop de correção:** se qualquer gate falhar, diagnostique a causa raiz, corrija e reexecute o gate até obter **exit code 0** em tudo antes de concluir.

### 5. Entrega Final
Entregue:
1. Resumo curto dos arquivos criados/alterados e pacotes adicionados.
2. Comandos exatos para o usuário aplicar (`nh home switch ~/arzon130` ou `nh os switch ~/arzon130`).
3. Checklist de 30 segundos para testar o novo módulo ao vivo.
