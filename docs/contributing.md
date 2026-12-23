# Contributing

Contributions are welcome. This is a small project, so the process is lightweight.

## Development

```bash
git clone git@github.com:balaianu/git-persona.git
cd git-persona
```

The main script is in `src/git-persona`. Edit it directly.

### Testing

Run the full test suite:

```bash
make test
```

This runs both suites: `tests/test_basic.sh` (the original behavior contract) and `tests/test_prod.sh` (the production-readiness batch). CI runs them on ubuntu, macOS — where the bash 3.2 compatibility requirement is real, not aspirational — and Alpine/musl. Or directly:

```bash
bash tests/test_basic.sh
```

The test suite uses an isolated temp directory as `HOME`, so it won't touch your real profiles or SSH keys. It covers:

- Syntax validation
- Version and help output
- Profile creation with SSH key (default)
- Profile creation with `--no-ssh-key` (no key, no sshCommand)
- Profile listing
- Duplicate profile rejection
- Current profile detection (in repo, in base dir, outside)
- Per-repo profile application (with and without key)
- Per-folder profile application
- Profile deletion (default: keeps keys)
- Profile deletion with `--with-keys` (removes keys)
- Flag ordering (flags before and after positional args)
- Error handling (non-existent profiles, non-repo use)
- Git extension invocation (`git persona`)

## Submitting changes

1. Fork the repository
2. Create a feature branch: `git checkout -b my-feature`
3. Make your changes in `src/git-persona`
4. Run `make test` to verify
5. Commit with a clear message
6. Push and open a pull request

## The home isolation rule

Every test, repro, and manual experiment must run with a throwaway `HOME`. The suites create per-case temporary homes and carry a dead-man's switch that aborts if the test `HOME` is empty or equal to the real one. If you write a manual repro in your own shell, capture the real home first, set the test home in the same breath as creating it, and put the guard at the top:

```bash
REAL_HOME="$HOME"
export HOME=$(mktemp -d)
[ -n "$HOME" ] && [ "$HOME" != "$REAL_HOME" ] || exit 1
```

Never let a repro write `~/` unqualified. The tool edits identity configuration, so a mistake in this discipline overwrites real files with no backup.

## Portability

bash 3.2+ only: no associative arrays, no `mapfile`, no `${var,,}` case operations, no negative array indexing. Use the existing helpers.

## Code style

- Use `bash` with `set -euo pipefail`
- Prefer pure bash for text manipulation in hot paths — the audit loop forks once per external command, and fork cost dominates — but standard unix tools (sed, sort, tr, grep) are fine where clarity wins; never Python, jq, or awk
- Profile metadata is stored as `key="value"` files that are parsed, never sourced, by the script
- Keep functions small and focused
- Use `local` variables inside functions
- Quote all variable expansions

## Reporting bugs

Open an issue on GitHub with:

- Your OS and version
- Bash version (`bash --version`)
- Git version (`git --version`)
- OpenSSH version (`ssh -V`)
- The exact command you ran
- The output or error you got

## Linting

CI runs [shellcheck](https://www.shellcheck.net/) at warning severity on `src/git-persona`. Run it before submitting — the tree is clean today and should stay that way. Where a warning is wrong by design (the script parses tilde strings as data, for instance), prefer a targeted file-level disable with a comment explaining why over contorting correct code.
