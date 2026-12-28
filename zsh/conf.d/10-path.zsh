# 10-path.zsh — deduplicated PATH/fpath and mise-managed toolchains.

typeset -U path PATH
typeset -U fpath FPATH

_add_path_front() {
  emulate -L zsh
  local dir
  for dir in "$@"; do
    [[ -d "$dir" ]] && path=("$dir" $path)
  done
}

# Common user bin directories (deduplicated by typeset -U path).
_add_path_front \
  "$HOME/.local/bin" \
  "$HOME/.cargo/bin" \
  "$HOME/.minimax-code/bin" \
  "$HOME/bin" \
  "$HOME/go/bin" \
  "${BUN_INSTALL:-$HOME/.bun}/bin" \
  "$HOME/.kimi-code/bin" \
  "$HOME/.opencode/bin" \
  "$HOME/.maestro/bin"

export PNPM_HOME="${PNPM_HOME:-$HOME/.local/share/pnpm}"
_add_path_front "$PNPM_HOME/bin"

# Gradle (optional standalone install; projects normally use ./gradlew).
if [[ -d "$HOME/gradle/gradle-8.13/bin" ]]; then
  export GRADLE_HOME="$HOME/gradle/gradle-8.13"
  path=("$GRADLE_HOME/bin" $path)
fi

# mise replaces nvm and the scattered per-language version managers. It reads
# .mise.toml, .nvmrc and .python-version and activates without shelling out on
# every prompt. Guarded so a fresh machine without mise still works.
if command -v mise >/dev/null 2>&1; then
  if _mise_init="$(mise activate zsh 2>/dev/null)"; then
    eval "$_mise_init"
  fi
  unset _mise_init
elif [[ -d "$HOME/.local/share/mise/shims" ]]; then
  path=("$HOME/.local/share/mise/shims" $path)
fi

# Fallback: keep the codex CLI reachable even if Node version state changes.
find_codex_bin_dir() {
  emulate -L zsh
  typeset -a node_dirs
  node_dirs=("$HOME"/.local/share/mise/installs/node/*/bin(/Nom))
  local dir
  for dir in "${node_dirs[@]}"; do
    [[ -x "$dir/codex" ]] || continue
    print -r -- "$dir"
    return 0
  done
  for codex_bin in "$HOME"/.vscode/extensions/openai.chatgpt-*-linux-x64/bin/linux-x86_64/codex(N); do
    [[ -x "$codex_bin" ]] || continue
    print -r -- "${codex_bin:h}"
    return 0
  done
  return 1
}
if ! command -v codex >/dev/null 2>&1; then
  codex_bin_dir="$(zsh_cache_run codex_bin_dir 600 find_codex_bin_dir)"
  [[ -n "$codex_bin_dir" ]] && path=("$codex_bin_dir" $path)
  unset codex_bin_dir
fi

unset -f _add_path_front
