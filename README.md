# git-persona

> **Never commit with the wrong Git identity again.**
>
> Automatically switch Git name, email, and SSH key based on repository location using Git's built-in `includeIf` feature.

[![Tests](https://github.com/balaianu/git-persona/actions/workflows/tests.yml/badge.svg)](https://github.com/balaianu/git-persona/actions/workflows/tests.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT) [![Version](https://img.shields.io/github/v/release/balaianu/git-persona?color=green)](https://github.com/balaianu/git-persona/releases) [![Bash](https://img.shields.io/badge/bash-3.2%2B-green.svg)](https://www.gnu.org/software/bash/) [![Buy Me A Coffee](https://img.shields.io/badge/☕-Buy%20Me%20A%20Coffee-yellow)](https://buymeacoffee.com/balaianu)

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/balaianu/git-persona/main/install.sh | bash
```

The installer downloads the **latest release** (not the moving `main` branch) into `~/.local/bin`, verifies it before replacing anything, and prints PATH instructions if needed. Pin a specific release with `GIT_PERSONA_REF=vX.Y.Z`.

From source instead: `git clone` this repo, then `make install`.

## Two profiles, sixty seconds

```bash
git persona create work "Work Name" work@example.com ~/dev/work
git persona create personal "Personal Name" personal@example.com ~/dev/personal
```

Each command generates an SSH key, wires a folder rule into `~/.gitconfig`, and prints the public key. Add each key to the corresponding account on your Git host — GitHub, GitLab, Bitbucket, or anywhere else SSH keys are used — then test it with `ssh -T git@<host>`.

Every repo under `~/dev/work/` now commits as work. Every repo under `~/dev/personal/` commits as personal. Nothing else to configure, per repo, ever again.

## Verify

```bash
cd ~/dev/work/some-repo
git persona check      # audits the whole setup, exits nonzero on hazards
git persona current    # what git will actually commit as, right here
```

`current` judges what git really resolves in the repo — environment variables, repo config and includes included — never just what the profile claims. It exits 0 when the right identity is in effect, 1 when a profile applies but something diverges, 2 when no profile applies — so it works in hooks and scripts.

**Already a user upgrading?** Run `git persona check --fix` once after installing. Ordering hazards in existing setups repair themselves, and setups that predate the protective `[user]`/`[core]` sections pick them up — without them, a later `git config --global` write can still land below the rules and silently override every profile.

## Why not plain includeIf?

Git's `includeIf` can do the folder switching by hand — and git-persona is exactly that underneath, no magic. What it adds is the part you would otherwise never audit: rules sorted so nested folders resolve correctly, protection against your own later `git config --global` silently overriding every profile, one SSH key per identity wired end-to-end, symlinked paths covered on both routes, and `check` — an audit that asks git what it will really do instead of assuming the file is right.

## Commands at a glance

| Command | What it does |
|---|---|
| `create <id> <name> <email> [dir]` | New profile + SSH key + folder rule |
| `list` | All profiles with every folder they rule |
| `edit <id> [--name=] [--email=]` | Change identity, keeping folders and key ownership |
| `delete <id> [--with-keys]` | Remove a profile and its rules (keys kept by default) |
| `use <id>` | Pin a profile into the current repo, above folder rules |
| `unuse` | Remove a pin from the current repo |
| `use-folder <id> <dir>` | Rule an additional folder |
| `unassign <id> <dir>` | Remove one folder rule |
| `current` | What git really commits as here — exits 0/1/2 |
| `check [--fix]` | Audit everything; repair the mechanical cases |
| `uninstall [--yes]` | Remove all rules, seeds and profiles (keys kept) |
| `skill` | The manual for AI agents, embedded at exactly this version |

The full reference with every flag: [docs/usage.md](docs/usage.md). How the wiring works under the hood: [docs/configuration.md](docs/configuration.md).

## Honest limits

- **Nested folders**: a profile folder inside another works — the deeper rule wins — but a keyless profile nested in a keyed one needs its explicit SSH neutralization, which `check` audits.
- **Linked worktrees and submodules** follow the repository's location, not the working tree's — that is git's own rule. A worktree whose main repo lives outside the covered folder is not covered; pin it with `git persona use`.
- **Commit signing** is not managed. A global `user.signingkey` signs in every profile, linking the identities this tool separates — see [docs/configuration.md](docs/configuration.md) for the per-profile pattern.
- **Symlinked folders** are covered on both the link and the real route automatically, but unusual symlink chains inside an already-covered tree can still surprise — `check` tells you what git actually resolves.
- **Generated keys have no passphrase by default** so scripts and agents work unattended. `create --ssh-passphrase` lets ssh-keygen prompt for one instead, and `ssh-keygen -p` adds one later.

## Troubleshooting

| Symptom | First move |
|---|---|
| Repo commits as the wrong identity | `git persona current` — it names both sides and the source file |
| Setup feels off after manual `git config` edits | `git persona check`, then `git persona check --fix` |
| Push asks for a password or is refused | Wrong or missing key: `ssh -T git@<host>` tests the key itself |
| `current` says no profile applies | The repo is outside every ruled folder — `use-folder` or `use` |
| A pinned repo still shows old values after `edit` | Pins are copies: rerun `git persona use <id>` inside the repo |

## Update and uninstall

One-liner installs: re-run the same install command — it fetches the current release over the old binary. Source installs: `git pull && make update`.

```bash
git persona uninstall        # removes rules, seeds and profiles — keys are kept
rm ~/.local/bin/git-persona  # then remove the binary itself
```

## Requirements and compatibility

- Bash 3.2+ (including the macOS default), Git 2.13+, OpenSSH
- **Tested in CI**: Ubuntu, macOS, Alpine — 260+ assertions on every push
- Expected to work anywhere bash and git run, including WSL and Git Bash; those two are not in CI, so please report what you find
- `#!/bin/bash` is required in the shebang sense: systems without that path (NixOS being the known one) need the script invoked as `bash git-persona` or the binary patched

## Contributing, security, license

Contributions welcome — see [docs/contributing.md](docs/contributing.md). Security issues: see [SECURITY.md](SECURITY.md). MIT licensed. If this saved you a force-push: [buy me a coffee](https://buymeacoffee.com/balaianu).
