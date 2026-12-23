# Configuration

## File locations

### Script

```
~/.local/bin/git-persona
```

### Profile metadata

```
~/.config/git-persona/profiles/<id>.conf
```

Each file is a simple `key="value"` file. `git-persona` parses it line by line and never executes it. Values are escaped so the file stays safe to source from bash:

```ini
id="work"
name="Work Name"
email="work@example.com"
base_dir="/home/user/dev/work"
key_file="/home/user/.ssh/id_ed25519_git_work"
profile_file="/home/user/.config/git-persona/profiles/work.gitconfig"
key_owned="1"
```

`profile_file` is informational. `git-persona` always uses `<id>.gitconfig` next to the conf and ignores any other value with a warning.

`key_file` is empty for profiles created with `--no-ssh-key`. `key_owned` is `1` when `git-persona` generated the key and `0` when it reused a key that already existed; `delete --with-keys` only removes keys recorded with `key_owned="1"` (profiles created before 1.4.0 have no such field, so their key is kept and you remove it by hand), and only the key named exactly `~/.ssh/id_ed25519_git_<id>` for the profile being deleted, never another profile's key.

### Profile configs

```
~/.config/git-persona/profiles/<id>.gitconfig
```

Each file contains the Git config for that profile. With SSH key (default):

```ini
[user]
	name = Work Name
	email = work@example.com
[core]
	sshCommand = ssh -i '/home/user/.ssh/id_ed25519_git_work' -o IdentitiesOnly=yes
```

Without SSH key (`--no-ssh-key`):

```ini
[user]
	name = Work Name
	email = work@example.com
```

These files are written with `git config --file`, so names and emails containing quotes, `#`, `;` or backslashes are escaped correctly. Names and emails containing control characters (including newlines) are rejected.

### SSH keys

```
~/.ssh/id_ed25519_git_<id>
~/.ssh/id_ed25519_git_<id>.pub
```

Keys are named with a `git_` prefix to distinguish them from other SSH keys.

### Main Git config

```
~/.gitconfig
```

If `~/.gitconfig` is a symlink (for example managed by a dotfiles tool), edits are written through the link and the link is kept. Before each change the previous content is saved to `~/.config/git-persona/gitconfig.bak`. Section names, key spacing and quoting are read the way git reads them, so hand-edited blocks are found. Patterns broader than a single folder (such as `gitdir:work/` or glob patterns) are not treated as the folder's block, because adding a profile to them would also apply it to other folders; a separate precise block is added instead. Only the `includeIf` blocks that `git-persona` manages are added or removed; the rest of the file is left as it was.

`git-persona` adds `includeIf` blocks to this file:

```ini
[includeIf "gitdir:/home/user/dev/work/"]
    path = /home/user/.config/git-persona/profiles/work.gitconfig
```

## How includeIf works

Git's `includeIf` directive applies a config file only when the current repository is under the specified path.

Directories whose path contains `"`, `\`, `*`, `?` or `[` are rejected, because those characters change how `gitdir:` matches.

The `gitdir:` pattern matches by the location of the repository (its `.git` directory), not the working tree. For ordinary repos they are the same place. A linked worktree follows its main repository's location: a worktree inside the folder whose main repo lives elsewhere is NOT covered, and a worktree outside the folder whose main repo lives inside IS covered. Pin those repos directly with `git persona use`. The trailing `/` is important — it ensures subdirectories are matched.

When you run `git config user.email` inside a repo under `~/dev/work/`, Git checks the `includeIf` rules, finds a match, loads `work.gitconfig`, and returns `work@example.com`.

## Multiple folders per profile

A single profile can be applied to multiple folders:

```bash
git-persona use-folder work ~/dev/work
git-persona use-folder work ~/projects/client-a
git-persona use-folder work ~/projects/client-b
```

This adds multiple `includeIf` entries pointing to the same profile config.

## Custom install location

By default, the script installs to `~/.local/bin/`. To install elsewhere:

```bash
make install PREFIX=/usr/local
```

## Removing all data

```bash
git persona uninstall
```

One command removes every folder rule from `~/.gitconfig`, the seeded sections if still pristine, and all profiles — listing what will go and asking first. SSH keys are kept deliberately. Removing the data directory by hand instead is a hazard: the includeIf rules stay behind, git silently ignores the missing files, and every repo falls back to the global identity with no error.

## Dependencies

`git-persona` has no external dependencies beyond standard system tools:

- **bash** 3.2+ — the script itself
- **git** 2.13+ — for `includeIf` support and config manipulation
- **openssh** — for `ssh-keygen` to generate SSH keys

Beyond bash itself it needs only the standard unix userland — sed, sort, tr, grep — which every Linux (including Alpine) and macOS already has. Works on any Linux and macOS.

## Repo-local pin records

`git persona use` records what it pins in the repo's own `.git/config` under the `persona` section: `persona.profile`, `persona.pinned-name`, `persona.pinned-email` and `persona.pinned-sshcommand`. `git persona unuse` uses the record to tell a pin from your own edits — values you changed after pinning are named and kept — and to clean repos whose profile has since been deleted. The keys are inert metadata as far as git is concerned; `unuse` removes the section when it unpins. When `use` is about to replace a local value that is not a persona pin, it prints the old value first, because the replacement cannot be undone.

`git persona uninstall` removes the folder rules, the seeded sections and the profiles it can prove are its own. It keeps every backup of your `~/.gitconfig` in `~/.config/git-persona` and prints where they are — the newest is the way back if a removal went wrong — and it keeps, and names, any file it cannot prove it wrote, along with every SSH key.

## Commit signing

git-persona does not manage commit signing. A global `user.signingkey` stays active in every profile, which links the identities the tool keeps apart: a work commit signed with the personal key names its owner either way.

To sign differently per profile, use your own `includeIf` blocks placed after the persona rules in `~/.gitconfig` — git-persona never reorders user-owned sections across its own. Inside the included file set `user.signingkey` (and `commit.gpgsign` if it is off globally). The folder rules in effect for a repo are exactly what `git persona check` and `git persona current` audit, so a signing override that changes the commit identity is reported, while one that only changes the key is not.
