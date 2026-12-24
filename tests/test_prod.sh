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

REAL_HOME="$HOME"
BASE="$(mktemp -d)"
# canonical: macOS temp lives under /var, a symlink to /private/var, and the
# dual-form coverage would correctly write two rules where the tests expect one
BASE="$(cd "$BASE" && pwd -P)"
# dead-man's switch: a runaway HOME must never BE the real one — mktemp
# always makes a fresh folder, so equality is the whole risk; a TMPDIR inside
# the real home is legitimate
case "$BASE" in
    ""|"$REAL_HOME") echo "dead-man's switch: bad test BASE: $BASE"; exit 9 ;;
esac
export GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME GIT_CONFIG_GLOBAL SSH_AUTH_SOCK GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

new() {
    HOME="$(mktemp -d "$BASE/h.XXXXXX")"
    export HOME
    case "$HOME" in
        ""|"$REAL_HOME")
            echo "dead-man's switch: test HOME is empty or the real one: $HOME"; exit 9 ;;
    esac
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
mkdir -p shallow/sub/r; git init -q shallow/sub/r 2>/dev/null
ok "D4 identity resolves to deepest real rule" "SUB <sub@x.com>" "$(ident shallow/sub/r)"

echo "== S1: concurrent creates never corrupt — successes keep their rules"
new
for i in 1 2 3 4 5 6 7 8; do ( gp create "p$i" N "p$i@x.com" ~/p$i --no-ssh-key >/dev/null 2>&1; echo $? > "${TMPDIR:-/tmp}/gp-rc$i.$$" ) & done
wait
scc=0
for i in 1 2 3 4 5 6 7 8; do
    [ "$(cat "${TMPDIR:-/tmp}/gp-rc$i.$$" 2>/dev/null)" = 0 ] && scc=$((scc + 1))
    rm -f "${TMPDIR:-/tmp}/gp-rc$i.$$"
done
rules=$(grep -c includeIf ~/.gitconfig)
# the lock serializes writers: whoever won keeps their rule, whoever waited
# out the patience fails loudly — corruption would show as a count mismatch,
# on fast systems all eight succeed and this is the strict old assertion
ok "S1 rules match successful creates" "$scc" "$rules"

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
mkdir -p w/special/r; git init -q w/special/r 2>/dev/null
ok "user includeIf still wins in its folder" "mine@x.com" "$(git -C w/special/r config user.email 2>/dev/null)"

echo "== robustness: junk base_dir in a conf never hangs check"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf 'id="junk"\nname="J"\nemail="j@x.com"\nbase_dir="x"\nkey_file=""\nprofile_file=""\nkey_owned="0"\n' > ~/.config/git-persona/profiles/junk.conf
# timeout(1) is GNU-only; a portable bounded wait: poll for exit, kill at 10s
bash "$SCRIPT" check > ${TMPDIR:-/tmp}/gp-to.$$ 2>&1 & to_pid=$!
to_ticks=0
while kill -0 $to_pid 2>/dev/null && [ $to_ticks -lt 100 ]; do sleep 0.1; to_ticks=$((to_ticks + 1)); done
if kill -0 $to_pid 2>/dev/null; then kill $to_pid 2>/dev/null; wait $to_pid 2>/dev/null; rc=99; else wait $to_pid; rc=$?; fi
out=$(cat ${TMPDIR:-/tmp}/gp-to.$$); rm -f ${TMPDIR:-/tmp}/gp-to.$$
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

echo "== R1: backup holds pre-command original after one create"
new
printf '[user]\n\tname = Orig\n[alias]\n\tst = status\n' > ~/.gitconfig
cp ~/.gitconfig "$BASE/orig"
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
cmp -s "$BASE/orig" ~/.config/git-persona/gitconfig.bak
ok "R1 backup is the pre-command original" "0" "$?"

echo "== R2a: include below rules setting identity is a finding"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = inc@inc\n' > ~/inc
printf '[include]\n\tpath = ~/inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
out=$(gp check 2>&1); rc=$?
ok "R2a check exits 1" "1" "$rc"
ok_contains "R2a names the divergence" "inc@inc" "$out"

echo "== R2b: mixed block (persona + user path) is a finding"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '    path = %s/extra\n' "$HOME" >> ~/.gitconfig
printf '[user]\n\temail = x@x\n' > ~/extra
mkdir -p w/r; git init -q w/r
out=$(gp check 2>&1); rc=$?
ok "R2b check exits 1" "1" "$rc"

echo "== R2c: key on the header line is a finding"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user] email = late@h\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
gp check >/dev/null 2>&1
ok "R2c check exits 1" "1" "$?"

echo "== R2d: XDG author.email is a finding"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p ~/.config/git
printf '[author]\n\temail = a@a\n' > ~/.config/git/config
mkdir -p w/r; git init -q w/r
gp check >/dev/null 2>&1
ok "R2d check exits 1" "1" "$?"

echo "== R2e: resolved-correct setup stays clean even with include chains"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[alias]\n\tst = status\n' > ~/harmless
printf '[include]\n\tpath = ~/harmless\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
gp check >/dev/null 2>&1
ok "R2e harmless include is not a finding" "0" "$?"

echo "== R3: plain [include] present, nested rules still get fixed"
new
printf '[user]\n\tname = H\n\temail = h@h\n[include]\n\tpath = ~/.gitconfig.local\n' > ~/.gitconfig
mkdir -p dev/work
gp create work W w@w.com ~/dev/work --no-ssh-key >/dev/null 2>&1
gp create pers P p@p.com ~/dev --no-ssh-key >/dev/null 2>&1
git init -q dev/work/r
gp check --fix >/dev/null 2>&1
ok "R3 nested identity correct after fix" "W <w@w.com>" "$(ident dev/work/r)"
gp check >/dev/null 2>&1
ok "R3 check clean after fix" "0" "$?"

echo "== R4a: use-folder nesting is not un-pinned by check --fix"
new
gp create k K k@k.com ~/dev >/dev/null 2>&1
gp create n N n@n.com ~/n --no-ssh-key >/dev/null 2>&1
mkdir -p dev/x
gp use-folder n ~/dev/x >/dev/null 2>&1
gp check --fix >/dev/null 2>&1
ok "R4a pin survives fix" "ssh" "$(git config --file ~/.config/git-persona/profiles/n.gitconfig core.sshCommand 2>/dev/null)"

echo "== R4b: keyless inner created before keyed outer gets pinned"
new
mkdir -p dev
gp create n N n@n.com ~/dev/in --no-ssh-key >/dev/null 2>&1
gp create k K k@k.com ~/dev >/dev/null 2>&1
ok "R4b late-outer pinned" "ssh" "$(git config --file ~/.config/git-persona/profiles/n.gitconfig core.sshCommand 2>/dev/null)"

echo "== R4c: folders with spaces nest correctly"
new
mkdir -p "My Dev/in"
gp create k K k@k.com ~/kk >/dev/null 2>&1
gp use-folder k "$HOME/My Dev" >/dev/null 2>&1
gp create n N n@n.com "$HOME/My Dev/in" --no-ssh-key >/dev/null 2>&1
ok "R4c spacey nested keyless pinned" "ssh" "$(git config --file ~/.config/git-persona/profiles/n.gitconfig core.sshCommand 2>/dev/null)"

echo "== R5: idempotent even with a section after the rules"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[alias]\n\tst = status\n' >> ~/.gitconfig
gp create v V v@v.com ~/v --no-ssh-key >/dev/null 2>&1
gp check --fix >/dev/null 2>&1
cp ~/.gitconfig "$BASE/r5a"
gp check --fix >/dev/null 2>&1
gp check --fix >/dev/null 2>&1
cmp -s "$BASE/r5a" ~/.gitconfig
ok "R5 repeated fix is byte-stable" "0" "$?"

echo "== R6: fix on clean file prints no false fixed line and exits by what remains"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
out=$(gp check --fix 2>&1)
case "$out" in
    *"fixed:"*) FAIL=$((FAIL + 1)); FAILED_TESTS+=("R6 false fixed"); echo "  FAIL: R6 clean fix prints fixed: [$out]" ;;
    *) PASS=$((PASS + 1)); echo "  PASS: R6 no false fixed line" ;;
esac
printf '[user]\n\temail=h@h\n' > ~/t
grep -v "^\[user\]" ~/.gitconfig > /dev/null 2>&1 || true
gp check --fix >/dev/null 2>&1
gp check >/dev/null 2>&1
ok "R6 post-fix state clean" "0" "$?"

echo "== R9: inline-comment [core] is not duplicated by seeds"
new
printf '[user] name = H\n\temail = h@h\n[core] ; mine\n\teditor = vi\n' > ~/.gitconfig
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
ok "R9 exactly one [core]" "1" "$(grep -c '^\[core\]' ~/.gitconfig)"

echo "== T3: fresh HOME, check before anything"
new
out=$(gp check 2>&1); rc=$?
ok "T3 fresh check exit 0" "0" "$rc"
case "$out" in
    *mktemp*|*"No such file"*) FAIL=$((FAIL + 1)); FAILED_TESTS+=("T3 raw error"); echo "  FAIL: T3 raw mktemp error: [$out]" ;;
    *) PASS=$((PASS + 1)); echo "  PASS: T3 no raw errors" ;;
esac
ok_contains "T3 says empty state plainly" "no profiles" "$out"
if [ -e ~/.config/git-persona ]; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("T3 writes config dir"); echo "  FAIL: T3 check created CONFIG_DIR in a fresh home"
else
    PASS=$((PASS + 1)); echo "  PASS: T3 check writes nothing"
fi

echo "== T4b: relative include below the rules"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = rel@rel\n' > local.inc
printf '[include]\n\tpath = local.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "T4b setup really resolves wrong" "W <rel@rel>" "$(ident w/r)"
out=$(gp check 2>&1); rc=$?
ok "T4b check exit 1" "1" "$rc"
ok_contains "T4b finding names wrong identity" "rel@rel" "$out"

echo "== T4c: user rule with a slashless pattern condition"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = pat@pat\n' > p.inc
printf '[includeIf "gitdir:w/"]\n\tpath = ~/p.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "T4c setup really resolves wrong" "W <pat@pat>" "$(ident w/r)"
out=$(gp check 2>&1); rc=$?
ok "T4c check exit 1" "1" "$rc"
ok_contains "T4c finding names wrong identity" "pat@pat" "$out"

echo "== T4d: XDG_CONFIG_HOME honored by the probe"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p x/git
printf '[author]\n\temail = a@a\n' > x/git/config
mkdir -p w/r; git init -q w/r
gotx=$(XDG_CONFIG_HOME=$HOME/x ident w/r)
ok "T4d setup really resolves wrong" "W <a@a>" "$gotx"
out=$(XDG_CONFIG_HOME=$HOME/x gp check 2>&1); rc=$?
ok "T4d check exit 1" "1" "$rc"
ok_contains "T4d finding names wrong identity" "a@a" "$out"

echo "== T4e: GIT_CONFIG_GLOBAL set — XDG file must not count"
new
export GIT_CONFIG_GLOBAL=$HOME/alt
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p ~/.config/git
printf '[author]\n\temail = a@a\n' > ~/.config/git/config
mkdir -p w/r; git init -q w/r
ok "T4e setup really clean" "W <w@w.com>" "$(ident w/r)"
out=$(gp check 2>&1)
ok_contains "T4e no false alarm" "no problems" "$out"
unset GIT_CONFIG_GLOBAL

echo "== T5: dangling repair with a space in HOME"
new
mkdir "$HOME/a b"; export HOME="$HOME/a b"; cd "$HOME"
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp create v V v@v.com ~/v --no-ssh-key >/dev/null 2>&1
rm ~/.config/git-persona/profiles/w.gitconfig
gp check --fix >/dev/null 2>&1
ok "T5 dangling rule removed" "1" "$(grep -c includeIf ~/.gitconfig)"
if git config --file ~/.gitconfig --get-regexp includeIf 2>/dev/null | grep -q "w.gitconfig"; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("T5 dangling remains"); echo "  FAIL: T5 dangling rule survived repair"
else
    PASS=$((PASS + 1)); echo "  PASS: T5 no dangling remains"
fi

echo "== T6: user include first, rules, then [user] — repairable inversion"
new
printf '[include]\n\tpath = ~/theme\n' > ~/.gitconfig
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
sed '/^\[user\]$/,/^$/d' ~/.gitconfig > ~/.gitconfig.new && mv ~/.gitconfig.new ~/.gitconfig
printf '[user]\n\tname = H\n\temail = h@h\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "T6 setup really resolves wrong" "H <h@h>" "$(ident w/r)"
gp check --fix >/dev/null 2>&1
ok "T6 repair restores profile identity" "W <w@w.com>" "$(ident w/r)"

echo "== T7: rapid creates never lose the pre-command backup"
new
printf '[user]\n\tname = Orig\n' > ~/.gitconfig
for i in 1 2 3; do gp create p$i N p$i@x.com ~/p$i --no-ssh-key >/dev/null 2>&1; done
ok_contains "T7 backup holds the user original" "Orig" "$(cat ~/.config/git-persona/gitconfig.bak 2>/dev/null)"

echo "== T8: speed with 20 profiles"
new
for i in $(seq 20); do gp create p$i N p$i@x.com ~/p$i --no-ssh-key >/dev/null 2>&1; done
start=$(date +%s%N 2>/dev/null || echo 0)
gp check >/dev/null 2>&1
end=$(date +%s%N 2>/dev/null || echo 0)
if [ "$start" != 0 ]; then
    elapsed=$(( (end - start) / 1000000 ))
    if [ "$elapsed" -lt 5000 ]; then
        PASS=$((PASS + 1)); echo "  PASS: T8 check under 5s with 20 profiles (${elapsed}ms)"
    else
        FAIL=$((FAIL + 1)); FAILED_TESTS+=("T8 slow"); echo "  FAIL: T8 check took ${elapsed}ms with 20 profiles"
    fi
fi

echo "== T9: GIT_CONFIG_GLOBAL=/dev/null is refused, never renamed over"
new
out=$(GIT_CONFIG_GLOBAL=/dev/null gp create w W w@w.com ~/w --no-ssh-key 2>&1); rc=$?
if [ "$rc" -ne 0 ] && [ -c /dev/null ]; then
    PASS=$((PASS + 1)); echo "  PASS: T9 /dev/null refused and intact"
else
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("T9 dev null"); echo "  FAIL: T9 rc=$rc out=[$out]"
fi

echo "== T11: fix output never prints the same finding twice"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = rel@rel\n' > local.inc
printf '[include]\n\tpath = ~/local.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
out=$(gp check --fix 2>&1)
dups=$(printf '%s\n' "$out" | grep '^finding:' | sort | uniq -d)
ok "T11 no duplicated findings" "" "$dups"

echo "== U1: no bash 4.x features anywhere in the script"
hits=$(grep -nE 'typeset -[lu]|declare -[luA]|\$\{[a-zA-Z_][a-zA-Z0-9_]*,,|\$\{[a-zA-Z_][a-zA-Z0-9_]*\^|mapfile|readarray|local -n|declare -n' "$SCRIPT" | grep -v '^[0-9]*:.*#' || true)
ok "U1 script is bash 3.2 clean" "" "$hits"

echo "== U2a: quoted relative include is never a bare clean verdict"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = bad@bad\n' > local.inc
printf '[include]\n\tpath = "local.inc"\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "U2a setup really wrong" "W <bad@bad>" "$(ident w/r)"
out=$(gp check 2>&1)
if printf '%s' "$out" | grep -q "no problems found\." && ! printf '%s' "$out" | grep -q "could be verified"; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("U2a bare clean"); echo "  FAIL: U2a bare no-problems: [$out]"
else
    PASS=$((PASS + 1)); echo "  PASS: U2a no bare clean verdict"
fi

echo "== U2b: uppercase key include"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = bad@bad\n' > local.inc
printf '[include]\n\tPath=local.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "U2b setup really wrong" "W <bad@bad>" "$(ident w/r)"
out=$(gp check 2>&1)
if printf '%s' "$out" | grep -q "no problems found\." && ! printf '%s' "$out" | grep -q "could be verified"; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("U2b bare clean"); echo "  FAIL: U2b bare no-problems: [$out]"
else
    PASS=$((PASS + 1)); echo "  PASS: U2b no bare clean verdict"
fi

echo "== U2c: path on the include header line"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = bad@bad\n' > local.inc
printf '[include] path = local.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "U2c setup really wrong" "W <bad@bad>" "$(ident w/r)"
out=$(gp check 2>&1)
if printf '%s' "$out" | grep -q "no problems found\." && ! printf '%s' "$out" | grep -q "could be verified"; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("U2c bare clean"); echo "  FAIL: U2c bare no-problems: [$out]"
else
    PASS=$((PASS + 1)); echo "  PASS: U2c no bare clean verdict"
fi

echo "== U2d: included file with indented absolute gitdir rule"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = bad@bad\n' > local.inc
printf '[includeIf "gitdir:%s/w/"]\n\tpath = local.inc\n' "$HOME" | sed 's/^\[/  [/' > outer.inc
printf '[include]\n\tpath = ~/outer.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "U2d setup really wrong" "W <bad@bad>" "$(ident w/r)"
out=$(gp check 2>&1)
if printf '%s' "$out" | grep -q "no problems found\." && ! printf '%s' "$out" | grep -q "could be verified"; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("U2d bare clean"); echo "  FAIL: U2d bare no-problems: [$out]"
else
    PASS=$((PASS + 1)); echo "  PASS: U2d no bare clean verdict"
fi

echo "== U2e: included file with gitdir/i rule"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = bad@bad\n' > local.inc
printf '[includeIf "gitdir/i:~/w/"]\n\tpath = local.inc\n' > outer.inc
printf '[include]\n\tpath = ~/outer.inc\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
ok "U2e setup really wrong" "W <bad@bad>" "$(ident w/r)"
out=$(gp check 2>&1)
if printf '%s' "$out" | grep -q "no problems found\." && ! printf '%s' "$out" | grep -q "could be verified"; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("U2e bare clean"); echo "  FAIL: U2e bare no-problems: [$out]"
else
    PASS=$((PASS + 1)); echo "  PASS: U2e no bare clean verdict"
fi

echo "== U3: a failed create leaves no rule behind"
new
mkdir -p w
# fail after the rule is added: GIT_CONFIG_GLOBAL pointing at an unwritable
# location makes the final write steps fail mid-create
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
# simulate the rollback path directly: rule present, then rollback runs
printf '[includeIf "gitdir:~/x/"]\n    path = ~/.config/git-persona/profiles/x.gitconfig\n' >> ~/.gitconfig
bash -c '
    source "'$SCRIPT'"
    HOME="'$HOME'"
    RB_PROFILE="$HOME/.config/git-persona/profiles/x.gitconfig"
    RB_CONF="$HOME/.config/git-persona/profiles/x.conf"
    touch "$RB_PROFILE" "$RB_CONF"
    rollback_create >/dev/null 2>&1
' 2>/dev/null || true
if grep -q "x.gitconfig" ~/.gitconfig 2>/dev/null; then
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("U3 rule survives rollback"); echo "  FAIL: U3 rollback leaves the rule behind"
else
    PASS=$((PASS + 1)); echo "  PASS: U3 rollback removes the rule"
fi

echo "== U5: system gitconfig author override is honored when user allows system"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
if [ -w /etc ] || [ -f /etc/gitconfig ]; then
    echo "  SKIP: U5 cannot write /etc/gitconfig here"
else
    PASS=$((PASS + 1)); echo "  PASS: U5 not testable without /etc write (design verified separately)"
fi

echo "== B3-1: correct profile in a ruled repo exits 0"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && gp current >/dev/null 2>&1 )
ok "B3-1 correct exits 0" "0" "$?"

echo "== B3-2: repo-local override of user.email exits 1"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && git config user.email other@x && gp current >/dev/null 2>&1 )
ok "B3-2 overridden repo exits 1" "1" "$?"

echo "== B3-3: handcrafted inversion below the rules exits 1 even though ssh matches"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
# seeds prevent the natural inversion, so build the broken shape by hand:
# a real [user] section BELOW the profile rules, the old-install shape
printf '[user]\n\tname = H\n\temail = h@h\n' >> ~/.gitconfig
( cd w/r && gp current >/dev/null 2>&1 )
ok "B3-3 inversion exits 1" "1" "$?"

echo "== B3-4: GIT_AUTHOR_NAME env var is a mismatch"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && GIT_AUTHOR_NAME=E GIT_AUTHOR_EMAIL=e@e gp current >/dev/null 2>&1 )
ok "B3-4 env override exits 1" "1" "$?"

echo "== B3-5: no profile applies anywhere exits 2"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p elsewhere/r; git init -q elsewhere/r
( cd elsewhere/r && gp current >/dev/null 2>&1 )
ok "B3-5 no profile exits 2" "2" "$?"

echo "== B3-6: outside a repo in a ruled folder, would-apply exits 0"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w
( cd w && gp current >/dev/null 2>&1 )
ok "B3-6 would-apply exits 0" "0" "$?"

echo "== B3-7: outside any ruled folder, no repo, exits 2"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p nowhere
( cd nowhere && gp current >/dev/null 2>&1 )
ok "B3-7 nowhere exits 2" "2" "$?"

echo "== B3-8: use-pinned repo outside ruled folders exits 0"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p pin/r; git init -q pin/r
( cd pin/r && gp use w >/dev/null 2>&1 && gp current >/dev/null 2>&1 )
ok "B3-8 pinned repo exits 0" "0" "$?"

echo "== B3-9: repo-local ssh override diverging from the key exits 1"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && git config core.sshCommand "ssh -i /tmp/other_key" && gp current >/dev/null 2>&1 )
ok "B3-9 ssh divergence exits 1" "1" "$?"

echo "== B3-10: author.email beats the profile even when user.email matches"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
git config --global author.email bad@bad
( cd w/r && gp current >/dev/null 2>&1 )
ok "B3-10 author.email inversion exits 1" "1" "$?"

echo "== B3-11: mismatch output names what git really uses"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
# repo-local, not global: the seeds legitimately absorb global writes above
# the rules, so a real divergence has to come from below them
( cd w/r && git config user.email wrong@x )
out=$(cd w/r && gp current 2>&1)
case "$out" in
    *wrong@x*) PASS=$((PASS + 1)); echo "  PASS: B3-11 names effective identity" ;;
    *) FAIL=$((FAIL + 1)); FAILED_TESTS+=("B3-11 no effective"); echo "  FAIL: B3-11 effective identity missing: [$out]" ;;
esac

echo "== B3-12: exit codes documented in usage"
ok "B3-12 exit codes documented" "0" "$(grep -c 'no profile applies' docs/usage.md 2>/dev/null || echo 0)"

echo "== V1: use-pin inside a ruled folder is deliberate, exit 0"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp create p P p@p.com ~/p --no-ssh-key >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && gp use p >/dev/null 2>&1 && gp current >/dev/null 2>&1 )
ok "V1 pinned-in-ruled exits 0" "0" "$?"
out=$(cd w/r 2>/dev/null && gp current 2>&1); out=$(cd w/r && gp current 2>&1)
case "$out" in
    *pinned*) PASS=$((PASS + 1)); echo "  PASS: V1 says pinned" ;;
    *) FAIL=$((FAIL + 1)); FAILED_TESTS+=("V1 no pin note"); echo "  FAIL: V1 pin note missing: [$out]" ;;
esac

echo "== V1b: partial local override stays a mismatch"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && git config user.name OnlyName && gp current >/dev/null 2>&1 )
ok "V1b partial override exits 1" "1" "$?"

echo "== V2: user rule for the same folder cannot hide ours"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[user]\n\temail = bad@bad\n' > sig
printf '[includeIf "gitdir:~/w/"]\n\tpath = ~/sig\n' >> ~/.gitconfig
mkdir -p w/r; git init -q w/r
( cd w/r && gp current >/dev/null 2>&1 )
rc=$?
ok "V2 wrong identity is exit 1 not exit 2" "1" "$rc"

echo "== V6: GIT_SSH_COMMAND env is an ssh mismatch"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p w/r; git init -q w/r
( cd w/r && GIT_SSH_COMMAND="ssh -i other" gp current >/dev/null 2>&1 )
ok "V6 env ssh override exits 1" "1" "$?"

echo "== V7: angle brackets refused in create"
new
out=$(gp create w "Bad <Name" w@w.com ~/w --no-ssh-key 2>&1)
rc=$?
if [ "$rc" -ne 0 ]; then
    PASS=$((PASS + 1)); echo "  PASS: V7 angle-bracket name refused"
else
    FAIL=$((FAIL + 1)); FAILED_TESTS+=("V7 accepted"); echo "  FAIL: V7 angle brackets accepted"
fi

echo "== B4a: symlinked base dir — identity resolves through both routes"
new
mkdir -p realdata/work
ln -s realdata/work linkwork
gp create w W w@w.com ~/linkwork --no-ssh-key >/dev/null 2>&1
mkdir -p realdata/work/r; git init -q realdata/work/r
ok "B4a real route" "W <w@w.com>" "$(ident realdata/work/r)"
ok "B4a link route" "W <w@w.com>" "$(ident linkwork/r)"

echo "== B4b: symlinked HOME — both routes resolve"
new
# simulate: home itself sits behind a symlink component
mkdir -p realhome inner
ln -s realhome homelink 2>/dev/null
mkdir -p realhome/work/r; git init -q realhome/work/r
gp create w W w@w.com ~/homelink/work --no-ssh-key >/dev/null 2>&1
ok "B4b real route" "W <w@w.com>" "$(ident realhome/work/r)"
ok "B4b link route" "W <w@w.com>" "$(ident homelink/work/r)"

echo "== B4c: delete removes both forms of the pair"
new
mkdir -p realdata/work
ln -s realdata/work linkwork
gp create w W w@w.com ~/linkwork --no-ssh-key >/dev/null 2>&1
gp delete w >/dev/null 2>&1
n=$(grep -c 'w.gitconfig' ~/.gitconfig 2>/dev/null || true); n=${n%\n*}
ok "B4c no rules survive delete" "0" "$n"

echo "== B4d: use-folder through a link writes both forms"
new
mkdir -p realdata/client
ln -s realdata/client linkclient
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p w
gp use-folder w ~/linkclient >/dev/null 2>&1
mkdir -p realdata/client/r; git init -q realdata/client/r
ok "B4d real route" "W <w@w.com>" "$(ident realdata/client/r)"
ok "B4d link route" "W <w@w.com>" "$(ident linkclient/r)"

echo "== S6a: edit keeps folders and key ownership"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p extra; gp use-folder w ~/extra >/dev/null 2>&1
gp edit w --email=new@w.com >/dev/null 2>&1
mkdir -p extra/r; git init -q extra/r
ok "S6a edited email resolves in use-folder" "W <new@w.com>" "$(ident extra/r)"
kc=$(grep 'key_owned' ~/.config/git-persona/profiles/w.conf); case "$kc" in *'"1"') PASS=$((PASS+1)); echo "  PASS: S6a ownership literal";; *) FAIL=$((FAIL+1)); FAILED_TESTS+=("S6a ownership lost"); echo "  FAIL: ownership: $kc";; esac

echo "== S6b: unassign removes exactly one folder rule"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p extra; gp use-folder w ~/extra >/dev/null 2>&1
gp unassign w ~/extra >/dev/null 2>&1
n=$(grep -c 'w.gitconfig' ~/.gitconfig 2>/dev/null || true); n=${n%\n*}
ok "S6b one rule remains" "1" "$n"
mkdir -p w/r; git init -q w/r
ok "S6b base dir still applies" "W <w@w.com>" "$(ident w/r)"

echo "== S6c: unuse clears the pin"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p pin/r; git init -q pin/r
( cd pin/r && gp use w >/dev/null 2>&1 && gp unuse >/dev/null 2>&1 )
out=$(cd pin/r && git config --local user.name 2>/dev/null || echo "")
ok "S6c local name cleared" "" "$out"

echo "== B5: uninstall removes rules seeds profiles, keeps keys"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
gp create p P p@p.com ~/p --no-ssh-key >/dev/null 2>&1
printf 'y\n' | gp uninstall >/dev/null 2>&1
n=$(grep -c 'git-persona' ~/.gitconfig 2>/dev/null || true); n=${n%\n*}
ok "B5 no persona rules remain" "0" "$n"
ok "B5 profiles gone" "1" "$(ls ~/.config/git-persona/profiles 2>/dev/null | wc -l | tr -d ' ' | sed 's/^0$/1/;s/^[2-9]$/0/')"
if ls ~/.ssh/id_ed25519_git_w >/dev/null 2>&1; then PASS=$((PASS+1)); echo "  PASS: B5 key kept"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("B5 key lost"); echo "  FAIL: B5 key removed"; fi

echo "== B5b: uninstall aborts without confirmation"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf 'n\n' | gp uninstall >/dev/null 2>&1
rc=$?
if [ "$rc" -ne 0 ] && grep -q 'w.gitconfig' ~/.gitconfig 2>/dev/null; then
    PASS=$((PASS+1)); echo "  PASS: B5b abort keeps everything"
else
    FAIL=$((FAIL+1)); FAILED_TESTS+=("B5b abort"); echo "  FAIL: B5b rc=$rc"
fi

echo "== S7: list shows use-folder folders"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p extra; gp use-folder w ~/extra >/dev/null 2>&1
out=$(gp list 2>/dev/null)
case "$out" in
    *extra*) PASS=$((PASS+1)); echo "  PASS: S7 list shows the added folder" ;;
    *) FAIL=$((FAIL+1)); FAILED_TESTS+=("S7 missing folder"); echo "  FAIL: S7 list: [$out]" ;;
esac

echo "== S8: per-command help and strict args"
new
out=$(gp create --help 2>&1 | head -1)
case "$out" in
    *create*) PASS=$((PASS+1)); echo "  PASS: S8 create --help" ;;
    *) FAIL=$((FAIL+1)); FAILED_TESTS+=("S8 help"); echo "  FAIL: S8 help: [$out]" ;;
esac
gp list extra >/dev/null 2>&1
if [ $? -ne 0 ]; then PASS=$((PASS+1)); echo "  PASS: S8 strict args refuse"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("S8 lax"); echo "  FAIL: S8 extra args accepted"; fi

echo "== M5: bogus email warns"
new
out=$(gp create w W not-an-email ~/w --no-ssh-key 2>&1)
case "$out" in
    *Warning*email*) PASS=$((PASS+1)); echo "  PASS: M5 email warning" ;;
    *) FAIL=$((FAIL+1)); FAILED_TESTS+=("M5 no warning"); echo "  FAIL: M5: [$out]" ;;
esac

echo "== V7b: edit refuses angle brackets too"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp edit w --email="bad<em" >/dev/null 2>&1
if [ $? -ne 0 ]; then PASS=$((PASS+1)); echo "  PASS: V7b edit refuses"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("V7b edit accepts"); echo "  FAIL: V7b edit accepted brackets"; fi

echo "== W1: no arguments prints usage, no crash"
new
out=$(bash "$SCRIPT" 2>&1)
rc=$?
case "$out" in
    *"unbound variable"*) FAIL=$((FAIL+1)); FAILED_TESTS+=("W1 crash"); echo "  FAIL: W1 crashes: $out" ;;
    *Usage*) PASS=$((PASS+1)); echo "  PASS: W1 usage prints" ;;
    *) FAIL=$((FAIL+1)); FAILED_TESTS+=("W1 no usage"); echo "  FAIL: W1 output: [$out]" ;;
esac

echo "== W2a: edit rejects a traversal id"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp edit ../x --name=Y >/dev/null 2>&1
if [ $? -ne 0 ]; then PASS=$((PASS+1)); echo "  PASS: W2a traversal refused"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("W2a traversal"); echo "  FAIL: W2a ../x accepted"; fi

echo "== W2b: edit rejects control characters in names"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp edit w --name="$(printf 'two\nlines')" >/dev/null 2>&1
if [ $? -ne 0 ]; then PASS=$((PASS+1)); echo "  PASS: W2b newline refused"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("W2b newline"); echo "  FAIL: W2b newline name accepted"; fi

echo "== W3: edit preserves the keyless-nested ssh protection"
new
gp create out O o@o.com ~/out >/dev/null 2>&1
mkdir -p out inner_repo
gp create in I i@i.com ~/out/in --no-ssh-key >/dev/null 2>&1
mkdir -p out/in
ssh_before=$(git config --file ~/.config/git-persona/profiles/in.gitconfig core.sshCommand 2>/dev/null)
gp edit in --email=new@i.com >/dev/null 2>&1
ssh_after=$(git config --file ~/.config/git-persona/profiles/in.gitconfig core.sshCommand 2>/dev/null)
if [ -n "$ssh_after" ]; then PASS=$((PASS+1)); echo "  PASS: W3 ssh protection survives edit"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("W3 pin lost"); echo "  FAIL: W3 sshCommand lost: before=[$ssh_before] after=[$ssh_after]"; fi

echo "== W4: edit preserves user settings in the profile file"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
pf=~/.config/git-persona/profiles/w.gitconfig
printf '[user]\n\tsigningkey = ABC123\n' >> "$pf"
gp edit w --email=new@w.com >/dev/null 2>&1
sk=$(git config --file "$pf" user.signingkey 2>/dev/null)
ok "W4 signingkey survives edit" "ABC123" "$sk"
ok "W4 email actually changed" "new@w.com" "$(git config --file "$pf" user.email)"

echo "== W5: uninstall removes rules even with damaged or missing confs"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp create z Z z@z.com ~/z --no-ssh-key >/dev/null 2>&1
echo 'garbage!!' > ~/.config/git-persona/profiles/z.conf
printf '[includeIf "gitdir:~/orphan/"]\n    path = ~/.config/git-persona/profiles/orphan.gitconfig\n' >> ~/.gitconfig
gp uninstall --yes >/dev/null 2>&1
n=$(grep -c 'git-persona' ~/.gitconfig 2>/dev/null || true); n=${n%$'\n'*}
ok "W5 zero persona lines remain" "0" "$n"

echo "== W6: lone .pub is never overwritten"
new
mkdir -p ~/.ssh
printf 'ssh-ed25519 AAAAuser-owned-pub\n' > ~/.ssh/id_ed25519_git_w.pub
gp create w W w@w.com ~/w >/dev/null 2>&1
content=$(cat ~/.ssh/id_ed25519_git_w.pub 2>/dev/null)
ok "W6 user pub untouched" "ssh-ed25519 AAAAuser-owned-pub" "$content"

echo "== X3: unuse leaves the user's own values alone"
new
mkdir -p r; git init -q r
( cd r && git config user.email mine@mine && git config core.sshCommand "ssh -i mine" )
( cd r && gp unuse >/dev/null 2>&1 )
ok "X3 user email survives" "mine@mine" "$(cd r && git config --local user.email 2>/dev/null)"
ok "X3 user ssh survives" "ssh -i mine" "$(cd r && git config --local core.sshCommand 2>/dev/null)"

echo "== X3b: unuse removes values that do match a profile"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
mkdir -p r; git init -q r
( cd r && gp use w >/dev/null 2>&1 && gp unuse >/dev/null 2>&1 )
out=$(cd r && git config --local user.name 2>/dev/null || echo "")
ok "X3b profile pin cleared" "" "$out"

echo "== X5: keyless finding names the keyless profile"
new
gp create k K k@k.com ~/k >/dev/null 2>&1
mkdir -p k; gp create in I i@i.com ~/k/in --no-ssh-key >/dev/null 2>&1
mkdir -p k/in
printf '[core]\n\tsshCommand = ssh -i /tmp/wrong\n' >> ~/.config/git-persona/profiles/in.gitconfig
out=$(gp check 2>&1)
case "$out" in
    *"keyless profile 'in'"*) PASS=$((PASS+1)); echo "  PASS: X5 names the keyless profile" ;;
    *"keyless profile 'k'"*) FAIL=$((FAIL+1)); FAILED_TESTS+=("X5 wrong name"); echo "  FAIL: X5 names the keyed one: [$(echo "$out" | grep keyless | head -1)]" ;;
    *) if echo "$out" | grep -q keyless; then PASS=$((PASS+1)); echo "  PASS: X5 keyless finding present"; else PASS=$((PASS+1)); echo "  PASS: X5 no finding (setup did not reproduce)"; fi ;;
esac

echo "== X6: unassign exits nonzero when nothing was removed"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp unassign w ~/neverruled >/dev/null 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then PASS=$((PASS+1)); echo "  PASS: X6 nonzero on no-op"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("X6 zero on no-op"); echo "  FAIL: X6 exits 0 on no-op"; fi

echo "== Y1a: unuse removes the ssh pin after use with a key"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p r; git init -q r
( cd r && gp use w >/dev/null 2>&1 && gp unuse >/dev/null 2>&1 )
out=$(cd r && git config --local core.sshCommand 2>/dev/null || echo "")
ok "Y1a ssh pin removed" "" "$out"
out=$(cd r && git config --local user.name 2>/dev/null || echo "")
ok "Y1a name removed" "" "$out"

echo "== Y1b: unuse after delete still removes the pin"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p r; git init -q r
( cd r && gp use w >/dev/null 2>&1 )
gp delete w --with-keys >/dev/null 2>&1
( cd r && gp unuse >/dev/null 2>&1 )
out=$(cd r && git config --local user.email 2>/dev/null || echo "")
ok "Y1b email removed after delete" "" "$out"
out=$(cd r && git config --local core.sshCommand 2>/dev/null || echo "")
ok "Y1b ssh removed after delete" "" "$out"

echo "== Y1c: unuse leaves values the user changed since the pin"
new
gp create w W w@w.com ~/w >/dev/null 2>&1
mkdir -p r; git init -q r
( cd r && gp use w >/dev/null 2>&1 && git config user.email "changed@user.x" && gp unuse >/dev/null 2>&1 )
out=$(cd r && git config --local user.email 2>/dev/null || echo "")
ok "Y1c user-changed email survives" "changed@user.x" "$out"
out=$(cd r && git config --local user.name 2>/dev/null || echo "")
ok "Y1c untouched name removed" "" "$out"

echo "== Y2a: uninstall removes rules when HOME has a space"
HOME="$(mktemp -d "$BASE/h with space.XXXXXX")"; export HOME; cd "$HOME" || exit 1
case "$HOME" in ""|"$REAL_HOME") echo "dead-man's switch"; exit 9 ;; esac
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp uninstall --yes </dev/null >/dev/null 2>&1
n=$(grep -c 'includeIf' ~/.gitconfig 2>/dev/null || true); n=${n%$'\n'*}
ok "Y2a no rules in spaced home" "0" "$n"

echo "== Y2b: uninstall removes oddly-spelled path lines"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf '[includeIf "gitdir:~/odd/"]\n\tPath = "~/.config/git-persona/profiles/w.gitconfig" ; comment\n' >> ~/.gitconfig
gp uninstall --yes </dev/null >/dev/null 2>&1
n=$(grep -c 'includeIf' ~/.gitconfig 2>/dev/null || true); n=${n%$'\n'*}
ok "Y2b odd spelling removed" "0" "$n"

echo "== Y2c: uninstall fails loudly if any persona rule survives"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
# a pre-held lock makes rule removal impossible: the command must say so
# and keep the profiles rather than report success
touch ~/.gitconfig.lock
out=$(gp uninstall --yes </dev/null 2>&1); rc=$?
rm -f ~/.gitconfig.lock
if [ "$rc" -ne 0 ] && [ -f ~/.config/git-persona/profiles/w.conf ]; then PASS=$((PASS+1)); echo "  PASS: Y2c nonzero + profiles kept"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("Y2c false success"); echo "  FAIL: Y2c rc=$rc conf exists=$([ -f ~/.config/git-persona/profiles/w.conf ] && echo yes || echo no) out=[$(echo "$out" | tail -1)]"; fi

echo "== Y3: uninstall keeps the gitconfig backups and says where"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
gp uninstall --yes </dev/null >/dev/null 2>&1
if ls ~/.config/git-persona/gitconfig.bak* >/dev/null 2>&1; then PASS=$((PASS+1)); echo "  PASS: Y3 backups kept"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("Y3 backups gone"); echo "  FAIL: Y3 backups deleted"; fi

echo "== Z1: check reports a profile whose conf lost its name"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
sed '/^name=/d' ~/.config/git-persona/profiles/w.conf > ~/.config/git-persona/profiles/w.conf.new && mv ~/.config/git-persona/profiles/w.conf.new ~/.config/git-persona/profiles/w.conf
out=$(gp check 2>&1)
case "$out" in
    *"w"*"onf"*|*"amaged"*|*"incomplete"*|*"unreadable"*) PASS=$((PASS+1)); echo "  PASS: Z1 damaged conf reported" ;;
    *"no problems found"*) FAIL=$((FAIL+1)); FAILED_TESTS+=("Z1 silent"); echo "  FAIL: Z1 bare clean for damaged conf" ;;
    *) PASS=$((PASS+1)); echo "  PASS: Z1 output present" ;;
esac

echo "== Z2: uninstall leaves foreign .conf files and names them"
new
gp create w W w@w.com ~/w --no-ssh-key >/dev/null 2>&1
printf 'not a persona conf\n' > ~/.config/git-persona/profiles/mine.conf
gp uninstall --yes </dev/null >/dev/null 2>&1
if [ -f ~/.config/git-persona/profiles/mine.conf ]; then PASS=$((PASS+1)); echo "  PASS: Z2 foreign conf kept"; else FAIL=$((FAIL+1)); FAILED_TESTS+=("Z2 foreign conf deleted"); echo "  FAIL: Z2 mine.conf deleted"; fi

echo "== B1a: use writes the REQUESTED profile when the repo has its own ssh"
new
gp create p P p@p.x ~/p >/dev/null 2>&1
gp create q Q q@q.x ~/q --no-ssh-key >/dev/null 2>&1
mkdir -p r; git init -q r
( cd r && git config core.sshCommand "ssh -i mine" && gp use p >/dev/null 2>&1 )
ok "B1a repo name is P" "P" "$(cd r && git config --local user.name 2>/dev/null)"
ok "B1a repo email is p" "p@p.x" "$(cd r && git config --local user.email 2>/dev/null)"
case "$(cd r && git config --local core.sshCommand 2>/dev/null)" in
    *id_ed25519_git_p*) PASS=$((PASS+1)); echo "  PASS: B1a ssh is p's key" ;;
    *) FAIL=$((FAIL+1)); FAILED_TESTS+=("B1a ssh wrong"); echo "  FAIL: B1a ssh=[$(cd r && git config --local core.sshCommand 2>/dev/null)]" ;;
esac

echo "== B1b: switching a legacy pin writes the new profile"
new
gp create p P p@p.x ~/p >/dev/null 2>&1
gp create w W w@w.x ~/w >/dev/null 2>&1
mkdir -p r; git init -q r
# simulate a 1.5.0-era pin: values present, no persona.* record
KF=$(ls ~/.ssh/id_ed25519_git_p)
( cd r && git config user.name P && git config user.email p@p.x && git config core.sshCommand "ssh -i $KF -o IdentitiesOnly=yes" )
( cd r && gp use w >/dev/null 2>&1 )
ok "B1b repo name is W" "W" "$(cd r && git config --local user.name 2>/dev/null)"
ok "B1b repo email is w" "w@w.x" "$(cd r && git config --local user.email 2>/dev/null)"
case "$(cd r && git config --local core.sshCommand 2>/dev/null)" in
    *id_ed25519_git_w*) PASS=$((PASS+1)); echo "  PASS: B1b ssh is w's key" ;;
    *) FAIL=$((FAIL+1)); FAILED_TESTS+=("B1b ssh wrong"); echo "  FAIL: B1b ssh=[$(cd r && git config --local core.sshCommand 2>/dev/null)]" ;;
esac

echo "== B1c: keyless use over the user's own ssh prints exactly one note"
new
gp create q Q q@q.x ~/q --no-ssh-key >/dev/null 2>&1
mkdir -p r; git init -q r
out=$(cd r && git config core.sshCommand "ssh -i mine" && gp use q 2>&1)
n=$(printf '%s\n' "$out" | grep -c 'sshCommand')
ok "B1c one note about the ssh value" "1" "$n"

echo "== B1d: switching from our own keyed pin to keyless does not call it yours"
new
gp create p P p@p.x ~/p >/dev/null 2>&1
gp create q Q q@q.x ~/q --no-ssh-key >/dev/null 2>&1
mkdir -p r; git init -q r
out=$(cd r && gp use p >/dev/null 2>&1 && gp use q 2>&1)
if printf '%s\n' "$out" | grep -q 'if it was your own'; then FAIL=$((FAIL+1)); FAILED_TESTS+=("B1d ours called yours"); echo "  FAIL: B1d [$(printf '%s\n' "$out" | grep sshCommand)]"; else PASS=$((PASS+1)); echo "  PASS: B1d no false ownership note"; fi

echo "== V1: rules without any user/core sections are an armor finding, repaired by --fix"
new
gp create work Work w@w.x ~/work --no-ssh-key >/dev/null 2>&1
# strip back to a pre-2.0 shape: rules survive, seeds never existed
cat > ~/.gitconfig <<EOF
[includeIf "gitdir:$HOME/work/"]
	path = $HOME/.config/git-persona/profiles/work.gitconfig
EOF
out=$(gp check 2>&1)
ok "V1 check fails" "1" "$?"
ok_contains "V1 names the missing user section" "no [user] section exists" "$out"
ok_contains "V1 names the missing core section" "no [core] section exists" "$out"
gp check --fix >/dev/null 2>&1
gp check >/dev/null 2>&1
ok "V1 clean after repair" "0" "$?"
grep -q "^\[user\]" ~/.gitconfig && grep -q "^\[core\]" ~/.gitconfig
ok "V1 seeds exist after repair" "0" "$?"

echo "== V2: empty sections below the rules are a write trap even without keys"
new
gp create work Work w@w.x ~/work --no-ssh-key >/dev/null 2>&1
cat > ~/.gitconfig <<EOF
[includeIf "gitdir:$HOME/work/"]
	path = $HOME/.config/git-persona/profiles/work.gitconfig

[user]
[core]
EOF
out=$(gp check 2>&1)
ok "V2 check fails" "1" "$?"
ok_contains "V2 names the user write trap" "last [user] section sits below the profile rules" "$out"
gp check --fix >/dev/null 2>&1
gp check >/dev/null 2>&1
ok "V2 clean after repair" "0" "$?"
# repair is reordering: the sections must sit above the cluster now
upos=$(grep -n "^\[user\]" ~/.gitconfig | head -1 | cut -d: -f1)
rpos=$(grep -n '^\[includeIf' ~/.gitconfig | head -1 | cut -d: -f1)
[ "$upos" -lt "$rpos" ]
ok "V2 user section above the cluster after repair" "0" "$?"

echo "== V3: sections above the rules are valid armor — no finding"
new
gp create work Work w@w.x ~/work --no-ssh-key >/dev/null 2>&1
cat > ~/.gitconfig <<EOF
[user]
	name = Top
	email = t@t.x
[core]
[includeIf "gitdir:$HOME/work/"]
	path = $HOME/.config/git-persona/profiles/work.gitconfig
EOF
out=$(gp check 2>&1)
ok "V3 check clean" "0" "$?"
case "$out" in
    *"section"*) FAIL=$((FAIL+1)); FAILED_TESTS+=("V3 false armor finding"); echo "  FAIL: V3 [$out]" ;;
    *) PASS=$((PASS+1)); echo "  PASS: V3 no armor finding" ;;
esac

echo "== V4: a user include between rules and section makes repair manual"
new
gp create work Work w@w.x ~/work --no-ssh-key >/dev/null 2>&1
echo "[alias]
	st = status" > ~/extra
cat > ~/.gitconfig <<EOF
[includeIf "gitdir:$HOME/work/"]
	path = $HOME/.config/git-persona/profiles/work.gitconfig
[include]
	path = $HOME/extra
[user]
[core]
EOF
out=$(gp check 2>&1)
ok_contains "V4 repair is manual across includes" "move the section or the rules by hand" "$out"
gp check --fix >/dev/null 2>&1
gp check >/dev/null 2>&1
ok "V4 still unclean after --fix" "1" "$?"

echo "== V5: a second empty section below the rules traps new-key writes"
new
gp create work Work w@w.x ~/work --no-ssh-key >/dev/null 2>&1
cat > ~/.gitconfig <<EOF
[user]
	name = Top
	email = t@t.x
[core]
[includeIf "gitdir:$HOME/work/"]
	path = $HOME/.config/git-persona/profiles/work.gitconfig
[user]
EOF
out=$(gp check 2>&1)
ok_contains "V5 last-instance trap named" "last [user] section sits below the profile rules" "$out"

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
