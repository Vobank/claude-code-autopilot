#!/usr/bin/env bash
# claude-code-autopilot — oscillation detector: finds code that keeps flipping across the run's commits.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  autopilot-churn.sh [--repo DIR] [--tag TAG] [--min N] [--top N] [--max-commits N] [--max-bytes N]
#   --repo         the checkout to analyse (default: the current directory)
#   --tag          the run's start tag (default: the newest autopilot-start-* tag)
#   --min          a region counts as oscillating when this many different commits rewrote it (default 3)
#   --top          how many regions to print (default 3)
#   --max-commits  newest-bounded look-back, commits since the tag (default 300)
#   --max-bytes    cap on the diff text that is parsed (default 4000000)
# Output: one line per oscillating region, worst first, tab-separated: rewrites, flips, file, first line, last line.
#         "rewrites" = distinct commits that replaced existing lines of this region; "flips" = how many of those
#         put back text the region already had (an A->B->A pattern). No output = no oscillation (or nothing to
#         analyse: no tag, no repository, git failure). Always exits 0.
# Method: `git log -p --unified=0` since the tag, parsed by awk. For every file the hunks keep a list of regions
#         (line ranges); each commit's hunk that removes lines is matched to a region by line-range overlap (the
#         ranges are shifted as later commits insert or delete lines above them) and bumps its counter once per
#         commit. Pure additions never count, so appending code, and one big refactor (a single commit), are not
#         churn. A region is reported only with at least one real flip (flips >= 1): repeated forward edits of
#         one line (ver 2->3->4, status lines, checklists) are not oscillation. Lock files, dist/ build/ *.min.*
#         CHANGELOG* and .claude/autopilot/* are ignored. Read-only; never touches the network or writes anything.
set -u
repo="."; tag=""; min=3; top=3; maxc=300; maxb=4000000
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo="${2:-.}"; shift ;;
    --tag) tag="${2:-}"; shift ;;
    --min) min="${2:-3}"; shift ;;
    --top) top="${2:-3}"; shift ;;
    --max-commits) maxc="${2:-300}"; shift ;;
    --max-bytes) maxb="${2:-4000000}"; shift ;;
  esac
  shift
done
for v in min top maxc maxb; do case "${!v}" in ''|*[!0-9]*) exit 0 ;; esac; done
git_() { git -c core.fsmonitor=false -c core.quotepath=off -C "$repo" "$@"; }
git_ rev-parse --git-dir >/dev/null 2>&1 || exit 0
if [ -z "$tag" ]; then
  tag="$(git_ for-each-ref --sort=-creatordate --count=1 --format='%(refname:short)' 'refs/tags/autopilot-start-*' 2>/dev/null)"
fi
[ -n "$tag" ] || exit 0
git_ rev-parse -q --verify "refs/tags/$tag^{commit}" >/dev/null 2>&1 || exit 0

# Newest-first output is cut at maxb (so the NEWEST commits survive), then the commit blocks are put back in
# chronological order; a block cut in the middle (the oldest one) is dropped.
git_ log --no-merges --no-renames --no-color -p --unified=0 --max-count="$maxc" \
    --format='#C# %H' "$tag..HEAD" -- . ':(exclude).claude/autopilot' ':(exclude)*.lock' ':(exclude)*package-lock.json' 2>/dev/null \
  | head -c "$maxb" \
  | awk -v maxb="$maxb" '
/^#C# / { n++ }
{ blk[n] = blk[n] $0 "\n"; tot += length($0) + 1 }
END { last = (tot >= maxb - 1) ? 2 : 1; for (i = n; i >= last; i--) printf "%s", blk[i] }' \
  | awk -v min="$min" '
function skippath(f) {
  if (f ~ /(^|\/)(package-lock\.json|yarn\.lock|pnpm-lock\.yaml|go\.sum|Cargo\.lock|poetry\.lock)$/) return 1
  if (f ~ /\.lock$/ || f ~ /\.min\./) return 1
  if (f ~ /(^|\/)(dist|build)\// || f ~ /(^|\/)\.claude\/autopilot\//) return 1
  if (f ~ /(^|\/)CHANGELOG[^\/]*$/) return 1
  return 0
}
function unq(f) {                       # git quotes odd names: "b/a\"b" -> a"b
  if (substr(f, 1, 1) == "\"") {
    f = substr(f, 2, length(f) - 2)
    gsub(/\\"/, "\001", f); gsub(/\\\\/, "\\", f); gsub(/\001/, "\"", f)
    gsub(/\\t/, " ", f)
  }
  return f
}
function norm(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
function flush(   k, i) {
  if (file != "" && !skipfile) for (k = hn; k >= 1; k--) proc(file, hA[k], hB[k], hD[k], hAdd[k], hRm[k])
  hn = 0
}
function proc(f, a, b, d, addt, rmt,   i, lo, hi, m, delta, ns, ne, oe) {
  delta = d - b
  if (b == 0) {                         # pure insertion after line a: only shifts regions
    for (i = 1; i <= nc[f]; i++) {
      if (dead[f, i]) continue
      if (cs[f, i] > a) { cs[f, i] += delta; ce[f, i] += delta }
      else if (ce[f, i] > a) ce[f, i] += delta
    }
    return
  }
  lo = a; hi = a + b - 1; m = 0
  for (i = 1; i <= nc[f]; i++) {
    if (dead[f, i]) continue
    if (cs[f, i] <= hi + 1 && ce[f, i] >= lo - 1) {
      if (m == 0) m = i
      else {                            # two regions bridged by this hunk: merge
        if (cs[f, i] < cs[f, m]) cs[f, m] = cs[f, i]
        if (ce[f, i] > ce[f, m]) ce[f, m] = ce[f, i]
        if (cc[f, i] > cc[f, m]) cc[f, m] = cc[f, i]
        cf[f, m] += cf[f, i]
        if (length(cr[f, m]) < 3000) cr[f, m] = cr[f, m] cr[f, i]
        dead[f, i] = 1
      }
    } else if (cs[f, i] > hi) { cs[f, i] += delta; ce[f, i] += delta }
  }
  if (m == 0) {
    if (nc[f] >= 400) return            # bounded memory
    m = ++nc[f]
    cs[f, m] = lo; ce[f, m] = lo + (d > 0 ? d : 1) - 1; cc[f, m] = 1; cf[f, m] = 0
    cr[f, m] = "," rmt ","; cl[f, m] = commit
    return
  }
  ns = cs[f, m] < lo ? cs[f, m] : lo
  oe = ce[f, m]; if (oe > hi) oe += delta
  ne = lo + (d > 0 ? d : 1) - 1; if (oe > ne) ne = oe
  cs[f, m] = ns; ce[f, m] = ne
  if (cl[f, m] != commit) {
    cc[f, m]++
    if (d > 0 && index(cr[f, m], "," addt ",") > 0) cf[f, m]++
  }
  cl[f, m] = commit
  if (length(cr[f, m]) < 3000) cr[f, m] = cr[f, m] rmt ","
}
/^#C# / { flush(); file = ""; commit = $2; inh = 0; next }
/^diff --git / { flush(); file = ""; skipfile = 0; inh = 1; next }
inh && /^--- / { if ($0 ~ /^--- \/dev\/null/) skipfile = 1; next }
inh && /^\+\+\+ / {
  if ($0 ~ /^\+\+\+ \/dev\/null/) skipfile = 1
  else {
    file = substr($0, 5)
    if (substr(file, 1, 1) == "\"") file = unq(file)
    file = substr(file, 3)
    if (skippath(file)) skipfile = 1
  }
  next
}
inh && /^Binary files / { skipfile = 1; next }
/^@@ / {
  inh = 0
  if (file == "") next
  h = $0; sub(/^@@ -/, "", h); split(h, p, " ")
  split(p[1], o, ","); split(substr(p[2], 2), q, ",")
  a = o[1] + 0; b = (o[2] == "" ? 1 : o[2] + 0); d = (q[2] == "" ? 1 : q[2] + 0)
  hn++; hA[hn] = a; hB[hn] = b; hD[hn] = d; hAdd[hn] = ""; hRm[hn] = ""
  next
}
!inh && hn > 0 && /^\+/ { if (length(hAdd[hn]) < 400) hAdd[hn] = hAdd[hn] norm(substr($0, 2)) "|"; next }
!inh && hn > 0 && /^-/  { if (length(hRm[hn]) < 400) hRm[hn] = hRm[hn] norm(substr($0, 2)) "|"; next }
END {
  flush()
  for (key in cc) {
    split(key, kk, SUBSEP); f = kk[1]; i = kk[2]
    if (dead[f, i] || cc[key] < min || cf[key] < 1) continue
    printf "%d\t%d\t%s\t%d\t%d\n", cc[key], cf[key], f, cs[key], ce[key]
  }
}' \
  | sort -t "$(printf '\t')" -k1,1nr -k2,2nr -k3,3 -k4,4n 2>/dev/null | head -n "$top"
exit 0
