#!/bin/bash

# test_prod.sh: production-readiness batch — B1/B2/S1/check, per-case fresh HOMEs.
# Run with: bash tests/test_prod.sh

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRIPT="$PROJECT_DIR/src/git-persona"

PASS=0
FAIL=0
FAILED_TESTS=()

BASE="$(mktemp -d)"
export GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME GIT_CONFIG_GLOBAL SSH_AUTH_SOCK GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

new() {
    HOME="$(mktemp -d "$BASE/h.XXXXXX")"
    export HOME
    cd "$HOME" || exit 1
}

gp() { bash "$SCRIPT" "$@"; }

ident() { git -C "$1" var GIT_AUTHOR_IDENT 2>/dev/null | sed 's/ [0-9]* [+-][0-9]*$//'; }

ok() {
    if [ "$2" = "$3" ]; then
        PASS=$((PASS + 1)); echo "  PASS: $1"
    else
        FAIL=$((FAIL + 1)); FAILED_TESTS+=("$1")
        echo "  FAIL: $1"; echo "    expected: [$2]"; echo "    actual:   [$3]"
    fi
}

ok_contains() {
    case "$3" in
        *"$2"*) PASS=$((PASS + 1)); echo "  PASS: $1" ;;
        *) FAIL=$((FAIL + 1)); FAILED_TESTS+=("$1"); echo "  FAIL: $1"; echo "    expected to contain: [$2]"; echo "    actual: [$3]" ;;
    esac
}

echo "== B1 prevention: global identity set after create cannot win"
new
gp create work Work w@work.com ~/work --no-ssh-key >/dev/null 2>&1
git init -q work/r
git config --global user.name Home; git config --global user.email h@home.com
ok "B1 repo keeps profile identity" "Work <w@work.com>" "$(ident work/r)"

echo "== B1/D1 regression: set, unset all, set again"
git config --global --unset user.name
git config --global --unset user.email
git config --global user.name Home2; git config --global user.email h2@home.com
ok "D1 after unset+reset profile still wins" "Work <w@work.com>" "$(ident work/r)"
ok_contains "D1 user section survives unsets" "[user]" "$(cat ~/.gitconfig)"

echo "== B1/D2: global core.sshCommand set after create cannot win"
new
gp create work Work w@work.com ~/work >/dev/null 2>&1
git init -q work/r
git config --global core.sshCommand "ssh -i /tmp/WRONG"
ok "D2 profile key wins over later global" "ssh -i '$HOME/.ssh/id_ed25519_git_work' -o IdentitiesOnly=yes" "$(git -C work/r config core.sshCommand)"

echo "== B1 repair: handcrafted inversion detected and fixed"
new
gp create work Work w@work.com ~/work --no-ssh-key >/dev/null 2>&1
cat > ~/.gitconfig <<EOF
[includeIf "gitdir:$HOME/work/"]
    path = $HOME/.config/git-persona/profiles/work.gitconfig

[user]
	name = Home
	email = h@home.com
EOF
mkdir -p work/r; git init -q work/r 2>/dev/null
ok "B1 inversion really broken before fix" "Home <h@home.com>" "$(ident work/r)"
gp check >/dev/null 2>&1
ok "check exit 1 on inversion" "1" "$?"
gp check --fix >/dev/null 2>&1
ok "B1 fixed: profile identity after repair" "Work <w@work.com>" "$(ident work/r)"
cp ~/.gitconfig "$BASE/fixrun1"
gp check --fix >/dev/null 2>&1
cmp -s "$BASE/fixrun1" ~/.gitconfig
ok "check --fix idempotent" "0" "$?"
gp check >/dev/null 2>&1
ok "check clean after fix" "0" "$?"

echo "== B2: nested folders, child created before parent"
new
gp create work Work w@work.com ~/devwork --no-ssh-key >/dev/null 2>&1
mkdir -p dev/work
gp use-folder work ~/dev/work >/dev/null 2>&1
gp create personal Pers p@p.com ~/dev --no-ssh-key >/dev/null 2>&1
git init -q dev/work/r
ok "B2 deeper rule wins any order" "Work <w@work.com>" "$(ident dev/work/r)"
mkdir -p dev/plain; git init -q dev/plain
ok "B2 shallow rule still applies outside nest" "Pers <p@p.com>" "$(ident dev/plain)"

echo "== B2/D3: keyless nested in keyed gets explicit default, standalone keyless does not"
new
gp create outer O o@o.com ~/dev >/dev/null 2>&1
mkdir -p dev/inner
gp create inner I i@i.com ~/dev/inner --no-ssh-key >/dev/null 2>&1
ok "D3 nested keyless neutralizes inherited key" "ssh" "$(git config --file ~/.config/git-persona/profiles/inner.gitconfig core.sshCommand 2>/dev/null)"
gp create solo S s@s.com ~/solo --no-ssh-key >/dev/null 2>&1
ok "D3 standalone keyless leaves ssh alone" "" "$(git config --file ~/.config/git-persona/profiles/solo.gitconfig core.sshCommand 2>/dev/null)"

echo "== D3: user's own global sshCommand is copied, not hidden"
new
git config --global core.sshCommand "ssh -i /my/own-key"
gp create outer O o@o.com ~/dev >/dev/null 2>&1
mkdir -p dev/inner
gp create inner I i@i.com ~/dev/inner --no-ssh-key >/dev/null 2>&1
ok "D3 user global command copied into nest" "ssh -i /my/own-key" "$(git config --file ~/.config/git-persona/profiles/inner.gitconfig core.sshCommand 2>/dev/null)"

echo "== D4: cluster sorted by real-path depth, not logical depth"
new
mkdir -p deep/nested shallow/sub
ln -s ~/shallow ~/deep/nested/link
# rule for the link path: logical depth 3, real depth 1 (~/shallow)
gp create shallowprof SP sp@x.com ~/deep/nested/link --no-ssh-key >/dev/null 2>&1
# rule for shallow/sub: logical depth 2, real depth 2 — deeper, must sort later
gp create subprof SUB sub@x.com ~/shallow/sub --no-ssh-key >/dev/null 2>&1
pos_link=$(grep -n "deep/nested/link" ~/.gitconfig | head -1 | cut -d: -f1)
pos_sub=$(grep -n "shallow/sub" ~/.gitconfig | head -1 | cut -d: -f1)
if [ -n "$pos_link" ] && [ -n "$pos_sub" ] && [ "$pos_link" -lt "$pos_sub" ]; then
    PASS=$((PASS + 1)); echo "  PASS: D4 real-depth sort order"
else
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("D4 real-depth sort"); echo "  FAIL: D4 real-depth sort order (link at $pos_link, sub at $pos_sub)"
fi

echo "== S1: concurrent creates keep every rule"
new
for i in 1 2 3 4 5 6 7 8; do gp create "p$i" N "p$i@x.com" ~/p$i --no-ssh-key >/dev/null 2>&1 & done
wait
rules=$(grep -c includeIf ~/.gitconfig)
ok "S1 all 8 rules survive concurrency" "8" "$rules"

echo "== S1: foreign lock is never removed, command fails naming it"
new
gp create a A a@a.com ~/a --no-ssh-key >/dev/null 2>&1
echo "99999" > ~/.gitconfig.lock
out=$(gp create b B b@b.com ~/b --no-ssh-key 2>&1)
rc=$?
ok "S1 command fails under foreign lock" "1" "$rc"
ok_contains "S1 failure names the lock" "lock" "$out"
ok "S1 foreign lock left in place" "99999" "$(cat ~/.gitconfig.lock 2>/dev/null)"

echo "== check: user includeIf is never silently reordered"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p w/special
cat >> ~/.gitconfig <<EOF

[includeIf "gitdir:$HOME/w/special/"]
    path = $HOME/mine.inc
EOF
echo "[user]
	email = mine@x.com" > ~/mine.inc
out=$(gp check --fix 2>&1)
if echo "$out" | grep -qi "manual\|review\|your\|mine.inc"; then
    PASS=$((PASS + 1)); echo "  PASS: user includeIf surfaced in output"
else
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("user includeIf surfaced"); echo "  FAIL: user includeIf surfaced in output: [$out]"
fi
grep -q "mine.inc" ~/.gitconfig && keep=1 || keep=0
ok "user include block preserved" "1" "$keep"

echo "== robustness: junk base_dir in a conf never hangs check"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf 'id="junk"\nname="J"\nemail="j@x.com"\nbase_dir="x"\nkey_file=""\nprofile_file=""\nkey_owned="0"\n' > ~/.config/git-persona/profiles/junk.conf
out=$(timeout 10 bash "$SCRIPT" check 2>&1)
rc=$?
if [ "$rc" -le 1 ]; then
    PASS=$((PASS + 1)); echo "  PASS: junk base_dir does not hang check"
else
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("junk base_dir hang"); echo "  FAIL: check hung or errored on junk base_dir (rc=$rc)"
fi

echo "== check exit codes on clean tree"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp check >/dev/null 2>&1
ok "check exit 0 when clean" "0" "$?"

echo "== dangling include after manual profile deletion"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
rm -rf ~/.config/git-persona/profiles
gp check >/dev/null 2>&1
ok "check exit 1 on dangling include" "1" "$?"
gp check --fix >/dev/null 2>&1
gp check >/dev/null 2>&1
ok "dangling include repaired" "0" "$?"
n_rules=$(grep -c includeIf ~/.gitconfig 2>/dev/null || true)
ok "includeIf block gone after repair" "0" "${n_rules:-0}"

echo ""
echo "============================================"
echo "Results: $PASS passed, $FAIL failed"
echo "============================================"
if [ "$FAIL" -gt 0 ]; then
    for t in "${FAILED_TESTS[@]}"; do echo "  - $t"; done
    exit 1
fi
echo "All tests passed!"
rm -rf "$BASE"
exit 0
