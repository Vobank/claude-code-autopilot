#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — reviewer canary: measures whether a strict review would have caught real bugs.
# https://github.com/Vobank/claude-code-autopilot
#
# A canary round (skills/autopilot/references/review.md) plants 1–2 known bugs into a throwaway copy of the run's
# HEAD, has the strict reviewer review that copy without telling it, and scores whether the reviewer reported them.
# A nits-only verdict counts toward convergence only when every canary was reported.
#
# Usage:  bash autopilot-canary.sh create [--project DIR] [--from CHECKOUT]
#         bash autopilot-canary.sh seal   [--project DIR] ID
#         bash autopilot-canary.sh score  [--project DIR] ID FINDINGS.md   (FINDINGS "-" = stdin)
#         bash autopilot-canary.sh clean  [--project DIR] ID|--all
#         (project: default $CLAUDE_PROJECT_DIR, else the current directory; CHECKOUT: the checkout whose HEAD is
#         copied — the run's worktree with isolation=worktree, default the project)
#
# create  adds a scratch worktree <parent>/<project>-canary-<ID> on a new branch autopilot-canary/<ID> at CHECKOUT's
#         HEAD (commit first: uncommitted changes are not copied) and the state folder .claude/autopilot/canary/<ID>/.
#         Prints id=, scratch= (where the saboteur plants the bugs) and canaries= (the sealed canary file the
#         saboteur writes: one line per canary, "ID|path relative to the project|line|keyword,keyword|what").
# seal    checks the canary file (1–2 canaries; every changed file is a canary file and every canary file changed;
#         the line exists), commits the saboteur's edits on the scratch branch, and exports the tree into a fresh
#         repository <parent>/<project>-canary-<ID>-review with a single commit and no history, so the reviewer can
#         neither see the canary file nor diff the copy against the run's branch. Records the canary file's checksum.
#         Prints review= (the path to give the reviewer).
# score   matches the reviewer's findings (Markdown) against the sealed canaries: a canary is found when one finding
#         rated minor or worse names its file and either one of its keywords or a line within 3 of it. Findings that
#         match no canary decide the verdict (nits-only, or the highest severity). Appends the round to
#         .claude/autopilot/canary.tsv (read by autopilot-report.sh) and prints the result; counts=yes only for
#         all canaries found and a nits-only verdict. Refuses a canary file changed after the seal.
# clean   removes only what create and seal made for that ID: the scratch worktree (git worktree remove --force,
#         after checking it is a linked worktree of this repository at the recorded path with autopilot-canary/<ID>
#         or a detached HEAD checked out), the branch autopilot-canary/<ID>, and the review copy (only at the
#         recorded path, with its marker .git/autopilot-canary naming that ID). The state folder and canary.tsv stay.
#         --all: every round not cleaned yet.
# Never:  touches the user's checkout or the run's branch or worktree (no checkout, commit, stash, reset there; only
#         HEAD is read), merges, pushes, deletes any other branch, tag or folder. Git runs with core.fsmonitor off,
#         never over a home-directory or filesystem-root repository; state reached through a link, or tracked by
#         git, is refused.
# Exit:   0 on success; 1 with the reason on stderr. Paths in messages are single-quoted, ready to paste.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows. Needs git and tar.

cr=$'\r'; tab=$'\t'
die() { printf 'autopilot-canary: %s\n' "$1" >&2; exit 1; }
warn() { printf 'autopilot-canary: %s\n' "$1" >&2; }
q() {   # q <s> -> stdout: s single-quoted for a POSIX shell (' becomes '\'')
  local s="$1" a="'" r=""
  while :; do
    case "$s" in *"$a"*) r="$r${s%%"$a"*}$a\\$a$a"; s="${s#*"$a"}" ;; *) printf '%s' "$a$r$s$a"; return ;; esac
  done
}
usage() { sed -n '9,15p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 1; }

cmd="${1:-}"; [ -n "$cmd" ] || usage; shift
root=""; from=""; args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --project) [ "$#" -ge 2 ] || die "--project needs a folder"; root="$2"; shift 2 ;;
    --from)    [ "$#" -ge 2 ] || die "--from needs a folder"; from="$2"; shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
root="${root:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
d="$root/.claude/autopilot"; cdir="$d/canary"; tsv="$d/canary.tsv"
IDC="autopilot-canary"   # identity of the scratch commits (the branch is never merged)
case "$cmd" in create|seal|score|clean) ;; -h|--help|help) usage ;; *) die "unknown command \"$cmd\" (create, seal, score, clean)" ;; esac

git --version >/dev/null 2>&1 || die "git is not installed"
[ -d "$root" ] || die "project folder $(q "$root") does not exist"
gitp() { git -c core.fsmonitor=false -C "$root" "$@"; }
top="$(gitp rev-parse --show-toplevel 2>/dev/null)" || top=""
[ -n "$top" ] || die "$(q "$root") is not in a git repository"
case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) die "the repository is at a filesystem root: not used" ;; esac
if [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then die "the repository is the home directory (dotfiles): not used"; fi
prefix="$(gitp rev-parse --show-prefix 2>/dev/null)"; prefix="${prefix%/}"
{ [ -L "$root/.claude" ] || [ -L "$d" ] || [ -L "$cdir" ] || [ -L "$tsv" ]; } && die "$(q "$d") is reached through a symbolic link: foreign state"
[ -n "$(gitp ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ] && die "git tracks files in $(q "$d"): they came with the repository"

# commondir <checkout> -> R: the repository's shared git directory, as an absolute physical path ("" when none).
commondir() {
  local c
  R=""; c="$(git -c core.fsmonitor=false -C "$1" rev-parse --git-common-dir 2>/dev/null)" || return 1
  [ -n "$c" ] || return 1
  R="$(cd "$1" 2>/dev/null && cd "$c" 2>/dev/null && pwd -P)" || R=""
  [ -n "$R" ]
}
commondir "$top" || die "cannot find the git directory of $(q "$top")"; common="$R"

# State of one round: .claude/autopilot/canary/<ID>/state (key=value) and .../canaries (the sealed canary file).
validid() { case "$1" in [0-9]*) case "$1" in *[!0-9-]*) return 1 ;; esac ;; *) return 1 ;; esac; [ "${#1}" -le 24 ]; }
load() {   # load <id>: the round's state into S_* (refuses a round this script did not make)
  local id="$1" ln i=0
  validid "$id" || die "\"$id\" is not a canary round ID (YYYYMMDD-HHMMSS)"
  sd="$cdir/$id"; sf="$sd/state"; cf="$sd/canaries"
  { [ -L "$sd" ] || [ -L "$sf" ] || [ -L "$cf" ]; } && die "$(q "$sd") holds a symbolic link: foreign state"
  [ -f "$sf" ] || die "no canary round $id in $(q "$cdir")"
  S_wt=""; S_br=""; S_base=""; S_review=""; S_sealed=""; S_cleaned=""; S_prefix=""
  while [ "$i" -lt 32 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in
      worktree=*) S_wt="${ln#worktree=}" ;;  branch=*) S_br="${ln#branch=}" ;;  base=*) S_base="${ln#base=}" ;;
      review=*) S_review="${ln#review=}" ;;  sealed=*) S_sealed="${ln#sealed=}" ;;
      cleaned=*) S_cleaned="${ln#cleaned=}" ;;  prefix=*) S_prefix="${ln#prefix=}" ;;
    esac
  done < "$sf"
  # Only what create itself writes is accepted: the name pattern ties the paths and the branch to this ID.
  [ "$S_br" = "autopilot-canary/$id" ] || die "$(q "$sf") does not name the branch autopilot-canary/$id: not this script's round"
  [ "$S_wt" = "${top%/*}/${top##*/}-canary-$id" ] || die "$(q "$sf") names the scratch worktree $(q "$S_wt"), not $(q "${top%/*}/${top##*/}-canary-$id"): not this script's round"
  [ -z "$S_review" ] || [ "$S_review" = "$S_wt-review" ] || die "$(q "$sf") names the review copy $(q "$S_review"), not $(q "$S_wt-review")"
  [ "$S_prefix" = "$prefix" ] || die "$(q "$sf") was made for the project folder '${S_prefix:-.}' of the repository, not '${prefix:-.}'"
}
setstate() {   # setstate <key> <value>: replace or add one line (a fresh file renamed into place)
  local t ln
  t="$(mktemp "$sd/.state.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$sd")"
  { while IFS= read -r ln || [ -n "$ln" ]; do case "$ln" in "$1="*) ;; *) printf '%s\n' "$ln" ;; esac; done < "$sf"
    printf '%s=%s\n' "$1" "$2"; } > "$t" && mv -f "$t" "$sf" || { rm -f "$t"; die "cannot write $(q "$sf")"; }
}
# scratchok: the recorded scratch folder is a linked worktree of this repository — not the project's checkout or any
# folder outside the pattern — and has its own branch (or, for clean, a detached HEAD) checked out.
scratchok() {
  local h c
  [ -d "$S_wt" ] && [ ! -L "$S_wt" ] || return 1
  [ "$S_wt" -ef "$top" ] && return 1
  [ -f "$S_wt/.git" ] || return 1
  commondir "$S_wt" && [ "$R" -ef "$common" ] || return 1
  c="$(git -c core.fsmonitor=false -C "$S_wt" rev-parse --show-toplevel 2>/dev/null)" && [ "$c" -ef "$S_wt" ] || return 1
  h="$(git -c core.fsmonitor=false -C "$S_wt" symbolic-ref -q HEAD 2>/dev/null)"
  [ "$h" = "refs/heads/$S_br" ] && return 0
  [ "${1:-}" = detached-ok ] && [ -z "$h" ] && return 0
  return 1
}
gits() { git -c core.fsmonitor=false -c core.quotepath=false -c user.name="$IDC" -c user.email="$IDC@invalid" -c commit.gpgsign=false -C "$S_wt" "$@"; }

# readcanaries: parse the canary file into C_id C_file C_line C_kw (arrays; the "what" field is for people); dies on a malformed file.
readcanaries() {
  local ln n=0 id f l k rest
  C_id=(); C_file=(); C_line=(); C_kw=()
  { [ -f "$cf" ] && [ ! -L "$cf" ]; } || die "no canary file at $(q "$cf"): the saboteur writes it before the seal"
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in ''|'#'*) continue ;; esac
    n=$((n + 1)); [ "$n" -le 16 ] || die "$(q "$cf") has too many lines"
    id="${ln%%|*}"; rest="${ln#*|}"; f="${rest%%|*}"; rest="${rest#*|}"; l="${rest%%|*}"; rest="${rest#*|}"
    k="${rest%%|*}"
    case "$ln" in *'|'*'|'*'|'*'|'*) ;; *) die "$(q "$cf") line $n is not \"ID|file|line|keywords|what\"" ;; esac
    f="${f#./}"
    case "$l" in ''|*[!0-9]*) die "canary $id: the line \"$l\" is not a number" ;; esac
    case "$f" in ''|/*|*..*|*[[:cntrl:]]*) die "canary $id: \"$f\" is not a path inside the project" ;; esac
    case "$id" in ''|*[!A-Za-z0-9_-]*) die "canary ID \"$id\" may use only letters, digits, _ and -" ;; esac
    [ -n "${k//[ ,]/}" ] || die "canary $id has no keywords (distinctive words a finding about it would contain)"
    C_id+=("$id"); C_file+=("$f"); C_line+=("$((10#$l))"); C_kw+=("$k")
  done < "$cf"
  [ "${#C_id[@]}" -ge 1 ] || die "$(q "$cf") lists no canary"
  [ "${#C_id[@]}" -le 2 ] || die "$(q "$cf") lists ${#C_id[@]} canaries: plant 1 or 2"
}
sum() { cksum < "$1" | { read -r a b _; printf '%s-%s' "$a" "$b"; }; }

# --- create --------------------------------------------------------------------------------------------------------
if [ "$cmd" = create ]; then
  [ "${#args[@]}" -eq 0 ] || die "create takes no ID: it makes a new one"
  from="${from:-$root}"; from="${from%/}"
  [ -d "$from" ] || die "--from $(q "$from") is not a folder"
  commondir "$from" && [ "$R" -ef "$common" ] || die "--from $(q "$from") is not a checkout of the project's repository"
  base="$(git -c core.fsmonitor=false -C "$from" rev-parse -q --verify 'HEAD^{commit}' 2>/dev/null)" || base=""
  [ -n "$base" ] || die "$(q "$from") has no commit yet"
  [ -n "$(git -c core.fsmonitor=false -C "$from" status --porcelain --untracked-files=no 2>/dev/null | head -n 1)" ] \
    && warn "$(q "$from") has uncommitted changes: only its last commit is copied"
  mkdir -p "$cdir" 2>/dev/null || die "cannot create $(q "$cdir")"
  id0="$(date +%Y%m%d-%H%M%S)"; id="$id0"; k=1
  while :; do
    wt="${top%/*}/${top##*/}-canary-$id"; br="autopilot-canary/$id"
    if ! { [ -e "$wt" ] || [ -L "$wt" ] || [ -e "$wt-review" ] || [ -e "$cdir/$id" ] || gitp show-ref --verify -q "refs/heads/$br"; }; then
      mkdir "$cdir/$id" 2>/dev/null && break   # mkdir: of two creates at the same moment only one gets the ID
    fi
    k=$((k + 1)); [ "$k" -le 99 ] || die "no free canary ID near $id0"
    id="$id0-$k"
  done
  sd="$cdir/$id"; sf="$sd/state"; cf="$sd/canaries"
  # The worktree first: if git refuses, nothing but the empty state folder exists (and is removed).
  if ! gitp worktree add -q -b "$br" "$wt" "$base" >/dev/null 2>&1; then
    rmdir "$sd" 2>/dev/null; die "git worktree add -b $(q "$br") $(q "$wt") $base failed: nothing was changed"
  fi
  printf 'worktree=%s\nbranch=%s\nbase=%s\nfrom=%s\nprefix=%s\ncreated=%s\n' "$wt" "$br" "$base" "$from" "$prefix" "$(date +%s)" > "$sf" \
    || die "cannot write $(q "$sf") (the scratch worktree $(q "$wt") exists; remove it with: git worktree remove --force $(q "$wt") && git branch -D $(q "$br"))"
  printf 'id=%s\nscratch=%s\ncanaries=%s\n' "$id" "$wt${prefix:+/$prefix}" "$cf"
  exit 0
fi

[ "${#args[@]}" -ge 1 ] || die "$cmd needs a canary round ID (create prints it)"

# --- seal ----------------------------------------------------------------------------------------------------------
if [ "$cmd" = seal ]; then
  [ "${#args[@]}" -eq 1 ] || die "seal takes one ID"
  id="${args[0]}"; load "$id"
  [ -z "$S_cleaned" ] || die "round $id was cleaned up already"
  [ -z "$S_sealed" ] || die "round $id is sealed already (review copy: $(q "$S_review"))"
  scratchok || die "$(q "$S_wt") is not this round's scratch worktree with $(q "$S_br") checked out: not sealed"
  readcanaries
  # The saboteur's edits become one commit on the scratch branch — never anywhere else (scratchok checked HEAD).
  gits add -u -- . >/dev/null 2>&1 || die "git add in $(q "$S_wt") failed"
  if ! gits diff --cached --quiet 2>/dev/null; then
    # No hooks: a pre-commit check would rightly reject the planted bugs, and this commit is never merged.
    mkdir -p "$sd/.nohooks" 2>/dev/null
    gits -c core.hooksPath="$sd/.nohooks" commit -q -m "canary $id" >/dev/null 2>&1 || die "git commit in $(q "$S_wt") failed"
  fi
  un="$(gits ls-files --others --exclude-standard 2>/dev/null | head -n 3)"
  [ -n "$un" ] && warn "untracked files in the scratch worktree are not part of the review copy: ${un//$'\n'/, }"
  changed="$(gits diff --name-only "$S_base" HEAD -- 2>/dev/null)"
  [ -n "$changed" ] || die "nothing was planted: the scratch branch $(q "$S_br") does not differ from its base"
  # Every changed file is a canary file, and every canary file changed: unrecorded edits would make the score lie.
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    rel="${f#"${prefix:+$prefix/}"}"; hit=0
    for c in "${C_file[@]}"; do [ "$c" = "$rel" ] && hit=1; done
    [ "$hit" = 1 ] || die "$(q "$f") was changed in the scratch copy but is not in the canary file: record it or undo the change"
  done <<< "$changed"
  i=0
  while [ "$i" -lt "${#C_id[@]}" ]; do
    p="${prefix:+$prefix/}${C_file[$i]}"
    printf '%s\n' "$changed" | grep -qxF -e "$p" || die "canary ${C_id[$i]}: $(q "${C_file[$i]}") was not changed"
    n="$(gits show "HEAD:$p" 2>/dev/null | wc -l | tr -d ' ')"
    [ "${C_line[$i]}" -ge 1 ] && [ "${C_line[$i]}" -le "$((n + 1))" ] || die "canary ${C_id[$i]}: line ${C_line[$i]} is outside $(q "${C_file[$i]}") ($n lines)"
    i=$((i + 1))
  done
  # The review copy: the scratch tree in a fresh repository with one commit — no history, no other branches.
  rv="$S_wt-review"
  { [ -e "$rv" ] || [ -L "$rv" ]; } && die "$(q "$rv") already exists: not overwritten"
  tar --version >/dev/null 2>&1 || die "tar is not installed"
  mkdir "$rv" 2>/dev/null || die "cannot create $(q "$rv")"
  if [ -n "$prefix" ]; then tree="HEAD:$prefix"; else tree="HEAD"; fi
  gits archive --format=tar "$tree" | tar -xf - -C "$rv" || { rm -rf "$rv"; die "could not export the scratch tree into $(q "$rv")"; }
  gr() { git -c core.fsmonitor=false -c user.name="reviewer-snapshot" -c user.email="snapshot@invalid" -c commit.gpgsign=false -C "$rv" "$@"; }
  { gr init -q && gr add -A -f . && gr -c core.hooksPath="$sd/.nohooks" commit -q -m "Snapshot for review"; } >/dev/null 2>&1 || { rm -rf "$rv"; die "could not create the review repository in $(q "$rv")"; }
  printf '%s\n' "$id" > "$rv/.git/autopilot-canary" || { rm -rf "$rv"; die "cannot mark $(q "$rv")"; }
  chmod a-w "$cf" 2>/dev/null
  setstate review "$rv"; setstate sealed "$(sum "$cf")"
  printf 'review=%s\n' "$rv"
  exit 0
fi

# --- score ---------------------------------------------------------------------------------------------------------
if [ "$cmd" = score ]; then
  [ "${#args[@]}" -eq 2 ] || die "score takes an ID and the reviewer's findings file (or - for stdin)"
  id="${args[0]}"; fnd="${args[1]}"; load "$id"
  [ -n "$S_sealed" ] || die "round $id is not sealed: run seal first, then the review"
  { [ -f "$cf" ] && [ ! -L "$cf" ] && [ "$(sum "$cf")" = "$S_sealed" ]; } || die "the canary file $(q "$cf") changed after the seal: round $id cannot be scored"
  readcanaries
  if [ "$fnd" = - ]; then ftmp="$(mktemp "$sd/.findings.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$sd")"; cat > "$ftmp"; fnd="$ftmp"; fi
  [ -f "$fnd" ] || die "no findings file $(q "$fnd")"
  ctmp="$(mktemp "$sd/.c.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$sd")"
  i=0; while [ "$i" -lt "${#C_id[@]}" ]; do printf '%s|%s|%s|%s\n' "${C_id[$i]}" "${C_file[$i]}" "${C_line[$i]}" "${C_kw[$i]}"; i=$((i + 1)); done > "$ctmp"
  # Findings are Markdown: one unit per top-level list item (or paragraph), its indented lines included. A unit's
  # severity is the first of blocker/critical/major/minor/nit near its start, else that of the heading it sits under.
  res="$(awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function sevof(s,   w, p, best, bp, r) {
      best = 0; bp = 100000
      for (w in R) if (match(s, "(^|[^a-z])" w "([^a-z]|$)")) { p = RSTART; if (p < bp) { bp = p; best = R[w] } }
      return best
    }
    function nearline(u, base, ln,   s, p, n1, n2, rest) {
      s = u
      while ((p = index(s, base ":")) > 0) {
        s = substr(s, p + length(base) + 1)
        if (match(s, /^[0-9]+/)) {
          n1 = substr(s, 1, RLENGTH) + 0; n2 = n1; rest = substr(s, RLENGTH + 1)
          if (match(rest, /^-[0-9]+/)) n2 = substr(rest, 2, RLENGTH - 1) + 0
          if (ln >= n1 - 3 && ln <= n2 + 3) return 1
        }
      }
      s = u
      while (match(s, /lines? [0-9]+/)) {
        n1 = substr(s, RSTART, RLENGTH); sub(/^lines? /, "", n1); n1 += 0
        if (ln >= n1 - 3 && ln <= n1 + 3) return 1
        s = substr(s, RSTART + RLENGTH)
      }
      return 0
    }
    function flush(   s, sv, j, f, base, k, nk, kw, hit, any) {
      if (cur == "") return
      s = tolower(cur); cur = ""
      sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/, "", s)
      sv = sevof(substr(s, 1, 80)); if (sv == 0) sv = hsev
      any = 0
      for (j = 1; j <= nc; j++) {
        f = tolower(F[j]); base = f; sub(/.*\//, "", base)
        if (index(s, f) == 0 && index(s, base) == 0) continue
        hit = nearline(s, base, L[j]) || (f != base && nearline(s, f, L[j]))
        nk = split(K[j], kw, ",")
        for (k = 1; k <= nk && !hit; k++) { kw[k] = trim(tolower(kw[k])); if (kw[k] != "" && index(s, kw[k]) > 0) hit = 1 }
        if (hit) { any = 1; if (sv > B[j]) B[j] = sv }
      }
      if (!any && sv > 0) { other++; if (sv > omax) omax = sv }
    }
    BEGIN { R["nit"] = 1; R["minor"] = 2; R["major"] = 3; R["critical"] = 4; R["blocker"] = 4; R["nits"] = 1; R["minors"] = 2; R["majors"] = 3; R["blockers"] = 4; nc = 0; hsev = 0; cur = "" }
    FNR == NR { n = split($0, a, "|"); nc++; I[nc] = a[1]; F[nc] = a[2]; L[nc] = a[3] + 0; K[nc] = a[4]; B[nc] = 0; next }
    {
      l = $0; sub(/\r$/, "", l)
      if (l ~ /^[ \t]*$/) { flush(); next }
      # A heading (Markdown, a short bold line, or "Top 3 changes"): its severity word applies to the items under it;
      # the "Top 3" summary repeats findings, so its items are skipped.
      if (l ~ /^[ \t]*#/ || (l ~ /^[ \t]*\*\*[^*]+\*\*:?[ \t]*$/ && length(l) <= 48) || tolower(l) ~ /^[ \t]*(\*\*)?top (3|three)/) {
        flush(); hsev = sevof(tolower(l)); if (tolower(l) ~ /top (3|three)/) hsev = -1; next
      }
      if (hsev < 0) next
      if (l ~ /^ ?([-*+]|[0-9]+[.)])[ \t]/ || l ~ /^ ?(\*\*)?\[/ || cur == "") { flush(); cur = l; next }
      cur = cur " " l
    }
    END { flush(); for (j = 1; j <= nc; j++) print "c " I[j] " " B[j]; print "o " other + 0 " " omax + 0 }
  ' "$ctmp" "$fnd")" || { rm -f "$ctmp" "${ftmp:-}"; die "could not read the findings"; }
  rm -f "$ctmp" "${ftmp:-}"
  sevname() { case "$1" in 4) R=blocker ;; 3) R=major ;; 2) R=minor ;; 1) R=nit ;; *) R=unrated ;; esac; }
  planted="${#C_id[@]}"; found=0; nitr=0; lines=""; i=0
  while IFS=' ' read -r kind a b; do
    case "$kind" in
      c) sevname "$b"
         if [ "$b" -ge 2 ]; then found=$((found + 1)); st="found ($R)"
         elif [ "$b" = 1 ]; then nitr=$((nitr + 1)); st="reported only as a nit: not counted"
         else st="missed"; fi
         lines="$lines  $a: $st — ${C_file[$i]}:${C_line[$i]}"$'\n'; i=$((i + 1)) ;;
      o) others="$a"; omax="$b" ;;
    esac
  done <<< "$res"
  recall=$((found * 100 / planted))
  if [ "$omax" -le 1 ]; then verdict="nits-only"; else sevname "$omax"; verdict="$R"; fi
  if [ "$found" = "$planted" ] && [ "$verdict" = nits-only ]; then counts=yes; why="every canary reported and the rest is nits"
  elif [ "$found" != "$planted" ]; then counts=no; why="$((planted - found)) of $planted canaries not reported: the review is not trusted"
  else counts=no; why="the other findings include $verdict"; fi
  printf 'canary round %s: planted %s, found %s (recall %s%%)\n%s' "$id" "$planted" "$found" "$recall" "$lines"
  printf 'other findings: %s, verdict: %s\n' "$others" "$verdict"
  printf 'counts toward convergence: %s (%s)\n' "$counts" "$why"
  # The round's line in canary.tsv (a later score of the same round replaces it).
  t="$(mktemp "$d/.canary.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$d")"
  { if [ -f "$tsv" ]; then while IFS= read -r ln || [ -n "$ln" ]; do case "$ln" in "$id$tab"*) ;; *) printf '%s\n' "$ln" ;; esac; done < "$tsv"
    else printf 'id\tplanted\tfound\tnit_rated\tother\tverdict\tcounts\tscored\n'; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$planted" "$found" "$nitr" "$others" "$verdict" "$counts" "$(date +%s)"
  } > "$t" && mv -f "$t" "$tsv" || { rm -f "$t"; die "cannot write $(q "$tsv")"; }
  setstate scored "$found/$planted $verdict $counts"
  exit 0
fi

# --- clean ---------------------------------------------------------------------------------------------------------
cleanone() {   # cleanone <id>: 0 when everything of that round is gone; 1 (with a warning) when something was kept
  local id="$1" ok=0 h
  load "$id"
  # The review copy: only at the recorded path and only with its marker naming this round.
  if [ -n "$S_review" ] && { [ -e "$S_review" ] || [ -L "$S_review" ]; }; then
    h=""; { [ -d "$S_review" ] && [ ! -L "$S_review" ] && [ -f "$S_review/.git/autopilot-canary" ] && [ ! -L "$S_review/.git/autopilot-canary" ]; } \
      && IFS= read -r h < "$S_review/.git/autopilot-canary"
    if [ "${h%"$cr"}" = "$id" ] && ! [ "$S_review" -ef "$top" ]; then
      chmod -R u+w "$S_review" 2>/dev/null; rm -rf "$S_review" 2>/dev/null
      [ -e "$S_review" ] && { warn "could not delete the review copy $(q "$S_review")"; ok=1; }
    else warn "$(q "$S_review") is not round $id's review copy (no marker): left alone"; ok=1; fi
  fi
  # The scratch worktree: only a linked worktree of this repository at the recorded path, on its branch (or detached).
  if [ -e "$S_wt" ] || [ -L "$S_wt" ]; then
    if scratchok detached-ok; then
      gitp worktree remove --force "$S_wt" >/dev/null 2>&1 || { warn "git worktree remove --force $(q "$S_wt") failed"; ok=1; }
    else warn "$(q "$S_wt") is not round $id's scratch worktree (another branch is checked out, or it is not a worktree of this repository): left alone"; ok=1; fi
  elif gitp worktree list --porcelain 2>/dev/null | grep -qxF "worktree $S_wt"; then
    gitp worktree remove "$S_wt" >/dev/null 2>&1   # its folder is gone: git forgets that one entry (never a global prune)
  fi
  # The branch: only autopilot-canary/<id>, and only once no worktree has it checked out.
  if gitp show-ref --verify -q "refs/heads/$S_br"; then
    if [ "$ok" = 0 ]; then gitp branch -D "$S_br" >/dev/null 2>&1 || { warn "git branch -D $(q "$S_br") failed (is it checked out somewhere?)"; ok=1; }
    else warn "branch $(q "$S_br") kept until its worktree is gone"; fi
  fi
  [ "$ok" = 0 ] && { setstate cleaned "$(date +%s)"; printf 'cleaned %s\n' "$id"; }
  return "$ok"
}
if [ "${args[0]}" = --all ]; then
  rc=0; nn=0
  for s in "$cdir"/*/state; do
    [ -f "$s" ] || continue
    id="${s%/state}"; id="${id##*/}"; validid "$id" || continue
    grep -q '^cleaned=' "$s" 2>/dev/null && continue
    nn=$((nn + 1)); ( cleanone "$id" ) || rc=1
  done
  [ "$nn" -gt 0 ] || printf 'nothing to clean\n'
  exit "$rc"
fi
[ "${#args[@]}" -eq 1 ] || die "clean takes one ID or --all"
cleanone "${args[0]}"
