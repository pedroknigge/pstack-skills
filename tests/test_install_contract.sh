#!/usr/bin/env bash
# Skill install contract v1 — pack E2E. Real filesystem, temp HOME.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL="$ROOT/install.sh"
PASS=0
FAIL=0

pass() { printf 'PASS %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL=$((FAIL + 1)); }

skill_names() {
  local d
  for d in "$ROOT/skills"/*; do
    [[ -d "$d" && -f "$d/SKILL.md" ]] || continue
    basename "$d"
  done
}

NAMES=()
while IFS= read -r name; do
  [[ -n "$name" ]] || continue
  NAMES+=("$name")
done < <(skill_names)
SKILL_COUNT=${#NAMES[@]}
SAMPLE="${NAMES[0]}"

LEGACY_GLOBAL=(
  ".claude/skills"
  ".grok/skills"
  ".cursor/skills"
  ".gemini/skills"
  ".gemini/config/skills"
  ".gemini/antigravity-cli/skills"
  ".gemini/antigravity/skills"
)

OTHER_ROOTS_GLOBAL=(
  ".codex/skills"
  ".grok/skills"
  ".cursor/skills"
  ".fx/skills"
  ".opencode/skills"
  ".config/opencode/skills"
  ".qwen/skills"
  ".orca/skills"
  ".gemini/skills"
  ".gemini/config/skills"
  ".gemini/antigravity-cli/skills"
  ".gemini/antigravity/skills"
  ".copilot/skills"
  ".config/devin/skills"
  ".codeium/windsurf/skills"
)

OTHER_ROOTS_PROJECT=(
  ".codex/skills"
  ".grok/skills"
  ".cursor/skills"
  ".fx/skills"
  ".opencode/skills"
  ".qwen/skills"
  ".gemini/skills"
  ".github/skills"
  ".windsurf/skills"
  ".devin/skills"
  ".agent/skills"
)

seed_harness_dirs() {
  local base="$1"
  mkdir -p \
    "$base/.claude" \
    "$base/.codex" \
    "$base/.grok" \
    "$base/.gemini/config" \
    "$base/.gemini/antigravity-cli" \
    "$base/.cursor" \
    "$base/.config/opencode" \
    "$base/.fx" \
    "$base/.qwen" \
    "$base/.orca"
}

write_skill() {
  local dir="$1" name="$2" fm_name="${3:-$2}"
  mkdir -p "$dir"
  printf '%s\n' "---" "name: ${fm_name}" "description: fixture ${fm_name}" "---" "" "# ${fm_name}" >"$dir/SKILL.md"
}

seed_legacy() {
  local base="$1"
  local name rel
  for name in "${NAMES[@]}"; do
    for rel in "${LEGACY_GLOBAL[@]}"; do
      write_skill "$base/$rel/$name" "$name"
    done
  done
}

tree_fingerprint() {
  local base="$1"
  python3 - "$base" <<'PY'
import hashlib, os, sys
from pathlib import Path
root = Path(sys.argv[1])
rows = []
for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
    dirnames.sort()
    filenames.sort()
    for name in dirnames + filenames:
        p = Path(dirpath) / name
        rel = p.relative_to(root).as_posix()
        if p.is_symlink():
            rows.append(f"L {rel} -> {os.readlink(p)}")
        elif p.is_dir():
            rows.append(f"D {rel}")
        elif p.is_file():
            h = hashlib.sha256(p.read_bytes()).hexdigest()
            rows.append(f"F {rel} {h}")
print("\n".join(rows))
PY
}

assert_one_real_copy() {
  local base="$1" scope="$2"
  local name adapter target other
  local -a others
  if [[ "$scope" == "project" ]]; then
    others=("${OTHER_ROOTS_PROJECT[@]}")
  else
    others=("${OTHER_ROOTS_GLOBAL[@]}")
  fi
  for name in "${NAMES[@]}"; do
    target="$base/.agents/skills/$name"
    if [[ ! -d "$target" || -L "$target" || ! -f "$target/SKILL.md" ]]; then
      echo "missing real canonical $target"
      return 1
    fi
    adapter="$base/.claude/skills/$name"
    if [[ -d "$base/.claude" ]]; then
      if [[ ! -L "$adapter" ]]; then
        echo "Claude adapter is not a symlink: $adapter"
        return 1
      fi
      if [[ "$(readlink "$adapter")" != "../../.agents/skills/$name" ]]; then
        echo "Claude adapter target mismatch: $adapter -> $(readlink "$adapter")"
        return 1
      fi
    fi
    for other in "${others[@]}"; do
      hit="$base/$other/$name"
      if [[ -e "$hit" || -L "$hit" ]]; then
        if [[ -f "$hit/SKILL.md" ]] && ! grep -q "^name: ${name}$" "$hit/SKILL.md"; then
          continue
        fi
        echo "unexpected copy $hit"
        return 1
      fi
    done
    if [[ -e "$base/.fx/skills/$name" || -L "$base/.fx/skills/$name" ]]; then
      echo "wrote fx path $base/.fx/skills/$name"
      return 1
    fi
  done
  return 0
}

run_install() {
  local base="$1" scope="$2"
  if [[ "$scope" == "project" ]]; then
    (cd "$base" && HOME="$base" "$INSTALL" --project)
  else
    HOME="$base" "$INSTALL" --global
  fi
}

run_doctor() {
  local base="$1" scope="$2"
  shift 2
  if [[ "$scope" == "project" ]]; then
    (cd "$base" && HOME="$base" "$INSTALL" doctor --project "$@")
  else
    HOME="$base" "$INSTALL" doctor --global "$@"
  fi
}

# --- 1. Clean install ---
test_clean_install() {
  local scope="$1" label="$2"
  local base log rc=0
  base="$(mktemp -d "${TMPDIR:-/tmp}/pstack-contract-clean.XXXXXX")"
  seed_harness_dirs "$base"
  log="$base/install.log"
  if ! run_install "$base" "$scope" >"$log" 2>&1; then
    fail "$label: install exited non-zero: $(tr '\n' ' ' <"$log")"
    rm -rf "$base"
    return
  fi
  if ! assert_one_real_copy "$base" "$scope"; then
    fail "$label: layout is not one real copy + Claude adapter"
    rm -rf "$base"
    return
  fi
  pass "$label"
  rm -rf "$base"
}

# --- 2. Upgrade from legacy ---
test_upgrade_legacy() {
  local base log name
  base="$(mktemp -d "${TMPDIR:-/tmp}/pstack-contract-upgrade.XXXXXX")"
  seed_harness_dirs "$base"
  seed_legacy "$base"
  write_skill "$base/.codex/skills/$SAMPLE" "$SAMPLE" "foreign-${SAMPLE}"
  write_skill "$base/.agents/skills/unrelated-skill" "unrelated-skill"
  log="$base/install.log"
  if ! HOME="$base" "$INSTALL" --global >"$log" 2>&1; then
    fail "upgrade legacy: install exited non-zero: $(tr '\n' ' ' <"$log")"
    rm -rf "$base"
    return
  fi
  if [[ ! -f "$base/.codex/skills/$SAMPLE/SKILL.md" ]] || ! grep -q "name: foreign-${SAMPLE}" "$base/.codex/skills/$SAMPLE/SKILL.md"; then
    fail "upgrade legacy: foreign folder was touched"
    rm -rf "$base"
    return
  fi
  if [[ ! -f "$base/.agents/skills/unrelated-skill/SKILL.md" ]]; then
    fail "upgrade legacy: unrelated skill was touched"
    rm -rf "$base"
    return
  fi
  local rel moved=0
  for name in "${NAMES[@]}"; do
    for rel in "${LEGACY_GLOBAL[@]}"; do
      if [[ "$rel" == ".claude/skills" ]]; then
        if [[ -L "$base/$rel/$name" ]]; then
          continue
        fi
      fi
      if [[ -e "$base/$rel/$name" || -L "$base/$rel/$name" ]]; then
        fail "upgrade legacy: leftover $base/$rel/$name"
        rm -rf "$base"
        return
      fi
      if find "$base/.agents/.skill-trash" -path "*/${rel}/${name}" | grep -q .; then
        moved=$((moved + 1))
      fi
    done
  done
  if ((moved == 0)); then
    fail "upgrade legacy: trash is empty"
    rm -rf "$base"
    return
  fi
  if ! assert_one_real_copy "$base" "global"; then
    fail "upgrade legacy: not one real copy after install"
    rm -rf "$base"
    return
  fi
  pass "upgrade from legacy"
  rm -rf "$base"
}

# --- 3. Doctor before/after ---
test_doctor() {
  local scope="$1" label="$2"
  local base before after out rc=0 name rel trash_before trash_after
  base="$(mktemp -d "${TMPDIR:-/tmp}/pstack-contract-doctor.XXXXXX")"
  seed_harness_dirs "$base"
  seed_legacy "$base"
  before="$(tree_fingerprint "$base")"
  set +e
  out="$(run_doctor "$base" "$scope" 2>&1)"
  rc=$?
  set -e
  after="$(tree_fingerprint "$base")"
  if [[ "$rc" -ne 1 ]]; then
    fail "$label: doctor exit $rc, expected 1"
    rm -rf "$base"
    return
  fi
  if [[ "$before" != "$after" ]]; then
    fail "$label: doctor wrote to disk"
    rm -rf "$base"
    return
  fi
  for name in "${NAMES[@]}"; do
    for rel in "${LEGACY_GLOBAL[@]}"; do
      if [[ "$out" != *"$base/$rel/$name"* ]]; then
        fail "$label: doctor did not list $base/$rel/$name"
        rm -rf "$base"
        return
      fi
    done
  done
  set +e
  out="$(run_doctor "$base" "$scope" --fix 2>&1)"
  rc=$?
  set -e
  if [[ "$rc" -ne 0 ]]; then
    fail "$label: doctor --fix exit $rc: $out"
    rm -rf "$base"
    return
  fi
  if [[ ! -d "$base/.agents/.skill-trash" ]]; then
    fail "$label: doctor --fix did not create trash"
    rm -rf "$base"
    return
  fi
  if ! assert_one_real_copy "$base" "$scope"; then
    fail "$label: doctor --fix did not leave one real copy"
    rm -rf "$base"
    return
  fi
  set +e
  out="$(run_doctor "$base" "$scope" 2>&1)"
  rc=$?
  set -e
  if [[ "$rc" -ne 0 ]]; then
    fail "$label: doctor after fix exit $rc: $out"
    rm -rf "$base"
    return
  fi
  trash_before="$(tree_fingerprint "$base/.agents/.skill-trash")"
  set +e
  out="$(run_doctor "$base" "$scope" --fix 2>&1)"
  rc=$?
  set -e
  trash_after="$(tree_fingerprint "$base/.agents/.skill-trash")"
  if [[ "$rc" -ne 0 ]]; then
    fail "$label: second doctor --fix exit $rc: $out"
    rm -rf "$base"
    return
  fi
  if [[ "$trash_before" != "$trash_after" ]]; then
    fail "$label: second doctor --fix moved paths"
    rm -rf "$base"
    return
  fi
  if [[ "$out" != *"moved 0 path(s)"* ]]; then
    fail "$label: second doctor --fix did not report moved 0: $out"
    rm -rf "$base"
    return
  fi
  pass "$label"
  rm -rf "$base"
}

# --- 4. Broken link ---
test_broken_link() {
  local base out rc=0 adapter
  base="$(mktemp -d "${TMPDIR:-/tmp}/pstack-contract-broken.XXXXXX")"
  mkdir -p "$base/.claude/skills" "$base/.agents"
  adapter="$base/.claude/skills/$SAMPLE"
  ln -s "../../.agents/skills/$SAMPLE" "$adapter"
  set +e
  out="$(HOME="$base" "$INSTALL" doctor --global 2>&1)"
  rc=$?
  set -e
  if [[ "$rc" -ne 1 ]]; then
    fail "broken link: doctor exit $rc, expected 1"
    rm -rf "$base"
    return
  fi
  if [[ "$out" != *"broken-link"* || "$out" != *"$adapter"* ]]; then
    fail "broken link: doctor did not list broken-link $adapter: $out"
    rm -rf "$base"
    return
  fi
  set +e
  out="$(HOME="$base" "$INSTALL" doctor --global --fix 2>&1)"
  rc=$?
  set -e
  if [[ -e "$adapter" || -L "$adapter" ]]; then
    fail "broken link: --fix left $adapter"
    rm -rf "$base"
    return
  fi
  if ! find "$base/.agents/.skill-trash" -name "$SAMPLE" | grep -q .; then
    fail "broken link: trash does not hold $SAMPLE"
    rm -rf "$base"
    return
  fi
  pass "broken link"
  rm -rf "$base"
}

# --- 5. Install twice ---
test_install_twice() {
  local base first second
  base="$(mktemp -d "${TMPDIR:-/tmp}/pstack-contract-twice.XXXXXX")"
  seed_harness_dirs "$base"
  HOME="$base" "$INSTALL" --global >/dev/null
  first="$(tree_fingerprint "$base")"
  HOME="$base" "$INSTALL" --global >/dev/null
  second="$(tree_fingerprint "$base")"
  if [[ "$first" != "$second" ]]; then
    fail "install twice: tree changed"
    rm -rf "$base"
    return
  fi
  pass "install twice"
  rm -rf "$base"
}

# --- 7. fx doctor skills ---
test_fx() {
  local base out
  if ! command -v fx >/dev/null 2>&1; then
    printf 'SKIP fx doctor skills (fx is not installed on this runner)\n'
    return
  fi
  base="$(mktemp -d "${TMPDIR:-/tmp}/pstack-contract-fx.XXXXXX")"
  seed_harness_dirs "$base"
  HOME="$base" "$INSTALL" --global >/dev/null
  set +e
  out="$(HOME="$base" fx doctor skills 2>&1)"
  set -e
  local name count
  for name in pstack "$SAMPLE"; do
    count="$(printf '%s\n' "$out" | grep -c "$name" || true)"
    if [[ "$count" -ne 1 ]]; then
      fail "fx doctor skills: $name listed $count time(s)"
      rm -rf "$base"
      return
    fi
  done
  pass "fx doctor skills"
  rm -rf "$base"
}

echo "pack skills: $SKILL_COUNT"
if [[ "$SKILL_COUNT" -ne 61 ]]; then
  fail "expected 61 skills, got $SKILL_COUNT"
fi

test_clean_install global "clean install global"
test_upgrade_legacy
test_doctor global "doctor before/after global"
test_broken_link
test_install_twice
test_clean_install project "clean install project"
test_doctor project "doctor before/after project"
test_fx

printf '%s PASS, %s FAIL\n' "$PASS" "$FAIL"
if [[ "$FAIL" -ne 0 ]]; then
  exit 1
fi
exit 0
