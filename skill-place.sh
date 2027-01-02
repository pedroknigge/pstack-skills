# skill-place.sh — vendored skill placement module
# skill-install-contract: v1
# body-sha256: aec2acd45a328cb3456953dc37e0dfcfcfd224253f326df8c74d550144808b75
# --- body ---
# Deep module: hides scan roots, ownership, trash, junctions, and the
# double-load table behind four verbs: install, cleanup_legacy, doctor, uninstall.
# Source this file, or run: skill-place.sh <verb> ...
# bash 3.2+ ; python3 used only for JSON, junctions, and relative adapters.

# shellcheck disable=SC2034
SKILL_PLACE_CONTRACT="v1"

sp_is_windows() {
  case "$(uname -s 2>/dev/null || true)" in
    MINGW*|MSYS*|CYGWIN*|Windows_NT) return 0 ;;
  esac
  [[ "${OS:-}" == "Windows_NT" ]]
}

sp_realpath() {
  local p="$1"
  if command -v realpath >/dev/null 2>&1; then
    realpath -m "$p" 2>/dev/null || realpath "$p"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$p"
  else
    (cd "$p" 2>/dev/null && pwd -P) || printf '%s\n' "$p"
  fi
}

sp_abspath() {
  local p="$1"
  if [[ "$p" == /* ]]; then
    printf '%s\n' "$p"
  else
    printf '%s\n' "$(pwd)/$p"
  fi
}

sp_is_junction() {
  local p="$1"
  [[ -e "$p" || -L "$p" ]] || return 1
  python3 - "$p" <<'PY' 2>/dev/null
import os, sys
from pathlib import Path
p = Path(sys.argv[1])
try:
    if hasattr(p, "is_junction") and p.is_junction():
        sys.exit(0)
except OSError:
    pass
try:
    st = os.lstat(p)
except OSError:
    sys.exit(1)
tag = getattr(st, "st_reparse_tag", 0)
sys.exit(0 if tag == 0xA0000003 else 1)
PY
}

sp_is_symlink() {
  [[ -L "$1" ]]
}

sp_is_link() {
  sp_is_symlink "$1" || sp_is_junction "$1"
}

sp_link_target() {
  local p="$1"
  if sp_is_symlink "$p"; then
    readlink "$p"
    return 0
  fi
  if sp_is_junction "$p"; then
    python3 -c 'import os,sys; print(os.readlink(sys.argv[1]))' "$p" 2>/dev/null && return 0
  fi
  return 1
}

sp_remove_link_only() {
  local p="$1"
  if sp_is_symlink "$p"; then
    rm -f "$p"
    return 0
  fi
  if sp_is_junction "$p"; then
    python3 -c 'import os,sys; os.rmdir(sys.argv[1])' "$p"
    return 0
  fi
  return 1
}

sp_frontmatter_name() {
  local skill_md="$1"
  [[ -f "$skill_md" ]] || return 1
  awk '
    BEGIN { fm=0 }
    /^---[[:space:]]*$/ { fm++; next }
    fm==1 && $0 ~ /^name:[[:space:]]*/ {
      sub(/^name:[[:space:]]*/, "")
      if ($0 ~ /^".*"$/ || $0 ~ /^'\''.*'\''$/) {
        $0 = substr($0, 2, length($0)-2)
      }
      print
      exit
    }
    fm>=2 { exit }
  ' "$skill_md"
}

sp_owned_real() {
  local path="$1" name="$2" got
  sp_is_link "$path" && return 1
  [[ -d "$path" && -f "$path/SKILL.md" ]] || return 1
  got="$(sp_frontmatter_name "$path/SKILL.md" || true)"
  [[ "$got" == "$name" ]]
}

sp_canonical_dir() {
  printf '%s\n' "${SKILL_PLACE_ROOT}/.agents/skills"
}

sp_canonical_path() {
  printf '%s\n' "$(sp_canonical_dir)/$1"
}

sp_claude_home() {
  if [[ "${SKILL_PLACE_SCOPE}" == "global" && -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
    printf '%s\n' "$CLAUDE_CONFIG_DIR"
  else
    printf '%s\n' "${SKILL_PLACE_ROOT}/.claude"
  fi
}

sp_claude_skills() {
  printf '%s\n' "$(sp_claude_home)/skills"
}

sp_claude_adapter_path() {
  printf '%s\n' "$(sp_claude_skills)/$1"
}

sp_claude_skills_is_canonical() {
  local cs ag
  cs="$(sp_claude_skills)"
  ag="$(sp_canonical_dir)"
  [[ -e "$cs" || -L "$cs" ]] || return 1
  [[ -e "$ag" || -L "$ag" ]] || return 1
  [[ "$(sp_realpath "$cs")" == "$(sp_realpath "$ag")" ]]
}

sp_claude_present() {
  local name="${1:-}"
  if [[ "${SKILL_PLACE_SCOPE}" == "global" ]]; then
    command -v claude >/dev/null 2>&1 && return 0
  fi
  [[ -d "$(sp_claude_home)" ]] && return 0
  if [[ -n "$name" ]]; then
    local adapter
    adapter="$(sp_claude_adapter_path "$name")"
    [[ -e "$adapter" || -L "$adapter" ]] && return 0
  fi
  return 1
}

sp_mtime() {
  local p="$1"
  if stat -c %Y "$p" >/dev/null 2>&1; then
    stat -c %Y "$p"
  else
    stat -f %m "$p"
  fi
}

sp_relpath() {
  python3 -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$1" "$2"
}

# Print "label<TAB>absolute-root" for every scan root in this scope.
sp_scan_roots() {
  local root="${SKILL_PLACE_ROOT}"
  if [[ "${SKILL_PLACE_SCOPE}" == "global" ]]; then
    printf '%s\t%s\n' ".agents/skills" "${root}/.agents/skills"
    printf '%s\t%s\n' ".claude/skills" "$(sp_claude_skills)"
    printf '%s\t%s\n' ".codex/skills" "${CODEX_HOME:-$root/.codex}/skills"
    printf '%s\t%s\n' ".grok/skills" "${GROK_HOME:-$root/.grok}/skills"
    printf '%s\t%s\n' ".cursor/skills" "${root}/.cursor/skills"
    printf '%s\t%s\n' ".fx/skills" "${FX_HOME:-$root/.fx}/skills"
    printf '%s\t%s\n' ".opencode/skills" "${root}/.opencode/skills"
    printf '%s\t%s\n' ".config/opencode/skills" "${OPENCODE_CONFIG_DIR:-$root/.config/opencode}/skills"
    printf '%s\t%s\n' ".qwen/skills" "${QWEN_HOME:-$root/.qwen}/skills"
    printf '%s\t%s\n' ".orca/skills" "${root}/.orca/skills"
    printf '%s\t%s\n' ".gemini/skills" "${root}/.gemini/skills"
    printf '%s\t%s\n' ".gemini/config/skills" "${root}/.gemini/config/skills"
    printf '%s\t%s\n' ".gemini/antigravity-cli/skills" "${root}/.gemini/antigravity-cli/skills"
    printf '%s\t%s\n' ".gemini/antigravity/skills" "${root}/.gemini/antigravity/skills"
    printf '%s\t%s\n' ".copilot/skills" "${root}/.copilot/skills"
    printf '%s\t%s\n' ".config/devin/skills" "${root}/.config/devin/skills"
    printf '%s\t%s\n' ".codeium/windsurf/skills" "${root}/.codeium/windsurf/skills"
  else
    printf '%s\t%s\n' ".agents/skills" "${root}/.agents/skills"
    printf '%s\t%s\n' ".claude/skills" "${root}/.claude/skills"
    printf '%s\t%s\n' ".codex/skills" "${root}/.codex/skills"
    printf '%s\t%s\n' ".grok/skills" "${root}/.grok/skills"
    printf '%s\t%s\n' ".cursor/skills" "${root}/.cursor/skills"
    printf '%s\t%s\n' ".fx/skills" "${root}/.fx/skills"
    printf '%s\t%s\n' ".opencode/skills" "${root}/.opencode/skills"
    printf '%s\t%s\n' ".qwen/skills" "${root}/.qwen/skills"
    printf '%s\t%s\n' ".gemini/skills" "${root}/.gemini/skills"
    printf '%s\t%s\n' ".gemini/config/skills" "${root}/.gemini/config/skills"
    printf '%s\t%s\n' ".gemini/antigravity-cli/skills" "${root}/.gemini/antigravity-cli/skills"
    printf '%s\t%s\n' ".gemini/antigravity/skills" "${root}/.gemini/antigravity/skills"
    printf '%s\t%s\n' ".github/skills" "${root}/.github/skills"
    printf '%s\t%s\n' ".windsurf/skills" "${root}/.windsurf/skills"
    printf '%s\t%s\n' ".devin/skills" "${root}/.devin/skills"
    printf '%s\t%s\n' ".agent/skills" "${root}/.agent/skills"
  fi
}

sp_trash_base() {
  printf '%s\n' "${SKILL_PLACE_ROOT}/.agents/.skill-trash"
}

sp_ensure_stamp() {
  if [[ -z "${SKILL_PLACE_TRASH_STAMP:-}" ]]; then
    SKILL_PLACE_TRASH_STAMP="$(date +%Y%m%d-%H%M%S)"
  fi
}

sp_move_to_trash() {
  local path="$1" label="$2" name="$3"
  local dest_dir dest
  sp_ensure_stamp
  dest_dir="$(sp_trash_base)/${SKILL_PLACE_TRASH_STAMP}/${label}"
  dest="${dest_dir}/${name}"
  mkdir -p "$dest_dir"
  if [[ -e "$dest" || -L "$dest" ]]; then
    dest="${dest}.$(date +%s)"
  fi
  mv "$path" "$dest"
  printf 'moved %s -> %s\n' "$path" "$dest"
  SKILL_PLACE_MOVED=$(( ${SKILL_PLACE_MOVED:-0} + 1 ))
}

sp_copy_tree() {
  local src="$1" dest="$2"
  mkdir -p "$dest"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete --exclude .git "${src}/" "$dest/"
  else
    rm -rf "$dest"
    mkdir -p "$dest"
    cp -R "${src}/." "$dest/"
    rm -rf "$dest/.git"
  fi
}

sp_replace_canonical() {
  local src="$1" name="$2"
  local dest parent
  dest="$(sp_canonical_path "$name")"
  parent="$(sp_canonical_dir)"
  mkdir -p "$parent"
  if [[ -e "$dest" || -L "$dest" ]]; then
    if sp_is_link "$dest"; then
      sp_remove_link_only "$dest"
    elif sp_owned_real "$dest" "$name" || [[ -d "$dest" ]]; then
      # Owned or leftover tree at the canonical path: replace in place.
      # Foreign canonical is refused by the caller.
      rm -rf "$dest"
    fi
  fi
  mkdir -p "$dest"
  sp_copy_tree "$src" "$dest"
}

sp_adapter_points_at_canonical() {
  local adapter="$1" name="$2"
  local target resolved canon
  sp_is_link "$adapter" || return 1
  canon="$(sp_canonical_path "$name")"
  [[ -d "$canon" ]] || return 1
  target="$(sp_link_target "$adapter")" || return 1
  if [[ "$target" != /* ]]; then
    resolved="$(sp_realpath "$(dirname "$adapter")/$target")"
  else
    resolved="$(sp_realpath "$target")"
  fi
  [[ "$resolved" == "$(sp_realpath "$canon")" ]]
}

sp_broken_owned_link() {
  local path="$1" name="$2"
  local target resolved
  sp_is_link "$path" || return 1
  target="$(sp_link_target "$path")" || return 1
  if [[ "$target" != /* ]]; then
    resolved="$(dirname "$path")/$target"
  else
    resolved="$target"
  fi
  if [[ -e "$resolved" ]]; then
    return 1
  fi
  case "$target" in
    *".agents/skills/${name}"|*".agents/skills/${name}/") return 0 ;;
  esac
  case "$resolved" in
    *".agents/skills/${name}"|*".agents/skills/${name}/") return 0 ;;
  esac
  return 1
}

sp_link_resolves_to_canonical() {
  local path="$1" name="$2"
  local target resolved canon
  sp_is_link "$path" || return 1
  canon="$(sp_canonical_path "$name")"
  [[ -e "$canon" ]] || return 1
  target="$(sp_link_target "$path")" || return 1
  if [[ "$target" != /* ]]; then
    resolved="$(sp_realpath "$(dirname "$path")/$target")"
  else
    resolved="$(sp_realpath "$target")"
  fi
  [[ "$resolved" == "$(sp_realpath "$canon")" ]]
}

sp_make_adapter() {
  local name="$1"
  local adapter parent target rel
  adapter="$(sp_claude_adapter_path "$name")"
  parent="$(dirname "$adapter")"
  target="$(sp_canonical_path "$name")"
  mkdir -p "$parent"
  if [[ -e "$adapter" || -L "$adapter" ]]; then
    if sp_adapter_points_at_canonical "$adapter" "$name"; then
      return 0
    fi
    if sp_is_link "$adapter"; then
      sp_remove_link_only "$adapter"
    else
      return 1
    fi
  fi
  rel="$(sp_relpath "$target" "$parent")"
  if sp_is_windows; then
    local abs_target abs_adapter
    abs_target="$(sp_realpath "$target")"
    abs_adapter="$(sp_abspath "$adapter")"
    if cmd.exe /c "mklink /J \"${abs_adapter}\" \"${abs_target}\"" >/dev/null 2>&1; then
      printf 'adapter %s -> %s (junction)\n' "$adapter" "$target"
      return 0
    fi
    if ln -s "$rel" "$adapter" 2>/dev/null; then
      printf 'adapter %s -> %s\n' "$adapter" "$rel"
      return 0
    fi
    mkdir -p "$adapter"
    sp_copy_tree "$target" "$adapter"
    printf 'adapter-copy %s\n' "$adapter"
    SKILL_PLACE_ADAPTER_COPY=1
    return 0
  fi
  ln -s "$rel" "$adapter"
  printf 'adapter %s -> %s\n' "$adapter" "$rel"
}

skill_place_configure() {
  SKILL_PLACE_SCOPE="global"
  SKILL_PLACE_ROOT="${HOME}"
  SKILL_PLACE_JSON=0
  SKILL_PLACE_FIX=0
  SKILL_PLACE_MOVED=0
  SKILL_PLACE_ADAPTER_COPY=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --global) SKILL_PLACE_SCOPE="global"; SKILL_PLACE_ROOT="${HOME}"; shift ;;
      --project) SKILL_PLACE_SCOPE="project"; SKILL_PLACE_ROOT="$(pwd)"; shift ;;
      --root)
        [[ $# -ge 2 ]] || { echo "skill-place: --root needs a path" >&2; return 2; }
        SKILL_PLACE_SCOPE="project"
        SKILL_PLACE_ROOT="$2"
        shift 2
        ;;
      --json) SKILL_PLACE_JSON=1; shift ;;
      --fix) SKILL_PLACE_FIX=1; shift ;;
      *) echo "skill-place: unknown configure arg: $1" >&2; return 2 ;;
    esac
  done
  if [[ -d "${SKILL_PLACE_ROOT}" ]]; then
    SKILL_PLACE_ROOT="$(sp_realpath "${SKILL_PLACE_ROOT}")"
  else
    SKILL_PLACE_ROOT="$(sp_abspath "${SKILL_PLACE_ROOT}")"
  fi
}

# Classify one path for a skill name. Prints: kind
sp_classify() {
  local path="$1" name="$2" label="$3"
  if [[ ! -e "$path" && ! -L "$path" ]]; then
    printf '%s\n' "absent"
    return 0
  fi
  if [[ "$label" == ".agents/skills" ]]; then
    if sp_is_link "$path"; then
      if sp_broken_owned_link "$path" "$name"; then
        printf '%s\n' "broken-link"
      else
        printf '%s\n' "foreign"
      fi
      return 0
    fi
    if sp_owned_real "$path" "$name"; then
      printf '%s\n' "canonical-ok"
    else
      printf '%s\n' "foreign"
    fi
    return 0
  fi
  if sp_is_link "$path"; then
    if sp_link_resolves_to_canonical "$path" "$name"; then
      if [[ "$label" == ".claude/skills" ]]; then
        printf '%s\n' "adapter-ok"
      else
        printf '%s\n' "redundant-link"
      fi
      return 0
    fi
    if sp_broken_owned_link "$path" "$name"; then
      printf '%s\n' "broken-link"
      return 0
    fi
    printf '%s\n' "foreign"
    return 0
  fi
  if sp_owned_real "$path" "$name"; then
    if [[ "$label" == ".claude/skills" && "${SKILL_PLACE_ADAPTER_COPY:-0}" -eq 1 ]]; then
      printf '%s\n' "adapter-copy"
    else
      printf '%s\n' "legacy-copy"
    fi
    return 0
  fi
  printf '%s\n' "foreign"
}

sp_path_present_for_load() {
  local path="$1" name="$2"
  [[ -e "$path" || -L "$path" ]] || return 1
  if sp_is_link "$path"; then
    [[ -e "$path" ]] || return 1
    return 0
  fi
  sp_owned_real "$path" "$name" || [[ -f "$path/SKILL.md" ]]
}

# Double-load table. Prints findings; sets SP_DOUBLE_FAIL=1 on error/warn.
sp_double_load() {
  local name="$1"
  local canon fx_root codex_root
  canon="$(sp_canonical_path "$name")"
  SP_DOUBLE_FAIL=0

  if [[ "${SKILL_PLACE_SCOPE}" == "global" ]]; then
    fx_root="${FX_HOME:-$SKILL_PLACE_ROOT/.fx}/skills"
    codex_root="${CODEX_HOME:-$SKILL_PLACE_ROOT/.codex}/skills"
  else
    fx_root="${SKILL_PLACE_ROOT}/.fx/skills"
    codex_root="${SKILL_PLACE_ROOT}/.codex/skills"
  fi

  local fx_n=0
  sp_path_present_for_load "$canon" "$name" && fx_n=$((fx_n + 1))
  sp_path_present_for_load "${fx_root}/${name}" "$name" && fx_n=$((fx_n + 1))
  if ((fx_n >= 2)); then
    printf 'double-load\tfx\terror\t%s\t%s loads neither when two copies exist\n' "$name" "$name"
    SP_DOUBLE_FAIL=1
  fi

  local cx_n=0
  sp_path_present_for_load "$canon" "$name" && cx_n=$((cx_n + 1))
  sp_path_present_for_load "${codex_root}/${name}" "$name" && cx_n=$((cx_n + 1))
  if ((cx_n >= 2)); then
    printf 'double-load\tcodex\twarn\t%s\tboth copies can appear\n' "$name"
    SP_DOUBLE_FAIL=1
  fi

  # Other harnesses: extra owned copies in their roots besides canonical.
  local label root extra=0
  while IFS=$'\t' read -r label root; do
    [[ "$label" == ".agents/skills" ]] && continue
    [[ "$label" == ".claude/skills" ]] && continue
    [[ "$label" == ".fx/skills" ]] && continue
    [[ "$label" == ".codex/skills" ]] && continue
    if sp_path_present_for_load "${root}/${name}" "$name"; then
      extra=1
      printf 'double-load\t%s\twarn\t%s\tprecedence picks one copy\n' "$label" "$name"
    fi
  done < <(sp_scan_roots)
  if ((extra)); then
    SP_DOUBLE_FAIL=1
  fi

  # Claude adapter seen by Grok/OpenCode/Agents Window/Copilot: possible, unverified.
  local adapter
  adapter="$(sp_claude_adapter_path "$name")"
  if sp_adapter_points_at_canonical "$adapter" "$name"; then
    printf 'double-load\tclaude-adapter\tpossible-unverified\t%s\tGrok/OpenCode/Agents Window/Copilot may also see the Claude adapter\n' "$name"
  fi
}

skill_place_install() {
  local src="$1" name="$2"
  local dest adapter
  [[ -d "$src" && -f "$src/SKILL.md" ]] || {
    echo "skill-place install: source missing SKILL.md: $src" >&2
    return 1
  }
  dest="$(sp_canonical_path "$name")"
  if [[ -e "$dest" || -L "$dest" ]]; then
    if ! sp_is_link "$dest" && ! sp_owned_real "$dest" "$name"; then
      echo "skill-place install: refusing to overwrite foreign canonical $dest" >&2
      return 1
    fi
  fi
  sp_replace_canonical "$src" "$name"
  printf 'canonical %s\n' "$dest"

  skill_place_cleanup_legacy "$name"

  if sp_claude_skills_is_canonical; then
    printf 'skip adapter: %s resolves to %s\n' "$(sp_claude_skills)" "$(sp_canonical_dir)"
    return 0
  fi
  adapter="$(sp_claude_adapter_path "$name")"
  if sp_claude_present "$name" || [[ -e "$adapter" || -L "$adapter" ]]; then
    if [[ -e "$adapter" || -L "$adapter" ]] && ! sp_is_link "$adapter" && ! sp_owned_real "$adapter" "$name"; then
      echo "skill-place install: leaving foreign Claude path $adapter" >&2
    else
      sp_make_adapter "$name"
    fi
  fi
}

skill_place_cleanup_legacy() {
  local name="$1"
  local label root path kind
  SKILL_PLACE_MOVED="${SKILL_PLACE_MOVED:-0}"
  if sp_claude_skills_is_canonical; then
    : # never delete through a .claude/skills -> .agents/skills alias
  fi
  while IFS=$'\t' read -r label root; do
    [[ "$label" == ".agents/skills" ]] && continue
    path="${root}/${name}"
    [[ -e "$path" || -L "$path" ]] || continue
    if [[ "$label" == ".claude/skills" ]] && sp_claude_skills_is_canonical; then
      continue
    fi
    kind="$(sp_classify "$path" "$name" "$label")"
    case "$kind" in
      adapter-ok) continue ;;
      adapter-copy) continue ;;
      legacy-copy|redundant-link|broken-link|duplicate-copy)
        sp_move_to_trash "$path" "$label" "$name"
        ;;
      foreign) continue ;;
    esac
  done < <(sp_scan_roots)
}

skill_place_uninstall() {
  local name="$1"
  local dest adapter label root path kind
  dest="$(sp_canonical_path "$name")"
  adapter="$(sp_claude_adapter_path "$name")"

  if ! sp_claude_skills_is_canonical; then
    if [[ -e "$adapter" || -L "$adapter" ]]; then
      kind="$(sp_classify "$adapter" "$name" ".claude/skills")"
      case "$kind" in
        adapter-ok|broken-link|redundant-link)
          sp_remove_link_only "$adapter" && printf 'removed adapter %s\n' "$adapter"
          ;;
        legacy-copy|adapter-copy)
          rm -rf "$adapter"
          printf 'removed %s\n' "$adapter"
          ;;
      esac
    fi
  fi

  while IFS=$'\t' read -r label root; do
    [[ "$label" == ".agents/skills" ]] && continue
    [[ "$label" == ".claude/skills" ]] && continue
    path="${root}/${name}"
    [[ -e "$path" || -L "$path" ]] || continue
    kind="$(sp_classify "$path" "$name" "$label")"
    case "$kind" in
      legacy-copy|redundant-link|broken-link|duplicate-copy)
        if sp_is_link "$path"; then
          sp_remove_link_only "$path"
        else
          rm -rf "$path"
        fi
        printf 'removed %s\n' "$path"
        ;;
    esac
  done < <(sp_scan_roots)

  if [[ -e "$dest" || -L "$dest" ]]; then
    if sp_is_link "$dest"; then
      sp_remove_link_only "$dest"
      printf 'removed %s\n' "$dest"
    elif sp_owned_real "$dest" "$name"; then
      rm -rf "$dest"
      printf 'removed %s\n' "$dest"
    fi
  fi
}

sp_promote_legacy_if_needed() {
  local name="$1"
  local dest label root path kind newest="" newest_mtime=0 mt
  dest="$(sp_canonical_path "$name")"
  if [[ -d "$dest" ]] && sp_owned_real "$dest" "$name"; then
    return 0
  fi
  if [[ -e "$dest" || -L "$dest" ]]; then
    return 0
  fi
  while IFS=$'\t' read -r label root; do
    [[ "$label" == ".agents/skills" ]] && continue
    path="${root}/${name}"
    kind="$(sp_classify "$path" "$name" "$label")"
    [[ "$kind" == "legacy-copy" ]] || continue
    mt="$(sp_mtime "$path")"
    if [[ -z "$newest" || "$mt" -ge "$newest_mtime" ]]; then
      newest="$path"
      newest_mtime="$mt"
    fi
  done < <(sp_scan_roots)
  if [[ -n "$newest" ]]; then
    mkdir -p "$(sp_canonical_dir)"
    mv "$newest" "$dest"
    printf 'promoted %s -> %s\n' "$newest" "$dest"
    SKILL_PLACE_MOVED=$(( ${SKILL_PLACE_MOVED:-0} + 1 ))
  fi
}

skill_place_doctor() {
  local names=("$@")
  local name label root path kind
  local findings_file info_file
  local finding_count=0
  local fail=0
  findings_file="$(mktemp "${TMPDIR:-/tmp}/skill-place-findings.XXXXXX")"
  info_file="$(mktemp "${TMPDIR:-/tmp}/skill-place-info.XXXXXX")"

  if [[ ${#names[@]} -eq 0 ]]; then
    echo "skill-place doctor: need at least one skill name" >&2
    rm -f "$findings_file" "$info_file"
    return 2
  fi

  if [[ "${SKILL_PLACE_FIX}" -eq 1 ]]; then
    SKILL_PLACE_MOVED=0
    sp_ensure_stamp
    for name in "${names[@]}"; do
      sp_promote_legacy_if_needed "$name"
      skill_place_cleanup_legacy "$name"
      if ! sp_claude_skills_is_canonical; then
        if sp_claude_present "$name"; then
          if [[ -d "$(sp_canonical_path "$name")" ]] && sp_owned_real "$(sp_canonical_path "$name")" "$name"; then
            local adapter kind_ad
            adapter="$(sp_claude_adapter_path "$name")"
            if [[ -e "$adapter" || -L "$adapter" ]]; then
              kind_ad="$(sp_classify "$adapter" "$name" ".claude/skills")"
              if [[ "$kind_ad" != "adapter-ok" && "$kind_ad" != "foreign" ]]; then
                if sp_is_link "$adapter"; then
                  sp_remove_link_only "$adapter"
                fi
              fi
            fi
            if [[ ! -e "$adapter" && ! -L "$adapter" ]]; then
              sp_make_adapter "$name" >/dev/null
            elif ! sp_adapter_points_at_canonical "$adapter" "$name" && sp_owned_real "$adapter" "$name"; then
              : # leftover copy should already have been moved
            elif ! sp_adapter_points_at_canonical "$adapter" "$name" && [[ ! -e "$adapter" && ! -L "$adapter" ]]; then
              sp_make_adapter "$name" >/dev/null
            fi
            if [[ ! -e "$adapter" && ! -L "$adapter" ]]; then
              sp_make_adapter "$name" >/dev/null
            fi
          fi
        fi
      fi
    done
  fi

  for name in "${names[@]}"; do
    path="$(sp_canonical_path "$name")"
    kind="$(sp_classify "$path" "$name" ".agents/skills")"
    case "$kind" in
      canonical-ok)
        printf 'canonical-ok\t%s\t%s\n' "$name" "$path" >>"$info_file"
        ;;
      absent)
        printf 'canonical-missing\t%s\t%s\n' "$name" "$path" >>"$findings_file"
        finding_count=$((finding_count + 1))
        ;;
      *)
        printf '%s\t%s\t%s\n' "$kind" "$name" "$path" >>"$findings_file"
        finding_count=$((finding_count + 1))
        ;;
    esac

    while IFS=$'\t' read -r label root; do
      [[ "$label" == ".agents/skills" ]] && continue
      path="${root}/${name}"
      [[ -e "$path" || -L "$path" ]] || continue
      if [[ "$label" == ".claude/skills" ]] && sp_claude_skills_is_canonical; then
        continue
      fi
      kind="$(sp_classify "$path" "$name" "$label")"
      case "$kind" in
        adapter-ok)
          printf 'adapter-ok\t%s\t%s\n' "$name" "$path" >>"$info_file"
          ;;
        adapter-copy)
          printf 'adapter-copy\t%s\t%s\n' "$name" "$path" >>"$info_file"
          ;;
        foreign)
          printf 'foreign\t%s\t%s\n' "$name" "$path" >>"$findings_file"
          finding_count=$((finding_count + 1))
          ;;
        legacy-copy|redundant-link|broken-link|duplicate-copy)
          printf '%s\t%s\t%s\n' "$kind" "$name" "$path" >>"$findings_file"
          finding_count=$((finding_count + 1))
          ;;
      esac
    done < <(sp_scan_roots)

    if sp_claude_present "$name" && ! sp_claude_skills_is_canonical; then
      path="$(sp_claude_adapter_path "$name")"
      if [[ -d "$(sp_canonical_path "$name")" ]] && sp_owned_real "$(sp_canonical_path "$name")" "$name"; then
        if [[ ! -e "$path" && ! -L "$path" ]]; then
          printf 'adapter-missing\t%s\t%s\n' "$name" "$path" >>"$findings_file"
          finding_count=$((finding_count + 1))
        fi
      fi
    fi

    while IFS= read -r line; do
      [[ -n "$line" ]] || continue
      case "$line" in
        *$'\t'possible-unverified$'\t'*)
          printf '%s\n' "$line" >>"$info_file"
          ;;
        *)
          printf '%s\n' "$line" >>"$findings_file"
          finding_count=$((finding_count + 1))
          ;;
      esac
    done < <(sp_double_load "$name")
  done

  if [[ "${SKILL_PLACE_JSON}" -eq 1 ]]; then
    python3 - "$findings_file" "$info_file" "${SKILL_PLACE_SCOPE}" "${SKILL_PLACE_ROOT}" "${SKILL_PLACE_FIX}" "${SKILL_PLACE_MOVED:-0}" <<'PY'
import json, sys
findings_path, info_path, scope, root, fix, moved = sys.argv[1:7]
def rows(path):
    out = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if not line:
                continue
            parts = line.split("\t")
            rec = {"kind": parts[0]}
            if parts[0] == "double-load":
                rec.update({
                    "harness": parts[1] if len(parts) > 1 else "",
                    "severity": parts[2] if len(parts) > 2 else "",
                    "skill": parts[3] if len(parts) > 3 else "",
                    "detail": parts[4] if len(parts) > 4 else "",
                })
            else:
                rec.update({
                    "skill": parts[1] if len(parts) > 1 else "",
                    "path": parts[2] if len(parts) > 2 else "",
                })
            out.append(rec)
    return out
findings = rows(findings_path)
info = rows(info_path)
print(json.dumps({
    "ok": len(findings) == 0,
    "scope": scope,
    "root": root,
    "fix": fix == "1",
    "moved": int(moved),
    "findings": findings,
    "info": info,
}, indent=2))
PY
  else
    if [[ -s "$info_file" ]]; then
      while IFS=$'\t' read -r kind a b c d; do
        if [[ "$kind" == "double-load" ]]; then
          printf '%s %s %s %s %s\n' "$kind" "$a" "$b" "$c" "$d"
        else
          printf '%s %s %s\n' "$kind" "$a" "$b"
        fi
      done <"$info_file"
    fi
    if [[ -s "$findings_file" ]]; then
      while IFS=$'\t' read -r kind a b c d; do
        if [[ "$kind" == "double-load" ]]; then
          printf '%s %s %s %s %s\n' "$kind" "$a" "$b" "$c" "$d"
        else
          printf '%s %s %s\n' "$kind" "$a" "$b"
        fi
      done <"$findings_file"
    fi
    if [[ "${SKILL_PLACE_FIX}" -eq 1 ]]; then
      printf 'moved %s path(s)\n' "${SKILL_PLACE_MOVED:-0}"
    fi
    if ((finding_count == 0)); then
      printf 'doctor: clean\n'
    else
      printf 'doctor: %s finding(s)\n' "$finding_count"
    fi
  fi

  rm -f "$findings_file" "$info_file"
  if ((finding_count > 0)); then
    return 1
  fi
  return 0
}

skill_place_usage() {
  cat <<'EOF'
Usage: skill-place.sh <install|cleanup_legacy|doctor|uninstall> [options]

  install --src DIR --name NAME [--global|--project|--root PATH]
  cleanup_legacy --name NAME [--global|--project|--root PATH]
  doctor [--name NAME]... [--global|--project|--root PATH] [--json] [--fix]
  uninstall --name NAME [--global|--project|--root PATH]
EOF
}

skill_place_main() {
  local verb="${1:-}"
  shift || true
  local src="" names=() cfg=()
  case "$verb" in
    install|cleanup_legacy|doctor|uninstall) ;;
    -h|--help|"") skill_place_usage; return 2 ;;
    *) echo "skill-place: unknown verb: $verb" >&2; skill_place_usage; return 2 ;;
  esac
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --src) src="${2:-}"; shift 2 ;;
      --name) names+=("${2:-}"); shift 2 ;;
      --global|--project|--json|--fix) cfg+=("$1"); shift ;;
      --root) cfg+=("$1" "${2:-}"); shift 2 ;;
      -h|--help) skill_place_usage; return 0 ;;
      *) echo "skill-place: unknown arg: $1" >&2; return 2 ;;
    esac
  done
  skill_place_configure "${cfg[@]+"${cfg[@]}"}" || return 2
  case "$verb" in
    install)
      [[ -n "$src" && ${#names[@]} -eq 1 ]] || { skill_place_usage; return 2; }
      skill_place_install "$src" "${names[0]}"
      ;;
    cleanup_legacy)
      [[ ${#names[@]} -ge 1 ]] || { skill_place_usage; return 2; }
      local n
      for n in "${names[@]}"; do
        skill_place_cleanup_legacy "$n"
      done
      ;;
    doctor)
      skill_place_doctor "${names[@]+"${names[@]}"}"
      ;;
    uninstall)
      [[ ${#names[@]} -ge 1 ]] || { skill_place_usage; return 2; }
      local n
      for n in "${names[@]}"; do
        skill_place_uninstall "$n"
      done
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  skill_place_main "$@"
  exit $?
fi
