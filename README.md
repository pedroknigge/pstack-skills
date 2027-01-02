# pstack-skills

Website: [https://pedroknigge.github.io/pstack-skills/](https://pedroknigge.github.io/pstack-skills/)

pstack-skills is an installable Agent Skills pack. The parent router is `pstack`. Each leaf folder is `ps-*`.
Upstream origin is the **Cursor pstack plugin** (poteto / Lauren Tan).
That plugin is not an official public GitHub repo yet.
Skill text, playbooks, and principles in this pack are a port of those Desktop leaves — names rewritten to `ps-*`, meaning preserved.
This repository (`pedroknigge/pstack-skills`) is the **public port** by Pedro Knigge.
Do not treat it as a poteto or Cursor release.
Packaging for this repo is MIT, Copyright (c) 2026 Pedro Knigge.
See [LICENSE](LICENSE).
Do not strip license or attribution from skill text.
[MIT](LICENSE)

## Install

Paste this into your coding agent:

```
Install the pstack-skills pack from https://github.com/pedroknigge/pstack-skills.
Follow skill install contract v1: write one real copy of each skill under .agents/skills
(folder name = frontmatter name), add a Claude Code adapter symlink only when Claude is
present, and write nothing under .fx/skills or other harness skill folders.
Then run ./install.sh doctor and report the result. Do not publish, tag, or file an issue.
```

Per-platform commands:

```bash
npx skills add pedroknigge/pstack-skills -g -y
```

`-g` installs globally. Omit `-g` to install into the current repo only. `-y` skips prompts.

`./install.sh` writes every folder under `skills/` once to `.agents/skills`, which [fx](https://fx.sh/docs/capabilities/skills) reads (`~/.agents/skills` globally, `.agents/skills` in a project). Claude Code does not read `.agents/skills`, so the installer adds `~/.claude/skills/<name>` → `../../.agents/skills/<name>` when Claude is present. Other harness folders are left alone. The default scope is your home directory.

```bash
./install.sh
./install.sh --project
./install.sh --uninstall
./install.sh doctor
./install.sh doctor --fix
./install.sh doctor --json
```

`./install.sh doctor` is a dry run: it lists canonical copies, Claude adapters, duplicate copies, legacy copies, broken links, and foreign folders, and writes nothing. Exit 0 means clean, 1 means findings, 2 means a usage error. `./install.sh doctor --fix` moves owned duplicate, legacy, redundant, and broken paths into `~/.agents/.skill-trash/<YYYYmmdd-HHMMSS>/` (project: `.agents/.skill-trash/<YYYYmmdd-HHMMSS>/`). Restore a moved path by copying or moving it back from that trash folder. Foreign folders (different frontmatter `name`, or no `SKILL.md`) are never touched.

Antigravity reads `.agents/skills`. The registry form that names those agents is:

```bash
npx skills add pedroknigge/pstack-skills -g -y -a antigravity -a antigravity-cli
```

Update a global install with `npx skills update pstack-skills -g -y`. After a release, follow [docs/release-checklist.md](docs/release-checklist.md).

## Invoke

Use `/pstack` or `/ps` when you have not named a leaf. Use `/ps-<slug>` when you have. On [fx](https://fx.sh/docs/capabilities/skills), invoke `$pstack` or `$ps-<slug>`. Routing for every leaf is [skills/pstack/SKILL.md](skills/pstack/SKILL.md).

fx 0.0.21 loads skills from `.fx/skills` and `.agents/skills` (project and home). Keep one copy of each name: a duplicate in `~/.fx/skills` and `~/.agents/skills` makes `$pstack` load neither. Prefer the `.agents/skills` copy that `./install.sh` writes. `/skills install` writes `~/.fx/skills`; use that path only when `.agents/skills` does not already hold this pack.

This pack is a public port of the Cursor pstack plugin (poteto / Lauren Tan). Leaf text keeps that upstream meaning. Several workflow skills (`ps-arena`, `ps-how`, `ps-swarm`, `ps-interrogate`, `ps-poteto-mode`, `ps-setup-pstack`) name Cursor Task subagents, `subagent_type` values such as `poteto-agent` and `comment-sicko`, `~/.cursor/rules/pstack-models.mdc`, AskQuestion, Custom Modes, and Cursor transcripts. fx has named subagents with optional `model` and `effort`, and `fx ask` waits for them. Map a Cursor Task spawn to an fx subagent when the host can do that work. Skip a Cursor-only step with a one-line note. `fx ask --no-save` cannot start subagents.

## Feature map

Runtime proofs are [docs/feature-map.md](docs/feature-map.md). Run them with `bash scripts/verify-pack.sh`.

## Version

The pack version is the `VERSION` file (`0.0.6`). History is [CHANGELOG.md](CHANGELOG.md).

## Report an issue

Search open issues, then file on [pedroknigge/pstack-skills](https://github.com/pedroknigge/pstack-skills) only after you confirm in the same turn.

```bash
scripts/ps-issue.sh --search "short query"
scripts/ps-issue.sh --title "short title" --label bug --body "what broke" --dry-run
```

The procedure is [skills/pstack/references/issue.md](skills/pstack/references/issue.md).
