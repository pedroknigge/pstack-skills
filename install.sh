#!/usr/bin/env bash
# Install the pstack-skills pack (parent pstack + every ps-* leaf).
# `npx skills add pedroknigge/pstack-skills -g -y` is the primary path.
# This script writes one real copy per skill under .agents/skills and a
# Claude Code adapter symlink when Claude is present. fx reads .agents/skills;
# a second copy under .fx/skills would make $pstack load neither.
set -euo pipefail

REPO_URL="${PSTACK_SKILLS_REPO:-https://github.com/pedroknigge/pstack-skills.git}"
PACK_NAME="pstack-skills"

SRC="$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)"
cleanup_src=""
MODE="global"
ROOT_OVERRIDE=""
UNINSTALL=0
DOCTOR=0
DOCTOR_FIX=0
DOCTOR_JSON=0

usage() {
  cat <<EOF
Usage: ./install.sh [--global|--project|--root PATH] [--uninstall] [--help]
       ./install.sh doctor [--global|--project|--root PATH] [--fix] [--json]

  --global     Install under \$HOME (default)
  --project    Install under the current workspace
  --root PATH  Project-style scope under PATH
  --uninstall  Remove canonical copies, Claude adapters, and owned legacy copies

  doctor       Dry-run scan for duplicate and legacy copies (writes nothing)
  doctor --fix Move owned duplicates and legacy copies into .agents/.skill-trash
  doctor --json  Machine-readable doctor report

Writes every folder in skills/ (pstack parent + ps-* leaves) to .agents/skills.
Claude Code gets an adapter symlink. Other harness folders are not written.
fx reads .agents/skills; invoke with \$pstack or \$ps-<slug>.
Idempotent: a second install leaves the same tree. Ends with legacy cleanup
for this pack's skill names only.
EOF
}

if [[ "${1:-}" == "doctor" ]]; then
  DOCTOR=1
  shift
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --global) MODE="global"; shift ;;
    --project) MODE="project"; shift ;;
    --root)
      [[ $# -ge 2 ]] || { echo "--root needs a path" >&2; usage; exit 2; }
      MODE="project"
      ROOT_OVERRIDE="$2"
      shift 2
      ;;
    --uninstall) UNINSTALL=1; shift ;;
    --fix) DOCTOR_FIX=1; shift ;;
    --json) DOCTOR_JSON=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage; exit 2 ;;
  esac
done

if [[ "$DOCTOR" -eq 0 && ( "$DOCTOR_FIX" -eq 1 || "$DOCTOR_JSON" -eq 1 ) ]]; then
  echo "--fix and --json require doctor" >&2
  usage
  exit 2
fi

have_local() {
  [[ -n "${SRC}" && -f "${SRC}/skills/pstack/SKILL.md" && -d "${SRC}/skills" && -f "${SRC}/skill-place.sh" ]]
}

if ! have_local; then
  SRC="$(mktemp -d "${TMPDIR:-/tmp}/pstack-skills-install.XXXXXX")"
  cleanup_src="$SRC"
  git clone --depth 1 "$REPO_URL" "$SRC" >/dev/null
fi

trap '[[ -n "$cleanup_src" ]] && rm -rf "$cleanup_src"' EXIT

# shellcheck source=skill-place.sh
source "${SRC}/skill-place.sh"

place_args=()
if [[ -n "$ROOT_OVERRIDE" ]]; then
  place_args+=(--root "$ROOT_OVERRIDE")
elif [[ "$MODE" == "project" ]]; then
  place_args+=(--project)
else
  place_args+=(--global)
fi
if [[ "$DOCTOR_JSON" -eq 1 ]]; then
  place_args+=(--json)
fi
if [[ "$DOCTOR_FIX" -eq 1 ]]; then
  place_args+=(--fix)
fi

skill_place_configure "${place_args[@]}"

skill_names() {
  local d
  for d in "${SRC}/skills"/*; do
    [[ -d "$d" && -f "$d/SKILL.md" ]] || continue
    basename "$d"
  done
}

names="$(skill_names)"
if [[ -z "$names" ]]; then
  echo "no skills found under ${SRC}/skills" >&2
  exit 1
fi
skill_count=$(printf '%s\n' "$names" | grep -c . || true)

NAME_ARR=()
while IFS= read -r name; do
  [[ -n "$name" ]] || continue
  NAME_ARR+=("$name")
done <<< "$names"

if [[ "$DOCTOR" -eq 1 ]]; then
  set +e
  skill_place_doctor "${NAME_ARR[@]}"
  rc=$?
  set -e
  exit "$rc"
fi

if [[ "$UNINSTALL" -eq 1 ]]; then
  removed=0
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    skill_place_uninstall "$name"
    removed=$((removed + 1))
  done <<< "$names"
  echo "removed ${removed} skill(s) (${skill_count} skills in pack)"
  exit 0
fi

copied=0
while IFS= read -r name; do
  [[ -n "$name" ]] || continue
  skill_place_install "${SRC}/skills/${name}" "$name"
  copied=$((copied + 1))
done <<< "$names"

base="${SKILL_PLACE_ROOT}"
echo "installed ${copied} skill(s) → ${base}/.agents/skills"
echo "generic: ${base}/.agents/skills/{pstack,ps-*}"
echo "claude: adapter ${base}/.claude/skills/<name> -> ../../.agents/skills/<name> when Claude is present"
echo "fx: reads ${base}/.agents/skills; invoke with \$pstack or \$ps-<slug>"
echo "doctor: ./install.sh doctor"
echo "or: npx skills add pedroknigge/${PACK_NAME} -g -y"
