#!/usr/bin/env bash
# Automated QML validation gate for Arzon Quickshell (Qt 6.11.3 / NixOS).
# 1) Locates qmllint & matching Qt6 QML import paths from the active quickshell wrapper/PATH.
# 2) Runs qmllint across all *.qml files, failing strictly on fatal load/parse/binding errors.
# 3) Enforces Arzon's inviolable QML safety rules (zero Hyprland.toplevels, zero dispatch("keyword,
#    zero SpringAnimation, strict integer font.pixelSize).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${1:-$(cd "$SCRIPT_DIR/.." && pwd)}"

if [[ ! -d "$ROOT_DIR" ]]; then
  echo "qs-lint: directory not found: $ROOT_DIR" >&2
  exit 2
fi
ROOT_DIR="$(cd "$ROOT_DIR" && pwd)"

# === 1. Discover qmllint & Qt6 QML import paths ===
imports=()
qmllint_bin="${QMLLINT_BIN:-}"

qs_wrapper="$(command -v quickshell 2>/dev/null || true)"
if [[ -n "$qs_wrapper" && -r "$qs_wrapper" ]]; then
  while IFS= read -r qml_dir; do
    [[ -d "$qml_dir" ]] || continue
    imports+=(-I "$qml_dir")
    if [[ -z "$qmllint_bin" && "$qml_dir" == *qtdeclarative* ]]; then
      cand="${qml_dir%/lib/qt-6/qml}/bin/qmllint"
      [[ -x "$cand" ]] && qmllint_bin="$cand"
    fi
  done < <(grep -oE '/nix/store/[^":'\'' ]+/lib/qt-6/qml' "$qs_wrapper" 2>/dev/null | sort -u || true)
fi

if [[ -z "$qmllint_bin" ]]; then
  qmllint_bin="$(command -v qmllint 2>/dev/null || true)"
fi
if [[ -z "$qmllint_bin" ]]; then
  for cand in /nix/store/*-qtdeclarative-*/bin/qmllint /usr/lib/qt6/bin/qmllint; do
    if [[ -x "$cand" ]]; then
      qmllint_bin="$cand"
    fi
  done
fi
if [[ -z "$qmllint_bin" || ! -x "$qmllint_bin" ]]; then
  echo "qs-lint: qmllint not found (set QMLLINT_BIN or ensure qtdeclarative is in /nix/store or PATH)" >&2
  exit 2
fi

if [[ "${#imports[@]}" -eq 0 ]]; then
  qt_qml_fallback="${qmllint_bin%/bin/qmllint}/lib/qt-6/qml"
  [[ -d "$qt_qml_fallback" ]] && imports+=(-I "$qt_qml_fallback")
  [[ -d /usr/lib/qt6/qml ]] && imports+=(-I /usr/lib/qt6/qml)
fi

if [[ -n "${QS_LINT_IMPORTS:-}" ]]; then
  IFS=':' read -r -a extra_imports <<< "$QS_LINT_IMPORTS"
  for p in "${extra_imports[@]}"; do
    [[ -d "$p" ]] && imports+=(-I "$p")
  done
fi

mapfile -t qml_files < <(find "$ROOT_DIR" -name '*.qml' -type f | sort)
if [[ "${#qml_files[@]}" -eq 0 ]]; then
  echo "qs-lint: no .qml files found under $ROOT_DIR" >&2
  exit 2
fi

rel_files=()
for f in "${qml_files[@]}"; do
  rel_files+=("${f#"$ROOT_DIR"/}")
done

status=0

# === 2. Fatal-only qmllint pass ===
# Advisory warnings for Quickshell's compiled-in C++ QML modules (e.g. `Failed to import Quickshell`)
# are ignored; syntax errors, broken local imports, missing signals/properties, and duplicate
# declarations fail the gate immediately.
fatal_pattern='^Error:|no matching signal found for handler|Cannot assign to non-existent property|is not a type\b|Could not compile binding|Duplicate signal name|Duplicate method name|Duplicate property name|Syntax error|Expected token|Unexpected token|Failed to import "\.\.?/'

lint_output="$(
  (cd "$ROOT_DIR" && "$qmllint_bin" "${imports[@]}" -I . --compiler disable "${rel_files[@]}" 2>&1 || true)
)"
fatal_hits="$(printf '%s\n' "$lint_output" | grep -E "$fatal_pattern" || true)"

if [[ -n "$fatal_hits" ]]; then
  echo "FAIL [qmllint]: fatal QML errors found in $ROOT_DIR:" >&2
  printf '  %s\n' "$fatal_hits" >&2
  status=1
else
  echo "PASS [qmllint]: ${#rel_files[@]} QML files clean ($(basename "$(dirname "$(dirname "$qmllint_bin")")"))"
fi

# === 3. Mandatory Forbidden-Pattern Rules ===
check_rule() {
  local label="$1" pattern="$2" hits
  hits="$(cd "$ROOT_DIR" && grep -rnE "$pattern" --include='*.qml' . 2>/dev/null || true)"
  if [[ -n "$hits" ]]; then
    echo "FAIL [rule: $label]: forbidden pattern matched:" >&2
    printf '%s\n' "$hits" | sed 's/^/  /' >&2
    status=1
  else
    echo "PASS [rule: $label]"
  fi
}

check_rule "no-hyprland-toplevels" 'Hyprland\.toplevels|refreshToplevels|activeToplevel'
check_rule "no-hypr-dispatch-keyword" 'dispatch\("keyword'
check_rule "no-spring-animation" 'SpringAnimation'
check_rule "strict-int-pixelSize" 'font\.pixelSize[[:space:]]*:[[:space:]]*[0-9]+\.[0-9]+'

if [[ "$status" -eq 0 ]]; then
  echo "qs-lint: ALL CHECKS PASSED (${#rel_files[@]} files)"
fi
exit "$status"
