---
name: validar-setup
description: >-
  Workflow /validar-setup para rodar a bateria inteligente de validação pré-commit
  (Quickshell, Neovim, Nix e scripts shell) conforme git status/diff ou modo completo,
  com loop de correção automática e sugestão de Conventional Commit.
---

# Workflow `/validar-setup` — Validação Pré-Commit

## Passos Obrigatórios

### 1. Detectar Escopo da Validação
1. Rode `git -C ~/arzon130 status --short` e `git -C ~/arzon130 diff --name-only`.
2. Se o usuário pedir `"completo"` (ou `"full"`), habilite **todas** as frentes; caso contrário, execute apenas os gates correspondentes aos arquivos modificados/untracked:
   - `modules/home/dots/quickshell/**` → Frente **Quickshell**
   - `modules/home/dots/nvim/**` → Frente **Neovim**
   - `**/*.nix` → Frente **Nix**
   - `**/*.sh` → Frente **Shell**

### 2. Executar os Gates por Frente

#### Frente Quickshell
1. Linter QML obrigatório (exit code 0):
   ```bash
   ~/arzon130/modules/home/dots/quickshell/scripts/qs-lint.sh
   ```
2. Validação de boot e runtime (exigir `INFO: Configuration Loaded`, **0** `ERROR:`, **0** `WARN scene:`, **0** binding loops, **0** `j/clients` no boot):
   ```bash
   timeout 6 quickshell -v -p ~/arzon130/modules/home/dots/quickshell 2>&1 || true
   ```
3. Sintaxe shell (`bash -n`) em todos os scripts `.sh` alterados sob `modules/home/dots/quickshell/scripts/`.

#### Frente Neovim
1. Checagem de sintaxe LuaJIT em todos os `.lua` de `modules/home/dots/nvim/`:
   ```bash
   nvim --headless -u NONE -c 'lua for _, f in ipairs(vim.fn.glob("/home/arzon130/arzon130/modules/home/dots/nvim/**/*.lua", false, true)) do assert(loadfile(f), "Syntax error: " .. f) end print("OK")' +qa
   ```
2. Boot headless com `--startuptime` (usando `~/.config/nvim` se existir ou `XDG_CONFIG_HOME` temporário apontando para `modules/home/dots/nvim`), confirmando **0 erros Lua**, **0 warnings de deprecação** e coletando o tempo total em ms (meta < 25 ms no boot base).

#### Frente Nix
1. Parse sintático em todos os `.nix` alterados (ou `flake.nix`, `hosts/arzon130/configuration.nix`, `modules/home/home.nix`, `modules/home/packages.nix`, `modules/home/quickshell.nix` no modo completo):
   ```bash
   nix-instantiate --parse <arquivo.nix> >/dev/null
   ```
2. Avaliação da flake sem rebuild:
   ```bash
   nix eval --raw ~/arzon130#homeConfigurations.arzon130.config.home.homeDirectory
   ```

#### Frente Shell
- Rodar `bash -n <arquivo.sh>` em todo script `.sh` alterado no repositório.

### 3. Loop de Correção Automática
- Se qualquer gate falhar (`FAIL`), identifique a causa raiz, aplique a correção cirúrgica respeitando as regras do workspace e **reexecute o gate** até atingir `PASS` (0 erros).
- Nunca execute `nh os switch`, `nh home switch`, `sudo`, `git commit` ou `git push`.

### 4. Entrega Final
Apresente:
1. **Placar limpo** por frente (`PASS` / `FAIL` / `SKIP`), incluindo tempo de startup do Neovim (ms) quando aplicável.
2. Lista breve de qualquer correção feita durante o loop.
3. **Sugestão de mensagem de commit** no padrão Conventional Commits (pronta para copiar, sem executar `git commit`).
