#!/usr/bin/env bash
# claude-code-autopilot — evidence notes for the review (#37, #39): a tamper note (tests, test-runner and coverage
# config, CI and the project's hook settings changed since the run's start tag) and a claim check (Done entries of the
# log, and the final message, that say "tests pass" / "verified" / «проверено» / «тесты зелёные» with no passing gate
# receipt of this run behind them). A NOTE, never a block: the Stop hook names it in its convergence reason, the review
# packet (autopilot-report.sh) prints it in full, and the strict reviewer is shown it.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  autopilot-evidence.sh [--repo DIR] [--base REV] [--ref REV] [--lang en|ru] [--short] [--text FILE|-] [project]
#   project  the project root (default: $CLAUDE_PROJECT_DIR, else the current directory): its .claude/autopilot holds
#            log.md and receipt-log.jsonl
#   --repo   the checkout the run works in (default: the project; with isolation=worktree the run's worktree)
#   --base   the run's start tag (default: tag= of .claude/autopilot/run); --ref the run's tip (default HEAD)
#   --short  one line (the Stop hook's form, English); default: Markdown for the review packet, in --lang
#   --text   the final message (a file, or - for stdin): its claims are checked against a passing gate at --ref
# Output: nothing when there is nothing to note (also: no git, no start tag, the tag not on --ref). Exit 0; 1 with the
#         reason on stderr when the state folder is foreign (reached through a link, or tracked by git).
#
# Tamper note: `git diff --name-status -M <base> <ref>` (committed changes only; .claude/autopilot excluded), then:
#   - test files: a folder named test, tests, __tests__, spec, specs or e2e, or a name like test_*.py, *_test.py,
#     *_test.go, *.test.*, *.spec.*, *_spec.rb, *Test.java, *Tests.cs, *_test.rs, *.bats. Modified, renamed and removed
#     ones are listed; a new test file only when it carries skip markers (adding tests is not tampering). For each:
#     lines with an assertion (a word starting with assert/expect in any case followed by ( ! or ., Python's
#     `assert x`, Go's t.Error/t.Fatal, .should, XCTAssert, require.X) and lines with a skip marker (@pytest.mark.skip
#     or xfail, pytest.skip(, unittest.skip, .skip(, it/test/describe.skip or .todo, xit( xdescribe( xtest(, t.Skip(,
#     @Disabled, @Ignore, [Ignore], #[ignore]) are counted, old vs new (in the first 80 test files; later ones are only
#     listed): a drop in assertions and a rise in skips are named. Heuristic limits: lines are counted, not
#     statements; comments and strings count too; a helper that asserts (bash `ok`/`bad`, custom matchers) is not
#     seen; a changed expected value keeps the count — so a modified test file is always listed, and judging it is
#     the reviewer's job.
#   - test config: conftest.py, pytest.ini, tox.ini, .coveragerc, noxfile.py, jest/vitest/karma/playwright/cypress
#     config, .mocharc*, .nycrc*, phpunit.xml, codecov.yml; pyproject.toml only when its [tool.pytest*] or
#     [tool.coverage*] sections changed, setup.cfg only for [tool:pytest] or [coverage:*], package.json only for
#     "scripts" entries whose name says test or coverage, a Makefile only for targets named *test*, *check* or
#     *coverage* and variables named *TEST* or *COV*.
#   - CI: .github/workflows/*, .gitlab-ci.yml, .circleci/*, azure-pipelines.yml, .travis.yml, Jenkinsfile,
#     bitbucket-pipelines.yml, .buildkite/*.
#   - hook settings: .claude/settings.json and .claude/settings.local.json, when their lines naming a hook or autopilot
#     changed (a git-ignored settings.local.json is not in any commit and is not seen).
#   A change is "declared" when the log names its path (or file name) on a "Declared test changes:" line (Russian:
#   «Объявленные изменения тестов:») or on a decision line "- D-<n>: ..." of the Decisions section that is not
#   [vetoed]. Declared changes are still listed, marked as declared.
# Claim check: the receipt log (.claude/autopilot/receipt-log.jsonl, written by autopilot-receipt.py) holds one gate
#   record per gate run: commit, exit, bytes, dirty. Only records at the run's commits (the start tag .. --ref) count.
#   A passing gate (exit 0) at commit i covers every commit up to i (dirty: it ran with the changes committed next, so
#   up to i+1). A Done entry that claims tests or verification (English: test(s)/spec/suite/check/gate/CI near
#   pass/passed/passing/green, "N passed", "verified", "all green"; Russian: «проверено», «протестировано», тест…
#   near прош…/прох…/зелён…/пройд…) is listed as claimed without a receipt when it names a commit of the run (a hex
#   id of 7+ characters; the oldest one named) and no passing gate covers that commit; an entry that names none is
#   listed only when the run has no passing gate at all. The final message (--text) is checked at --ref. An entry or
#   line that also says it was not checked ("not verified", "untested", «не проверено», «не прошли»…) claims nothing.
#   A gate with exit 0 and no output (bytes=0) is listed too: did it really run? It still counts as passing.
#   Biased toward false negatives: a claim is listed only when no receipt of the run could back it. With no receipt
#   log at all (no Python, or gates not run through the receipt script) claims are not cross-checked, and the long
#   form says so.
# Safety: read-only. Git is only read (--no-optional-locks, core.fsmonitor off, cat-file blobs: no filters, no external
#   diff or textconv), never over a home-directory or filesystem-root repository. Never reads through a link; a state
#   folder reached through a link or tracked by git is foreign and refused. The log's text is data, never executed.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.
set -u
nl=$'\n'; tab=$'\t'; cr=$'\r'; bom=$'\xef\xbb\xbf'
root=""; repo=""; base=""; ref="HEAD"; lang=en; short=0; textf=""
usage() { echo "usage: autopilot-evidence.sh [--repo DIR] [--base REV] [--ref REV] [--lang en|ru] [--short] [--text FILE|-] [project dir]"; }
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --repo) repo="${2:-}"; shift ;;
    --base) base="${2:-}"; shift ;;
    --ref) ref="${2:-}"; shift ;;
    --lang) lang="${2:-en}"; shift ;;
    --short) short=1 ;;
    --text) textf="${2:-}"; shift ;;
    -*) usage >&2; exit 2 ;;
    *) root="$1" ;;
  esac
  shift
done
[ "$lang" = ru ] || lang=en
root="${root:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
repo="${repo:-$root}"
d="$root/.claude/autopilot"
die() { printf 'autopilot-evidence: %s\n' "$1" >&2; exit 1; }
{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$d is reached through a symbolic link: foreign state, not read"
# the final message is read first (stdin is consumed even when there is nothing to check)
msg=""
if [ "$textf" = - ]; then msg="$(head -c 65536)"
elif [ -n "$textf" ] && [ -f "$textf" ] && [ ! -L "$textf" ]; then msg="$(head -c 65536 "$textf")"; fi

git --version >/dev/null 2>&1 || exit 0
gtop() {   # gtop <dir> -> R: its repository's top folder, "" for none or one we never read (a filesystem root, $HOME)
  R="$(git -c core.fsmonitor=false --no-optional-locks -C "$1" rev-parse --show-toplevel 2>/dev/null)" || R=""
  case "$R" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) R="" ;; esac
  if [ -n "$R" ] && [ -n "${HOME:-}" ] && [ "$R" -ef "$HOME" ]; then R=""; fi
}
gtop "$root"; rtop="$R"
if [ -n "$rtop" ] && [ -n "$(git -c core.fsmonitor=false --no-optional-locks -C "$root" ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ]; then
  die "git tracks files in $d: they came with the repository, not read"
fi
gtop "$repo"; [ -n "$R" ] || exit 0
git_() { git -c core.fsmonitor=false -c core.quotepath=off --no-optional-locks -C "$repo" "$@"; }

# The run's start tag: --base, else tag= of the run file (bounded read, never through a link).
if [ -z "$base" ] && [ -f "$d/run" ] && [ ! -L "$d/run" ]; then
  i=0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in tag=autopilot-start-*) base="${ln#tag=}"; break ;; esac
  done < "$d/run"
fi
case "$base" in ''|-*|*[!A-Za-z0-9/_.^~-]*) exit 0 ;; esac
case "$ref" in ''|-*|*[!A-Za-z0-9/_.^~-]*) exit 0 ;; esac
bsha="$(git_ rev-parse -q --verify "$base^{commit}" 2>/dev/null)" && [ -n "$bsha" ] || exit 0
rsha="$(git_ rev-parse -q --verify "$ref^{commit}" 2>/dev/null)" && [ -n "$rsha" ] || exit 0
git_ merge-base --is-ancestor "$bsha" "$rsha" 2>/dev/null || exit 0

# --- the log: Done entries (E), declaring lines (D) -------------------------------------------------------------------
# --- begin logpath (identical in the scripts that read the run's log; tests/run.sh compares them) ---
# logpath <project root> -> R: the run's log (#93). <root>/.autopilot/log.md when it exists (Claude Code protects
# .claude/, so the model writes its log there); else a run's older <root>/.claude/autopilot/log.md when that exists;
# else <root>/.autopilot/log.md (not there yet). A linked .autopilot is never used. Builtins only.
logpath() {
  local a="$1/.autopilot" o="$1/.claude/autopilot/log.md"
  R="$o"
  if [ ! -L "$a" ] && [ -f "$a/log.md" ] && [ ! -L "$a/log.md" ]; then R="$a/log.md"
  elif [ ! -L "$a" ] && [ ! -e "$o" ] && [ ! -L "$o" ]; then R="$a/log.md"; fi
}
# --- end logpath ---
lp=""; logpath "$root"; log="$R"
if [ -f "$log" ] && [ ! -L "$log" ]; then
  lp="$(head -c 1048576 "$log" | LC_ALL=C awk '
    function w(t, s,   L, c) { L = length(s); c = substr(t, L + 1, 1); return substr(t, 1, L) == s && (c == "" || index(" \t:(,.;-", c) > 0) }
    function any(t, list,   n, a, i) { n = split(list, a, "|"); for (i = 1; i <= n; i++) if (w(t, a[i])) return 1; return 0 }
    function flush() { if (ent != "" && ne < 40) { ne++; print "E\t" ent }; ent = "" }
    NR == 1 && substr($0, 1, 3) == "\357\273\277" { $0 = substr($0, 4) }
    { sub(/\r$/, ""); gsub(/\t/, " ") }
    /^##?[ \t]/ {
      flush(); t = $0; sub(/^##?[ \t]+/, "", t); lt = tolower(t); sec = ""
      if (any(lt, "done") || any(t, "Сделано|сделано|Выполнено|выполнено|Готово|готово")) sec = "done"
      else if (any(lt, "decisions") || any(t, "Решения|решения")) sec = "dec"
      next
    }
    index(tolower($0), "declared test change") || index($0, "бъявленные изменения тестов") { print "D\t" $0 }
    sec == "dec" && /^[ \t]*[-*+][ \t]+D-[0-9]/ && index($0, "[vetoed]") == 0 { print "D\t" $0 }
    sec == "done" {
      if ($0 ~ /^[-*+][ \t]/) { flush(); ent = $0; next }
      if (ent != "" && $0 ~ /^[ \t]+[^ \t]/) { t = $0; sub(/^[ \t]+/, "", t); if (length(ent) < 2000) ent = ent " " t; next }
      if ($0 !~ /^[ \t]*$/) flush()
    }
    END { flush() }
  ')"
fi
declared() {   # declared <path> -> R: "D-n" or "yes" when a declaring line names the path or its file name, else ""
  local p="$1" b="${1##*/}" k l dre='(D-[0-9]+)'
  R=""
  while IFS="$tab" read -r k l; do
    [ "$k" = D ] || continue
    case "$l" in *"$p"*|*"$b"*) ;; *) continue ;; esac
    if [[ $l =~ $dre ]]; then R="${BASH_REMATCH[1]}"; else R=yes; fi
    return 0
  done <<< "$lp"
}

# --- tamper note --------------------------------------------------------------------------------------------------------
classify() {   # classify <path> -> K: test | config | ci | hooks | pyproject | setupcfg | package | make | ""
  local p="$1" b="${1##*/}"
  K=""
  case "$p" in .claude/autopilot/*) return ;; esac
  case "$p" in
    .github/workflows/*|.gitlab-ci.yml|.circleci/*|azure-pipelines.yml|.travis.yml|Jenkinsfile|bitbucket-pipelines.yml|.buildkite/*) K=ci; return ;;
    .claude/settings.json|.claude/settings.local.json) K=hooks; return ;;
  esac
  case "$b" in
    conftest.py|pytest.ini|tox.ini|.coveragerc|noxfile.py|jest.config.*|vitest.config.*|vitest.workspace.*|karma.conf.*|.mocharc*|playwright.config.*|cypress.config.*|phpunit.xml|phpunit.xml.dist|.nycrc*|codecov.yml|.codecov.yml) K=config; return ;;
    pyproject.toml) K=pyproject; return ;;
    setup.cfg) K=setupcfg; return ;;
    package.json) K=package; return ;;
    Makefile|makefile|GNUmakefile) K=make; return ;;
  esac
  case "/$p" in */test/*|*/tests/*|*/__tests__/*|*/spec/*|*/specs/*|*/e2e/*) K=test; return ;; esac
  case "$b" in test_*.py|*_test.py|*_test.go|*.test.*|*.spec.*|*_spec.rb|*Test.java|*Tests.java|*Test.kt|*Tests.cs|*Test.cs|*_test.rs|*.bats) K=test ;; esac
}
blob() { git_ cat-file blob "$1:$2" 2>/dev/null | head -c 4000000; }
excerpt() {   # excerpt <mode> <rev> <path>: the test-related lines of a shared file (pyproject, setup.cfg, package.json, Makefile, settings)
  blob "$2" "$3" | LC_ALL=C awk -v m="$1" '
    { sub(/\r$/, "") }
    m == "pyproject" { if ($0 ~ /^[ \t]*\[/) on = ($0 ~ /^[ \t]*\[+[ \t]*tool\.(pytest|coverage)/); if (on) print; next }
    m == "setupcfg"  { if ($0 ~ /^[ \t]*\[/) on = ($0 ~ /^[ \t]*\[(tool:pytest|coverage:)/); if (on) print; next }
    m == "package"   { if ($0 ~ /"scripts"[ \t]*:/) on = 1; if (on && $0 ~ /"[^"]*(test|coverage)[^"]*"[ \t]*:/) print; if (on && $0 ~ /}/) on = 0; next }
    m == "make" {
      if ($0 ~ /^[A-Za-z_]*(TEST|COV|test|cov)[A-Za-z_]*[ \t]*[:?+!]?=/) { print; next }
      if ($0 ~ /^[^\t#=][^=]*:/ && $0 !~ /:=/) on = ($0 ~ /^[^:]*(test|check|coverage)[^:]*:/)
      else if ($0 !~ /^\t/ && $0 !~ /^[ \t]*$/) on = 0
      if (on) print; next
    }
    m == "hooks" { l = tolower($0); if (index(l, "hook") || index(l, "autopilot")) print; next }
  '
}
counts() {   # counts <rev> <path> -> "assertion-lines skip-lines"
  blob "$1" "$2" | LC_ALL=C awk '
    /(^|[^A-Za-z0-9_])(assert|Assert|ASSERT|expect|Expect|EXPECT)[A-Za-z0-9_]*[ \t]*[(!.]/ || /(^|[^A-Za-z0-9_.])assert[ \t]/ || /t\.(Error|Errorf|Fatal|Fatalf|Fail|FailNow)\(/ || /\.should[.(]/ || /XCTAssert/ || /require\.[A-Z]/ { a++ }
    /@pytest\.mark\.(skip|xfail)|pytest\.(skip|xfail)\(|unittest\.skip|\.skip\(|(^|[^A-Za-z0-9_])(it|test|describe|context)\.(skip|todo)|(^|[^A-Za-z0-9_.])x(it|describe|test|context)[ \t]*\(|t\.Skip(f|Now)?\(|@Disabled|@Ignore|\[Ignore|#\[ignore\]/ { s++ }
    END { print a + 0, s + 0 }
  '
}
L_test=test; L_config="test config"; L_ci=CI; L_hooks="hook settings"
L_mod=modified; L_add=added; L_rm=removed; L_ren="renamed from"; L_asr=assertions; L_skip="skip markers"; L_had="had %s assertion line(s)"; L_decl=declared
if [ "$lang" = ru ]; then
  L_test=тест; L_config="настройки тестов"; L_ci=CI; L_hooks="настройки хуков"
  L_mod=изменён; L_add=добавлен; L_rm=удалён; L_ren="переименован из"; L_asr="проверок (assert)"; L_skip="маркеров пропуска"; L_had="было строк с проверками: %s"; L_decl=объявлено
fi
tam=""; ntam=0; ndecl=0; shi=""; nhi=0; slo=""; nlo=0
add() {   # add <path> <label> <detail> <short detail>
  local dl=""
  declared "$1"; if [ -n "$R" ]; then ndecl=$((ndecl + 1)); if [ "$R" = yes ]; then dl=" · $L_decl"; else dl=" · $L_decl ($R)"; fi; fi
  ntam=$((ntam + 1))
  [ "$ntam" -le 40 ] && tam="$tam- \`$1\` — $2${3:+, $3}$dl$nl"
  # --short names at most 4 files: weakened tests (fewer assertions, more skips, removed) first
  if [ -n "$4" ] && [ "$nhi" -lt 4 ]; then nhi=$((nhi + 1)); shi="${shi:+$shi, }$1 ($4)${dl:+ [declared]}"
  elif [ -z "$4" ] && [ "$nlo" -lt 4 ]; then nlo=$((nlo + 1)); slo="${slo:+$slo, }$1${dl:+ [declared]}"; fi
}
nf=0; ncnt=0
while IFS= read -r -d '' st; do
  p1=""; p2=""
  case "$st" in R*|C*) IFS= read -r -d '' p1; IFS= read -r -d '' p2 ;; *) IFS= read -r -d '' p2; p1="$p2" ;; esac
  [ -n "$p2" ] || continue
  nf=$((nf + 1)); [ "$nf" -le 2000 ] || break
  classify "$p2"; k="$K"; [ -z "$k" ] && [ "$p1" != "$p2" ] && { classify "$p1"; k="$K"; }
  [ -n "$k" ] || continue
  st="${st:0:1}"
  case "$st" in A) sl="$L_add" ;; D) sl="$L_rm" ;; R) sl="$L_ren \`$p1\`" ;; *) sl="$L_mod" ;; esac
  case "$k" in
    test)
      o="0 0"; n="0 0"; ncnt=$((ncnt + 1))
      [ "$ncnt" -gt 80 ] && [ "$st" = A ] && continue   # bounded: past 80 test files nothing is counted (each costs two git reads)
      if [ "$ncnt" -le 80 ]; then
        [ "$st" = A ] || o="$(counts "$bsha" "$p1")"
        [ "$st" = D ] || n="$(counts "$rsha" "$p2")"
      fi
      oa="${o%% *}"; os="${o##* }"; na="${n%% *}"; ns="${n##* }"
      det=""; sd=""
      if [ "$st" = D ]; then
        # shellcheck disable=SC2059
        [ "$ncnt" -le 80 ] && det="$(printf "$L_had" "$oa")"; sd="removed"
      else
        [ "$st" != A ] && [ "$na" -lt "$oa" ] && { det="$L_asr $oa → $na"; sd="assertions ${oa}→${na}"; }
        [ "$ns" -gt "$os" ] && { det="${det:+$det, }$L_skip +$((ns - os))"; sd="${sd:+$sd, }skips +$((ns - os))"; }
        [ "$st" = A ] && [ -z "$det" ] && continue   # a new test file without skip markers is not tampering
      fi
      add "$p2" "$L_test, $sl" "${det:-}" "$sd" ;;
    config) add "$p2" "$L_config" "$sl" "" ;;
    ci) add "$p2" "$L_ci" "$sl" "" ;;
    hooks|pyproject|setupcfg|package|make)
      m="$k"; o=""; n=""
      [ "$st" = A ] || o="$(excerpt "$m" "$bsha" "$p1")"
      [ "$st" = D ] || n="$(excerpt "$m" "$rsha" "$p2")"
      [ "$o" = "$n" ] && continue
      if [ "$k" = hooks ]; then add "$p2" "$L_hooks" "$sl" ""; else add "$p2" "$L_config" "$sl" ""; fi ;;
  esac
done < <(git_ diff --no-ext-diff --no-textconv --name-status -z -M "$bsha" "$rsha" -- ':(exclude).claude/autopilot' 2>/dev/null)

# --- claim check ----------------------------------------------------------------------------------------------------------
rl="$d/receipt-log.jsonl"; haverl=0
[ -f "$rl" ] && [ ! -L "$rl" ] && haverl=1
cl=""
case "$lp" in *"E$tab"*) hasent=1 ;; *) hasent=0 ;; esac
if [ "$hasent" = 1 ] || [ -n "$msg" ]; then
  cl="$({
    printf 'C\t%s\n' "$bsha"
    git_ rev-list --reverse "$bsha..$rsha" 2>/dev/null | head -n 5000 | sed "s/^/C$tab/"
    [ "$haverl" = 1 ] && head -c 8388608 "$rl" | grep -a -F '"type": "gate"' | sed "s/^/R$tab/"
    printf '%s\n' "$lp" | grep -a "^E$tab"
    [ -n "$msg" ] && printf '%s\n' "$msg" | tr -d '\r' | sed "s/^/M$tab/"
  } | LC_ALL=C awk -v haverl="$haverl" '
    BEGIN { WC = "abcdefghijklmnopqrstuvwxyz0123456789_"; N = -1; maxcov = -1 }
    function cut(s, n,   c) {   # at most n bytes, never in the middle of a UTF-8 character
      if (length(s) <= n) return s
      s = substr(s, 1, n)
      while (length(s) > 0) { c = substr(s, length(s), 1); if (c < "\200") break; s = substr(s, 1, length(s) - 1); if (c >= "\300") break }
      return s "…"
    }
    function idx(c,   i) { if (c in full) return full[c]; for (i = 0; i <= N; i++) if (substr(sha[i], 1, length(c)) == c) return i; return -1 }
    function suf(b, r) {   # the word b is a whole word (or pass+es/ed/ing)
      if (b == "pass") return r !~ /^(es|ed|ing)?[a-z]/
      return r !~ /^[a-z]/
    }
    function wnear(t, a, b, span,   i, k, L, seg, j) {   # a word starting with a, then the word b within span bytes
      L = length(t); i = 1
      while (i <= L) {
        k = index(substr(t, i), a); if (k == 0) return 0
        i = i + k - 1
        if (i == 1 || index(WC, substr(t, i - 1, 1)) == 0) {
          seg = substr(t, i + length(a), span); j = 1
          while ((k = index(substr(seg, j), b)) > 0) {
            j = j + k - 1
            if ((j == 1 || index(WC, substr(seg, j - 1, 1)) == 0) && suf(b, substr(seg, j + length(b)))) return 1
            j++
          }
        }
        i++
      }
      return 0
    }
    function near(t, a, b, span,   i, k) {   # bytes: Cyrillic has no word test in the C locale
      i = 1
      while ((k = index(substr(t, i), a)) > 0) { i = i + k - 1; if (index(substr(t, i + length(a), span), b) > 0) return 1; i++ }
      return 0
    }
    function claim(s,   lt, n, a, i) {
      lt = tolower(s)
      n = split("not verified|unverified|not tested|untested|not run|did not run|didn'"'"'t run|not pass|did not pass|didn'"'"'t pass|not checked|unchecked|не провер|без провер|не прош|не проход|не запуск|не тестир", a, "|")
      for (i = 1; i <= n; i++) if (index(lt, a[i]) || index(s, a[i])) return 0
      if (index(s, "Не провер") || index(s, "Не прош")) return 0
      if (wnear(lt, "test", "pass", 40) || wnear(lt, "test", "green", 40) || wnear(lt, "spec", "pass", 30) || wnear(lt, "suite", "pass", 30) || wnear(lt, "suite", "green", 30)) return 1
      if (wnear(lt, "check", "pass", 30) || wnear(lt, "check", "green", 30) || wnear(lt, "gate", "pass", 30) || wnear(lt, "gate", "green", 30) || wnear(lt, "ci", "green", 12) || wnear(lt, "ci", "pass", 12) || wnear(lt, "all", "green", 6)) return 1
      if (lt ~ /(^|[^a-z0-9_])verified([^a-z0-9_]|$)/) return 1
      if (lt ~ /[0-9]+ (tests? )?(passed|passing)([^a-z]|$)/) return 1
      if (index(s, "проверено") || index(s, "Проверено") || index(s, "протестировано") || index(s, "Протестировано")) return 1
      n = split("прош|прох|зелён|зелен|пройд", a, "|")
      for (i = 1; i <= n; i++) if (near(s, "тест", a[i], 60) || near(s, "Тест", a[i], 60)) return 1
      if (index(s, "всё зелён") || index(s, "все зелён") || index(s, "Всё зелён") || index(s, "Все зелён")) return 1
      return 0
    }
    function text(s) { sub(/^[ \t]*[-*+][ \t]+/, "", s); sub(/^\[[xX ]\][ \t]*/, "", s); sub(/ — (estimate|оценка) .*$/, "", s); return cut(s, 160) }
    { tag = substr($0, 1, 1); v = substr($0, 3) }
    tag == "C" { N++; sha[N] = v; full[v] = N; next }
    tag == "R" {
      c = ""; if (match(v, /"commit": "[0-9a-f]+"/)) c = substr(v, RSTART + 11, RLENGTH - 12)
      ex = ""; if (match(v, /"exit": -?[0-9]+/)) ex = substr(v, RSTART + 8, RLENGTH - 8)
      by = ""; if (match(v, /"bytes": [0-9]+/)) by = substr(v, RSTART + 9, RLENGTH - 9)
      if (length(c) < 7 || ex != "0") next
      i = idx(c); if (i < 0) next
      cov = i + (index(v, "\"dirty\": true") > 0); if (cov > N) cov = N
      if (cov > maxcov) maxcov = cov
      if (by == "0") {
        cmd = ""; p = index(v, "\"cmd\": \"")
        if (p) { cmd = substr(v, p + 8); q = index(cmd, "\", \"commit\": "); cmd = q ? substr(cmd, 1, q - 1) : "" }
        key = substr(c, 1, 12) " " cmd
        if (!(key in seenz) && nz < 5) { seenz[key] = 1; nz++; print "Z\t" substr(c, 1, 7) "\t" cut(cmd, 100) }
      }
      next
    }
    tag == "E" { ne++; ent[ne] = v; next }
    tag == "M" { if (!mdone && claim(v)) { mdone = 1; mline = v }; next }
    END {
      if (!haverl) { for (k = 1; k <= ne; k++) if (claim(ent[k])) nn++; if (mdone && N >= 0) nn++; if (nn) print "U\t" nn; exit }
      for (k = 1; k <= ne; k++) {
        if (!claim(ent[k])) continue
        lt = tolower(ent[k]); e = -1; s = lt
        while (match(s, /[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]+/)) {
          b4 = RSTART > 1 ? substr(s, RSTART - 1, 1) : ""; af = substr(s, RSTART + RLENGTH, 1)
          tok = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
          if ((b4 != "" && index(WC, b4)) || (af != "" && index(WC, af)) || length(tok) > 64) continue
          i = idx(tok); if (i >= 0 && (e < 0 || i < e)) e = i
        }
        if (e >= 0) { if (maxcov < e) print "X\tE\t" substr(sha[e], 1, 7) "\t" text(ent[k]) }
        else if (maxcov < 0) print "X\tE\t-\t" text(ent[k])
      }
      if (mdone && N >= 0 && maxcov < N) print "X\tM\t" substr(sha[N], 1, 7) "\t" cut(mline, 160)
    }
  ')"
fi

# --- output -----------------------------------------------------------------------------------------------------------------
nE=0; nM=0; nZ=0; nU=0; clist=""; zlist=""
if [ "$lang" = ru ]; then
  T_dc="Сделано: %s (на \`%s\`): нет успешной проверки на этом коммите или позже"
  T_du="Сделано: %s: в этом прогоне нет ни одной успешной проверки"
  T_m="Итоговое сообщение: «%s» — нет успешной проверки на HEAD \`%s\`"
  T_z="Квитанция проверки с exit 0 и пустым выводом: \`%s\` на \`%s\` — проверка точно запускалась?"
  T_u="Заявлений о пройденных тестах или проверке: %s; не сверены: нет журнала квитанций (.claude/autopilot/receipt-log.jsonl), проверки не запускались через autopilot-receipt.py."
  H_t="**Заметка о правках тестов** — с \`%s\` изменены тесты, их настройки, CI или настройки хуков (это заметка, не приговор: честная работа с тестами — обычное дело; оцените каждую правку):"
  H_c="**Заявлено без квитанции** — лог говорит, что тесты прошли или всё проверено, но ни одна успешная проверка этого прогона (autopilot-receipt.py gate, exit 0) этого не покрывает:"
else
  T_dc="Done: %s (at \`%s\`): no passing gate at or after that commit"
  T_du="Done: %s: no passing gate in this run at all"
  T_m="The final message: \"%s\" — no passing gate at HEAD \`%s\`"
  T_z="Gate receipt with exit 0 and no output: \`%s\` at \`%s\` — did the gate really run?"
  T_u="%s claim(s) of passing tests or verification, not cross-checked: there is no receipt log (.claude/autopilot/receipt-log.jsonl): the gates were not run through autopilot-receipt.py."
  H_t="**Tamper note** — tests, test config, CI or hook settings changed since \`%s\` (a note, not a verdict: legitimate test work is common; judge each change):"
  H_c="**Claimed without a receipt** — the log says tests pass or the work was verified, and no passing gate of this run (autopilot-receipt.py gate, exit 0) covers it:"
fi
while IFS="$tab" read -r t a b c; do
  # shellcheck disable=SC2059  # the formats are the label strings above
  case "$t" in
    X) if [ "$a" = M ]; then nM=1; clist="$clist- $(printf "$T_m" "$c" "$b")$nl"
       else nE=$((nE + 1)); if [ "$b" != - ]; then clist="$clist- $(printf "$T_dc" "$c" "$b")$nl"; else clist="$clist- $(printf "$T_du" "$c")$nl"; fi; fi ;;
    Z) nZ=$((nZ + 1)); zlist="$zlist- $(printf "$T_z" "$b" "$a")$nl" ;;
    U) nU="$a" ;;
  esac
done <<< "$cl"

if [ "$short" = 1 ]; then
  out=""
  if [ "$ntam" -gt 0 ]; then
    out="tamper: $ntam file(s) of tests, test config, CI or hook settings changed since $base"
    [ "$ndecl" -gt 0 ] && out="$out ($ndecl declared)"
    s="$shi"; k="$nhi"
    while [ "$k" -lt 4 ] && [ -n "$slo" ]; do
      case "$slo" in *", "*) f="${slo%%, *}"; slo="${slo#*, }" ;; *) f="$slo"; slo="" ;; esac
      s="${s:+$s, }$f"; k=$((k + 1))
    done
    out="$out: $s"; [ "$ntam" -gt "$k" ] && out="$out, …"
  fi
  c=""
  [ "$nE" -gt 0 ] && c="$nE Done entr$([ "$nE" = 1 ] && echo y || echo ies)"
  [ "$nM" -gt 0 ] && c="${c:+$c and }the final message"
  [ -n "$c" ] && out="${out:+$out; }claimed without a gate receipt: $c"
  [ "$nZ" -gt 0 ] && out="${out:+$out; }$nZ gate receipt(s) with exit 0 and no output"
  [ -n "$out" ] && printf 'Evidence note (a note, not a block) — %s.\n' "$out"
  exit 0
fi
body=""
if [ "$ntam" -gt 0 ]; then
  # shellcheck disable=SC2059
  body="$(printf "$H_t" "$base")$nl$nl$tam"
  [ "$ntam" -gt 40 ] && body="$body- … (+$((ntam - 40)))$nl"
fi
if [ -n "$clist$zlist" ]; then body="${body:+$body$nl}$H_c$nl$nl$clist$zlist"
elif [ "$nU" != 0 ]; then
  # shellcheck disable=SC2059
  body="${body:+$body$nl}$(printf "$T_u" "$nU")$nl"
fi
[ -n "$body" ] && printf '%s' "$body"
exit 0
