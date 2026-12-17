#!/usr/bin/env bash
# claude-code-autopilot — SessionStart hook: re-anchor the run after a compaction or a resume (issue #29); also the
# PreCompact hook (#41): the same ownership checks, then what the compaction summary must keep, as plain text.
# https://github.com/Vobank/claude-code-autopilot
#
# After a compaction (or a resumed session) the model keeps only a summary: nothing mechanical pointed it back at the
# run's state until the next Stop round ("Replacing compaction with a handover", Samir Eldirini, dev.to; the baseline
# check before new work is from Anthropic's "Effective harnesses for long-running agents").
# Registered for SessionStart with the matcher compact|resume; any other source (startup, clear) is ignored here too.
# Input:  SessionStart JSON on stdin (session_id, transcript_path, cwd, source). Missing or malformed: silent.
# Output: only while THIS session owns a live autopilot run (the Stop hook's rule: the flag .claude/autopilot/on names
#         this session in session=; an unowned flag counts only with the nonce proof the Stop hook claims it by — the
#         run record <config>/autopilot-runs/<nonce> for this folder and the nonce inside one of this session's own
#         Bash/PowerShell/Write calls; nothing is claimed or written here), one JSON line:
#         {"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"…"}} with the run's goal (and the
#         user's own words, the Goal's "> " lines, verbatim), its non-goals, unticked bar criteria, the top unfinished
#         plan item, the newest settled decisions (D-n, not vetoed), dead ends (Stuck), the run's worktree when the run
#         file says mode=worktree, the last 3 commits, a note that the summary's claims are unverified since the
#         compaction, the transcript path to search, and a one-line rule: re-open the autopilot skill, read the log,
#         run the quality gates before new work (#41, re-anchor v2: Cognition's verbatim goal, Codex PLANS.md's settled
#         decisions and non-goals, Tamba 2607.13071 on summaries recording unconfirmed output as confirmed).
#         At most ~3 500 bytes (it is paid on every compaction): long lines are cut, a cut never splits a character.
#         Silent otherwise: another session's run, no flag, a task flag (task mode has no log), foreign state (a
#         .claude/autopilot reached through a link, a linked flag or log, or a state folder git tracks: it came with the
#         repository), a missing log.
# Writes: only when it injects: the marker .claude/autopilot/.anchored ("at=<epoch>", "source=<compact|resume>"; a temp file
#         and one mv, never through a link) and one flight line {"v":1,"t":…,"ev":"anchor","source":…} (as the StopFailure
#         hook writes its line; never through a link). The Stop hook ignores both: they let Arena and replay.py count the
#         anchors that were delivered. Nothing is claimed or written for a non-owner, a task flag or foreign state.
# Headless: the hook reads only stdin and the project folder, so `claude -p` (CLAUDE_CODE_ENTRYPOINT=sdk-cli) needs no
#         special case: a long -p run compacts like an interactive one and gets the same text. A -p --resume says
#         "a resume", which is true there too. The output is JSON on stdout only, nothing on stderr, no prompt, no stall.
# Reads:  the flag, log.md, run and worktree in <project>/.claude/autopilot (bounded, never through a link), the run's
#         worktree's .git and gitdir files (wtvalid), git ls-files for the tracked check, and — only for an unowned
#         flag — the run record and this session's transcript. Never blocks, always exits 0.
# Speed:  no fork unless this session owns the run; then two git calls (plus awk and grep for an unowned flag). Builtins
#         read the log (at most 1 500 reads of 1 024 bytes). Bash 3.2+, GNU and BSD userlands, Git Bash on Windows.
LC_ALL=C
cr=$'\r'; nl=$'\n'; bom=$'\xef\xbb\xbf'
input=""
# bounded; the rest is drained unread (Claude Code counts an unread stdin as a failed hook)
[ -t 0 ] || { IFS= read -r -d '' -n 65536 input && { if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 65536 _; do :; done; else cat >/dev/null 2>&1; fi; }; } || :
flat="${input//$cr/}"; flat="${flat//$nl/}"
jstr() {   # jstr <key> -> R: string value of a JSON key, Windows "\\" turned into "/"
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"" v=""
  [[ $flat =~ $re ]] && v="${BASH_REMATCH[1]}"
  R="${v//\\\\//}"
}
jstr hook_event_name; ev="$R"
if [ "$ev" = PreCompact ]; then src=precompact   # #41: the same checks, then plain-text instructions for the summariser
else jstr source; case "$R" in compact|resume) src="$R" ;; *) exit 0 ;; esac; fi
jstr session_id; sid="$R"
case "$sid" in ''|*[!A-Za-z0-9_-]*) exit 0 ;; esac
jstr transcript_path; tpath="$R"; jstr cwd; cwd="$R"
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
d="$root/.claude/autopilot"; flag="$d/on"; log="$d/log.md"
{ [ -L "$root/.claude" ] || [ -L "$d" ] || [ -L "$flag" ] || [ ! -f "$flag" ]; } && exit 0

# The flag, read as the Stop hook reads it (bounded, CR and BOM stripped; the first session=, the last nonce=).
owner=""; nonce=""; fmode=""; i=0
while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
  case "$ln" in
    session=*) [ -z "$owner" ] && owner="${ln#session=}" ;;
    nonce=*)   nonce="${ln#nonce=}" ;;
    mode=*)    fmode="${ln#mode=}"; fmode="${fmode//[[:space:]]/}" ;;
  esac
done < "$flag"
case "$owner" in ''|*[!A-Za-z0-9_-]*) owner="" ;; esac
case "$nonce" in *[!A-Za-z0-9_-]*) nonce="" ;; esac
[ "${#nonce}" -ge 8 ] || nonce=""
[ "$nonce" = k3v9q2xw7m4p ] && nonce=""   # the skill's example value: anyone may have copied it
[ "$fmode" = task ] && exit 0             # a task's flag: task mode keeps task.md, not this log
if [ "$owner" != "$sid" ]; then
  [ -n "$owner" ] && exit 0   # another session's run (even if it looks gone: takeover is the skill's job)
  # Unowned flag: the Stop hook binds it only to the session that wrote it (see autopilot-stop.sh, "Unowned flag"):
  # a run record for this very folder and the exact nonce inside one of this session's own file-writing tool calls.
  # The same proof here, read-only: the claim itself stays the Stop hook's.
  [ -n "$nonce" ] || exit 0
  runrec="$cfgdir/autopilot-runs/$nonce"; recdir=""
  { [ -f "$runrec" ] && [ ! -L "$runrec" ]; } || exit 0
  IFS= read -r -n 4096 recdir < "$runrec" 2>/dev/null; recdir="${recdir#project=}"; recdir="${recdir%"$cr"}"
  { [ -n "$recdir" ] && [ "$recdir" -ef "$d" ] && [ -n "$tpath" ] && [ -f "$tpath" ]; } || exit 0
  awk '{ gsub(/"type":"/, "\n&"); print }' "$tpath" 2>/dev/null \
    | grep -qE "^\"type\":\"tool_use\",(\"id\":\"[^\"]*\",)?\"name\":\"(Bash|PowerShell|Write)\",.*([^A-Za-z0-9_-]|[\\\`]n)nonce=$nonce([^A-Za-z0-9_-]|\$)" \
    || exit 0
fi

# Foreign state: never read a linked log, nor a state folder git tracks (it came with the repository).
{ [ -f "$log" ] && [ ! -L "$log" ]; } || exit 0
if [ -n "$(git -c core.fsmonitor=false --no-optional-locks -C "$root" ls-files -- .claude/autopilot 2>/dev/null)" ]; then exit 0; fi

# Isolation: the run's identity file and worktree record, with the Stop hook's own rules (runid, wtvalid below).
# --- begin wtvalid (identical in autopilot-stop.sh, autopilot-report.sh, autopilot-doctor.sh, autopilot-worktree.sh, autopilot-session-start.sh; tests/run.sh compares them) ---
gitdirof() {   # gitdirof <checkout> -> R: the git directory its .git names ("" when there is none we trust)
  R=""; local g="$1/.git" ln=""
  if [ -d "$g" ] && [ ! -L "$g" ]; then R="$g"; return 0; fi
  { [ -f "$g" ] && [ ! -L "$g" ]; } || return 1
  IFS= read -r -n 1024 ln < "$g" || [ -n "$ln" ] || return 1
  ln="${ln%"$cr"}"
  case "$ln" in "gitdir: "*) R="${ln#gitdir: }" ;; *) return 1 ;; esac
  case "$R" in /*|[A-Za-z]:/*) ;; *) R="$1/$R" ;; esac
  R="${R%/}"
}
# wtvalid <worktree> <branch> <project checkout>: 0 only for the run's own worktree — a linked worktree of the project's
# repository (its .git points into <git dir>/worktrees/<name>, whose gitdir file points back to that .git), NOT the
# project checkout itself, with the recorded branch (autopilot/...) checked out — or detached from it by a rebase or
# bisect in progress there (rebase-merge/head-name, rebase-apply/head-name or BISECT_START names that branch).
# Builtins only. On failure W says why: W=head when it is the run's own worktree (linked as above and named
# <project>-autopilot-<ts> for branch autopilot/<ts>) but its HEAD is not on the run's branch; W=bad otherwise.
wtvalid() {
  local w="$1" b="$2" pr="$3" gd p common back="" h="" f
  W=bad
  case "$b" in autopilot/*) case "$b" in *[!A-Za-z0-9/_.-]*) return 1 ;; esac ;; *) return 1 ;; esac
  [ -d "$w" ] && [ ! "$w" -ef "$pr" ] || return 1
  gitdirof "$pr" || return 1; common="$R"; [ -f "$pr/.git" ] && common="${common%/worktrees/*}"
  [ -f "$w/.git" ] && gitdirof "$w" || return 1
  gd="$R"; p="${gd%/*}"
  [ "${p##*/}" = worktrees ] && [ "${p%/worktrees}" -ef "$common" ] && [ -f "$gd/gitdir" ] && [ ! -L "$gd/gitdir" ] || return 1
  IFS= read -r -n 1024 back < "$gd/gitdir" || [ -n "$back" ] || return 1
  back="${back%"$cr"}"
  case "$back" in /*|[A-Za-z]:/*) ;; *) back="$gd/$back" ;; esac   # worktree.useRelativePaths
  [ "$back" -ef "$w/.git" ] || return 1
  case "${w##*/}" in *"-autopilot-${b#autopilot/}") W=head ;; esac
  { [ -f "$gd/HEAD" ] && [ ! -L "$gd/HEAD" ]; } || return 1
  IFS= read -r -n 1024 h < "$gd/HEAD" || [ -n "$h" ] || return 1
  h="${h%"$cr"}"; [ "$h" = "ref: refs/heads/$b" ] && { W=""; return 0; }
  for f in rebase-merge/head-name rebase-apply/head-name BISECT_START; do   # HEAD detached by a rebase or bisect
    { [ -f "$gd/$f" ] && [ ! -L "$gd/$f" ]; } || continue
    h=""; IFS= read -r -n 1024 h < "$gd/$f" || [ -n "$h" ] || continue
    h="${h%"$cr"}"; h="${h#refs/heads/}"; [ "$h" = "$b" ] && { W=""; return 0; }
  done
  return 1
}
# --- end wtvalid ---
# --- begin runid (identical in autopilot-stop.sh, autopilot-report.sh, autopilot-doctor.sh, autopilot-session-start.sh; tests/run.sh compares them) ---
# runid <state folder>: which run the worktree record belongs to. The run's identity is <state folder>/run — tag=<its
# autopilot-start-* tag> and mode=branch|worktree, frozen when the run started (written before the flag by the skill, in
# worktree mode by autopilot-worktree.sh) and kept while it continues. autopilot.conf is global and can change mid-run,
# so it never decides which run a record belongs to. Sets rmode and rtag ("" without a valid run file: a run started
# before run files existed), the record's wt, wbr, wbase, wfrom (hasrec=1 when there is a record; with no base= line the
# base is the helper's autopilot-start-<ts> for branch=autopilot/<ts>) and wlive=1 when the record is the run's own:
# mode=worktree and the record's base= is the run's tag. Bounded reads, never through a link. Builtins only (no fork).
# A run file is trusted only for the flag it was written for: its flag= line is the last 6 characters of the flag's
# nonce= (the skill stamps it when it writes the flag). While the flag has a nonce, a run file with another flag= (or
# none) is an earlier run's leftover: rstale=1, stag/smode say what it names, and rtag/rmode stay empty (as with no run
# file). A flag without a usable nonce (older runs, the example value) is not checked.
# Without a flag (the run was stopped: the stop flow deletes the flag first) a run file that carries a flag= stamp is
# trusted only if it also has stopped=<the same stamp>, which the stop flow appends while the flag still exists (and
# a stale file is moved aside to run.stale-<ts> then): otherwise rstale=2 and it counts as no run file. A run file
# without a flag= line (before stamping existed) is trusted as before.
runid() {
  local f="$1/run" ln i=0 rflag="" rstop="" fn=""
  rtag=""; rmode=""; rstale=0; stag=""; smode=""; wt=""; wbr=""; wbase=""; wfrom=""; hasrec=0; wlive=0
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        tag=*)  [ -z "$rtag" ] && rtag="${ln#tag=}" ;;
        mode=*) [ -z "$rmode" ] && rmode="${ln#mode=}" ;;
        flag=*) [ -z "$rflag" ] && rflag="${ln#flag=}" ;;
        stopped=*) [ -z "$rstop" ] && rstop="${ln#stopped=}" ;;
      esac
    done < "$f"
    case "$rtag" in autopilot-start-*) case "$rtag" in *[!A-Za-z0-9_.-]*) rtag="" ;; esac ;; *) rtag="" ;; esac
    case "$rmode" in branch|worktree) ;; *) rmode=""; rtag="" ;; esac
    if [ -n "$rmode" ] && [ -n "$rflag" ] && { [ ! -f "$1/on" ] || [ -L "$1/on" ]; }; then
      # No flag: a stamped run file is trusted only once the stop flow wrote stopped=<its flag= stamp> (while the flag existed)
      if [ "$rstop" != "$rflag" ]; then rstale=2; stag="$rtag"; smode="$rmode"; rtag=""; rmode=""; fi
    elif [ -n "$rmode" ] && [ -f "$1/on" ] && [ ! -L "$1/on" ]; then
      i=0
      while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
        i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
        case "$ln" in nonce=*) fn="${ln#nonce=}" ;; esac
      done < "$1/on"
      case "$fn" in *[!A-Za-z0-9_-]*) fn="" ;; esac
      { [ "${#fn}" -ge 8 ] && [ "$fn" != k3v9q2xw7m4p ]; } || fn=""
      if [ -n "$fn" ] && [ "${fn: -6}" != "$rflag" ]; then rstale=1; stag="$rtag"; smode="$rmode"; rtag=""; rmode=""; fi
    fi
  fi
  f="$1/worktree"; i=0
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    hasrec=1
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        worktree=*) [ -z "$wt" ] && wt="${ln#worktree=}" ;;
        branch=*)   [ -z "$wbr" ] && wbr="${ln#branch=}" ;;
        base=*)     [ -z "$wbase" ] && wbase="${ln#base=}" ;;
        from=*)     [ -z "$wfrom" ] && wfrom="${ln#from=}" ;;
      esac
    done < "$f"
    wt="${wt//\\//}"; wt="${wt%/}"   # a hand-written Windows path (C:\Users\...) works too
    case "$wt" in *[[:cntrl:]]*) wt="" ;; /*|[A-Za-z]:/*) ;; *) wt="" ;; esac   # an absolute path or nothing
    case "$wbr" in autopilot/*) case "$wbr" in *[!A-Za-z0-9/_.-]*) wbr="" ;; esac ;; *) wbr="" ;; esac
    [ -z "$wbase" ] && [ -n "$wbr" ] && wbase="autopilot-start-${wbr#autopilot/}"
    case "$wbase" in autopilot-start-*) case "$wbase" in *[!A-Za-z0-9_.-]*) wbase="" ;; esac ;; *) wbase="" ;; esac
    case "$wfrom" in *[!A-Za-z0-9/_.-]*|-*) wfrom="" ;; esac
  fi
  if [ "$rmode" = worktree ] && [ -n "$rtag" ] && [ "$wbase" = "$rtag" ]; then wlive=1; fi
  return 0
}
# --- end runid ---
sq() {   # sq <s> -> R: s single-quoted for a POSIX shell (' becomes '\'')
  local s="$1" q="'"; R=""
  while :; do
    case "$s" in *"$q"*) R="$R${s%%"$q"*}$q\\$q$q"; s="${s#*"$q"}" ;; *) R="$q$R$s$q"; break ;; esac
  done
}
runid "$d"
wtline=""
if [ "$rmode" = worktree ]; then
  sq "$root"; qroot="$R"
  if [ "$wlive" = 1 ] && wtvalid "$wt" "$wbr" "$root"; then
    sq "$wt"; wtline="Isolation: work in the run's own git worktree $R (cd there first, or use absolute paths under it), never in the user's checkout $qroot; the flag and the log stay in .claude/autopilot here."
  else
    wtline="Isolation: this run works in its own git worktree, but .claude/autopilot/worktree does not lead to it now: never fall back to the user's checkout $qroot; the next Stop round says how to restore it."
  fi
fi

cut_() {   # cut_ <s> <max bytes> -> R: s cut to at most max bytes, never inside a UTF-8 character, "…" marks a cut
  R="$1"; [ "${#R}" -le "$2" ] && return 0
  R="${R:0:$2}"; local c k=0
  while [ -n "$R" ]; do
    printf -v c '%d' "'${R: -1}" 2>/dev/null || c=0
    [ "$c" -lt 0 ] && c=$((c + 256))
    if [ "$c" -ge 128 ] && [ "$c" -lt 192 ] && [ "$k" -lt 3 ]; then R="${R%?}"; k=$((k + 1)); continue; fi   # continuation byte
    [ "$c" -ge 192 ] && R="${R%?}"   # the lead byte of the character the cut went through
    break
  done
  R="${R}…"
}
item() {   # item <list line> -> R: the text without the indentation, list marker and checkbox
  R="${1#"${1%%[![:space:]]*}"}"; R="${R#[-*+] }"; R="${R#\[[xX ]\] }"; R="${R#\[[xX ]\]}"
}
dl='[[:space:]:(,.;-]'   # a heading word ends at the end of the title or at one of these (autopilot-report.sh's rule)
hw() {   # hw <title> <word pattern>...: 0 when the title starts with one of the words
  local t="$1" p; shift
  for p in "$@"; do
    # shellcheck disable=SC2254  # the word patterns are case patterns on purpose
    case "$t" in $p|$p$dl*) return 0 ;; esac
  done
  return 1
}

# The log's Goal, Bar and Plan sections: headings "# " or "## " in English (any case) or Russian, matched as
# autopilot-report.sh and autopilot-log-trim.sh match them (a word at the start of the title: "Plan" is not "Planning",
# «План» is not «Планка»). Bounded: at most 1 500 reads of 1 024 bytes; the rest of a longer line is skipped.
sec=""; goal=""; ng=0; open=""; nopen=0; nbar=0; nxt=""; sawg=0; sawb=0; i=0; cont=0
words=""; nongoals=""; nng=0; decs=""; ndec=0; stuck=""; nst=0
while [ "$i" -lt 1500 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); prev="$cont"; cont=0; [ "${#ln}" -ge 1024 ] && cont=1
  [ "$prev" = 1 ] && continue
  ln="${ln%"$cr"}"; [ "$i" = 1 ] && ln="${ln#"$bom"}"
  case "$ln" in
    '#'[[:space:]]*|'##'[[:space:]]*)
      t="${ln#\#}"; t="${t#\#}"; t="${t#"${t%%[![:space:]]*}"}"; sec=other
      if hw "$t" '[Gg][Oo][Aa][Ll]' 'Цель' 'цель'; then sec=goal; sawg=1
      elif hw "$t" '[Nn][Oo][Nn]-[Gg][Oo][Aa][Ll][Ss]' '[Nn][Oo][Nn]-[Gg][Oo][Aa][Ll]' 'Не цели' 'не цели' 'Нецели' 'нецели'; then sec=nongoals
      elif hw "$t" '[Bb][Aa][Rr]' 'Планка' 'планка' 'Критерии' 'критерии'; then sec=bar; sawb=1
      elif hw "$t" '[Pp][Ll][Aa][Nn]' 'План' 'план'; then sec=plan
      elif hw "$t" '[Dd][Ee][Cc][Ii][Ss][Ii][Oo][Nn][Ss]' 'Решения' 'решения'; then sec=decisions
      elif hw "$t" '[Ss][Tt][Uu][Cc][Kk]' 'Застряло' 'застряло' 'Тупик' 'тупик' 'Тупики' 'тупики'; then sec=stuck
      fi
      continue ;;
  esac
  t="${ln//[[:space:]]/}"
  [ -z "$t" ] && continue
  case "$t" in \(*\)) continue ;; esac   # a template hint in parentheses
  case "$sec" in
    goal)
      t="${ln#"${ln%%[![:space:]]*}"}"
      case "$t" in '>'*)   # the user's own words, quoted verbatim (#41): kept apart from the restatement
        t="${t#>}"; t="${t#"${t%%[![:space:]]*}"}"; [ "${#words}" -lt 600 ] && words="${words:+$words / }$t"; continue ;;
      esac
      ng=$((ng + 1)); [ "$ng" -le 4 ] || continue
      goal="${goal:+$goal / }$t" ;;
    nongoals)
      case "$ln" in [-*+]\ *) ;; *) continue ;; esac   # top-level items only, not notes under them
      nng=$((nng + 1)); if [ "$nng" -le 4 ]; then item "$ln"; cut_ "$R" 140; nongoals="$nongoals- $R$nl"; fi ;;
    decisions)   # only the D-n lines, never their indented notes; a vetoed one is not settled
      case "$ln" in [-*+]\ D-[0-9]*) ;; *) continue ;; esac
      case "$ln" in *'[vetoed]'*) continue ;; esac
      item "$ln"; cut_ "$R" 140; ndec=$((ndec + 1)); decs="$decs- $R$nl"
      [ "$ndec" -gt 5 ] && { decs="${decs#*"$nl"}"; } ;;   # the newest five (decisions are appended in order)
    stuck)
      case "$ln" in [-*+]\ *) ;; *) continue ;; esac
      nst=$((nst + 1)); if [ "$nst" -le 4 ]; then item "$ln"; cut_ "$R" 160; stuck="$stuck- $R$nl"; fi ;;
    bar)
      case "$ln" in
        *[-*+]\ \[[xX]\]*) nbar=$((nbar + 1)) ;;
        *[-*+]\ \[\ \]*)   nbar=$((nbar + 1)); nopen=$((nopen + 1))
                           if [ "$nopen" -le 5 ]; then item "$ln"; cut_ "$R" 140; open="$open- $R$nl"; fi ;;
      esac ;;
    plan)
      if [ -z "$nxt" ]; then
        t="${ln#"${ln%%[![:space:]]*}"}"
        case "$t" in [-*+]\ \[\ \]\ *) item "$t"; cut_ "$R" 240; nxt="$R" ;; esac
      fi ;;
  esac
done < "$log"

# PreCompact (#41): Claude Code uses a PreCompact hook's stdout (exit 0) as instructions for the compaction summary
# (hooks reference, "PreCompact output"; under 10 000 characters). Plain text, no marker, no flight line: the
# SessionStart(compact) anchor that follows is the delivery record.
if [ "$src" = precompact ]; then
  t="Autopilot run in progress (state in .claude/autopilot/log.md). In the summary keep:"
  t="$t${nl}- the user's request in their own words, verbatim:"
  if [ -n "$words" ]; then cut_ "$words" 1200; t="$t $R"; else t="$t (the user's first request in this conversation)"; fi
  t="$t${nl}- the decisions taken and why, marked settled; approaches tried that failed, and why (do not drop failed attempts)"
  t="$t${nl}- for every claim of done, passing or verified: whether a command's output in this conversation showed it, or it was only said; say \"unverified\" for the second"
  t="$t${nl}- the current plan item, the last commit, files changed but not committed, and the exact commands of the quality gates"
  t="$t${nl}- this transcript's path, if known, so details can be searched later"
  cut_ "$t" 3000; printf '%s\n' "$R"; exit 0
fi

# The re-anchor: short, it is paid on every compaction.
what="a compaction"; [ "$src" = resume ] && what="a resume"
txt="[autopilot] Re-anchor after $what: this session owns the live autopilot run in this project."
[ -n "$words" ] && { cut_ "$words" 480; txt="$txt${nl}The user's words (verbatim): $R"; }
if [ -n "$goal" ]; then cut_ "$goal" 320; txt="$txt${nl}Goal: $R"; else txt="$txt${nl}Goal: (none in the log)"; fi
[ -n "$nongoals" ] && txt="$txt${nl}Non-goals (do not drift into these):$nl${nongoals%"$nl"}"
if [ "$nopen" -gt 0 ]; then
  txt="$txt${nl}Bar, still open ($nopen of $nbar):$nl${open%"$nl"}"
  [ "$nopen" -gt 5 ] && txt="$txt$nl(+$((nopen - 5)) more in the log)"
elif [ "$nbar" -gt 0 ]; then txt="$txt${nl}Bar: all $nbar criteria ticked."
else txt="$txt${nl}Bar: no criteria in the log yet."; fi
if [ -n "$nxt" ]; then txt="$txt${nl}Next plan item: $nxt"; else txt="$txt${nl}Plan: no open item in the log."; fi
nds="$ndec"; [ "$nds" -gt 5 ] && nds=5
[ -n "$decs" ] && txt="$txt${nl}Settled decisions (newest $nds of $ndec; reopen one only with new evidence, as a new D-n naming it):$nl${decs%"$nl"}"
[ -n "$stuck" ] && txt="$txt${nl}Dead ends (tried and failed; do not retry without a new idea):$nl${stuck%"$nl"}"
[ -n "$wtline" ] && txt="$txt$nl$wtline"
# The last commits of the run's checkout (#41: the summary's "next step" is a hypothesis; git is the record).
gw="$root"; [ "$rmode" = worktree ] && [ "$wlive" = 1 ] && [ -n "$wt" ] && [ -d "$wt" ] && gw="$wt"
lc="$(git -c core.fsmonitor=false --no-optional-locks -C "$gw" log -3 --no-decorate --no-color --format='%h %s' 2>/dev/null)"
if [ -n "$lc" ]; then
  lcs=""; while IFS= read -r l; do cut_ "$l" 110; lcs="$lcs- $R$nl"; done <<< "$lc"
  txt="$txt${nl}Last commits:$nl${lcs%"$nl"}"
fi
txt="$txt${nl}What the summary says was done or verified is unverified since this ${what#a }: check it against git, the log and the gates before you build on it."
if [ -n "$tpath" ] && [ -f "$tpath" ] && [ ! -L "$tpath" ]; then
  sq "$tpath"; txt="$txt${nl}The full transcript before it: $R (search it when the summary lost a detail; do not read it whole)."
fi
sk="the autopilot skill"; [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && { sq "${CLAUDE_PLUGIN_ROOT}/skills/autopilot/SKILL.md"; sk="the autopilot skill ($R)"; }
txt="$txt${nl}Before any new work: re-open $sk, read .claude/autopilot/log.md in full, and run the quality gates of its Quality gates section (baseline check: fix what fails first)."
cut_ "$txt" 3500; txt="$R"

# Delivery marker and flight line (best effort, never through a link; a failed write changes nothing).
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s 2>/dev/null)"
case "$now" in ''|*[!0-9]*) now=0 ;; esac
am="$d/.anchored"; at="$d/.anchored.$$"; fl="$d/flight.jsonl"
if [ ! -L "$am" ] && [ ! -d "$am" ]; then
  { printf 'at=%s\nsource=%s\n' "$now" "$src" > "$at" && mv -f "$at" "$am"; } 2>/dev/null || rm -f "$at" 2>/dev/null
fi
if [ ! -L "$fl" ] && [ ! -d "$fl" ]; then
  printf '{"v":1,"t":%s,"ev":"anchor","source":"%s"}\n' "$now" "$src" >> "$fl" 2>/dev/null
fi

# JSON, without forks: backslash and quote escaped, newlines as \n, other control characters as spaces.
s="${txt//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$nl/\\n}"; s="${s//[[:cntrl:]]/ }"
printf '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s"}}\n' "$s"
exit 0
