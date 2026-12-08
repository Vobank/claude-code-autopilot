# How this was built

[English](how-it-was-built.md) | [Русский](how-it-was-built.ru.md)

*Vobank, November 2026*

## What this is, and why

The Vobank family is five Claude Code plugins from one marketplace. `autopilot` makes Claude Code work on a project
for hours: it writes down what "finished" means, designs before it codes, builds in verified slices, hands the
result to strict reviewer agents and keeps going until I say stop. `autopilot-panel` shows the run in a pane next to
the chat, and `autopilot-remote` is a small local server with a phone app for watching it and sending instructions.
`fresh-web` is an MCP server for keyless web search, page reading and cited research. `arms` gives Claude
screenshots, mouse and keyboard, by default in a disposable "world" instead of my real desktop. I wanted to give
Claude Code a project in the evening and find engineered work in the morning, not a "Done!" after twenty minutes;
the other four plugins grew out of what autopilot kept missing.

## Who did the work

This was a two-sided job. Most of the code, the tests and the reviews came from Claude Code agents in the
autopilot loop: Opus for design and strict reviews, Sonnet for most implementation and fixes, Haiku for mechanical
work. My side was everything around that: I set the goals and the requirements (a phone app installed from GitHub
rather than a store, twelve languages, a one-command installer, a benchmark that measures the plugin instead of
praising it), made the product calls on what went in and what stayed out, enabled Windows Sandbox on my machine
and tried the tools there, wrote the rules for how much of my subscription a run may use, read the reviews and
sent work back when it was wrong. Some of the bugs in the "problems" section below are ones I hit myself while
using the plugins, such as the autopilot hook grabbing my other Claude sessions. I also wrote a piece of the
installer myself: `install/install.cmd`, the Windows launcher you can double-click. It runs the PowerShell
installer from its own folder, passes options through, turns each exit code into a plain sentence and keeps the
window open so you can read the result. I also added Ukrainian to the installer: all 86 messages in both the
bash and the PowerShell version, plus picking it automatically on a Ukrainian system, and translated the
installer's README. The double-click uninstaller `install/uninstall.cmd` is mine too; it deliberately refuses
`--purge`, so a double-click can never delete a plugin's saved data. The family is a toolkit for exactly this way of working, so building it this way
was the most honest test I could give it.

The work started on 21 November 2026. autopilot already existed as a small 1.0 skill with 35 tests; it went under
git that afternoon (first commit at 17:12), fresh-web followed at 22:16 and claude-arms at 22:57. In under a week
the three repositories collected 207, 185 and 133 commits. The integrated snapshot of all autopilot branches passes
2071 checks, fresh-web has 560 tests and arms about 700.

## Architecture

```
  phone app --HMAC--> autopilot-remote ---+
  autopilot-panel ------------------------+--> project/.claude/autopilot/
                                          |      on (owner session, nonce), run, log.md
  +---------------- Claude Code session --|----------------------------------------+
  |  autopilot skill (method)       Stop hook: owner? inbox, deadline, limits,     |
  |  subagents: architect,          progress -> "continue" or switch off           |
  |  reviewer, scout, saboteur                                                     |
  |  MCP fresh-web                         MCP arms                                |
  +----|-----------------------------------|---------------------------------------+
       |                                   |
   search: DDG, Bing, news, HN, Wikipedia  world: Windows Sandbox + guest agent
     (per-engine circuit breaker)              or Linux container (Xvfb + X11 guest)
   read: SSRF guard, robots.txt,           host desktop: off by default,
     HTML/feeds/PDF -> Markdown              real-mouse consent window
   research: parallel reads, cited passages
```

The plugins do not depend on each other. They meet in one Claude Code session, where the autopilot skill tells the
model to use fresh-web for current docs and arms to click through a UI it has built.

autopilot is mostly text and bash. The Stop hook runs whenever Claude tries to end its turn and either sends it back
to the log or switches the run off (deadline, limits, three stops in a row without progress). The panel and the phone server
only read the state folder and write back a stop request.

fresh-web and arms are stdio MCP servers in pure Python standard library. fresh-web fetches everything through an
SSRF guard (private addresses blocked, every redirect checked before it is followed) and marks whatever a page
controls as untrusted; `web_research` returns verbatim passages with `[n]` citations and no second model in between.
arms talks to its worlds over one token-authenticated HTTP protocol (the Linux guest has its own X11 client). My
real desktop takes two environment variables and then a click of a real mouse on Allow in a
window that ignores the keyboard and injected clicks.

A few choices shaped everything:

- Standard library only. The hook needs bash and coreutils, the servers Python 3.9+. Nothing to install means
  nothing to pin.
- Fail closed where it matters. An unknown window on the host is refused; an unparsable line in the limit schedule
  switches autopilot off and names the line; packages from private indexes are never sent to OSV. The Stop hook is
  the deliberate exception: it always exits 0, because a crashing hook releases sessions at random, and it says in
  its reason when limit data is bad.
- Worlds instead of host heuristics, for reasons explained below.
- Review until it converges: two strict reviews in a row with nothing but nits. Later a saboteur agent started
  planting one or two bugs in a scratch copy, and a nits-only round counts only if the reviewer found them.

## How I worked

Every piece went through the same loop: plan, micro-design, build, real verification, strict review, fix, repeat.
Real verification meant running the thing (fresh-web on the live internet, arms in a real Windows Sandbox and a real
Docker container), and most bugs below were found that way.

Reviewers were separate read-only agents, usually Opus, briefed to break things and grade findings from HIGH to NIT.
Fixes went to Sonnet, chores to Haiku, and each new round got a fresh reviewer. A test count reported by an agent was not believed
until the main session reran the full suite itself, one run at a time: two full runs in parallel on the same machine
corrupted each other and reported failures that did not exist.

When fresh-web's relevance numbers began to look too good, an agent with no access to the code wrote a question set
(80 questions in 12 languages, later 48 more in 8). It lives outside the repository and is only used for final
measurement.

By the end of the week six autopilot branches had converged without being merged. A script now clones `main` into a
temporary folder, applies every branch with `git apply --3way`, resolves the known conflicts and stops on anything
else; then the full suite runs. The first snapshot failed 2 of 2010 checks (the copy of the hook embedded in the
skill was stale after the merge, so a build step went into the script). The next passed all 2071.

On a subscription the scarce resource is quota. The hook reads the 5-hour and weekly usage and pauses or stops at a
threshold; a daily budget keeps one day from eating the week. My own rules lived in my older hook first and were
ported into the plugin with about 85 of their scenarios as tests. Once, with quota about to expire anyway, 20 agents
worked at once on 16 idea branches, each in its own worktree.

## Problems I ran into

### The PC that kept switching off

On the first evening my PC shut down three times. The arms sandbox guest legitimately powers its own OS off when a
world is stopped (`shutdown /s /t 0`), and the tests had started that guest on the real host. Now it shuts down only
if both `USERNAME` and its process token's account are `WDAGUtilityAccount`, which only Windows Sandbox uses, never
with the fake test backend, and `--allow-os-shutdown` refuses to combine with `--fake`. A test of a destructive path
must be unable to reach the real one by construction, not by care.

### Heuristic arms races

The same pattern twice: a reviewer found a hole, it got patched, and the next reviewer found another one beside it.

- arms host guards. Reviews 4 to 8 each found a new route through the Windows UI around a string denylist that also
  flagged ordinary prose and took 12-17 seconds on 20,000 characters. It was replaced by a boundary drawn by window:
  on the host, typing into shells, terminals and the Run box is refused unless `ARMS_ALLOW_HOST_SHELL=1`. Host guards
  now officially stop accidents, not a determined adversary; isolation is the world's job.
- The taint guard, which asks before risky commands once the session has read web content. Four rounds kept finding
  ways to pipe a download into a shell the denylist did not know: quotes, `$SHELL`, `env FOO=1 bash`, `sudo -u`,
  `wsl`, a newline after the pipe. It became an allowlist: after a download only passive consumers like `grep` and
  `jq` pass, anything else asks, and input over 8 KB (1.5 KB under bash 3.2) fails closed.

autopilot had its own version: a guess from git tags about which run a worktree belonged to lost four reviews in a row
and was replaced by an explicit run identity file. When a third review finds a hole in the same heuristic, I now
remove the heuristic.

### Relevance rules that fitted the test

fresh-web drops off-topic pages with lexical rules. Rules tuned on a held-out set looked excellent there; on 60
fresh probes the new code did worse than the old, 38 right against 42. The katakana rule went round in circles for
three reviews, and one version found イタリア (Italy) inside 書いた本 ("a book I wrote"). The blind set and an
ablation of every rule removed seven rules and showed the real gain: precision 64.6 to 67.7%, recall 56.1 to 58.8%.
Lexical tuning is frozen, and the README says to treat passages as candidates.

### DuckDuckGo

A review with about 45 live calls found that keyless DuckDuckGo starts serving bot challenges after roughly fifteen
requests. Search quietly fell back to Wikipedia, and the degraded answer was cached as a good one. Each
engine now has a circuit breaker (10 minutes, growing to an hour, visible in `doctor`), Bing's HTML results are a
second engine, and degraded answers are cached for 60 seconds at most. In the live check the breaker tripped on a real captcha and Bing took over.

### A Stop hook holding other sessions

The "autopilot is on" flag lives in the project folder, and the older pre-plugin hook I still ran let every session
in that folder see it. On the first night another session's hook counted its stops as "no progress" and switched the
main run off. Four days later a session where I had asked an unrelated question found itself on autopilot, going in
circles. The fix records the id of the session that enabled the run and silently releases everyone else, which is
how the plugin worked from the start. The unrelated question, for the record, was why Windows Defender had just
found four trojans. They were the taint guard's test fixtures.

### The filter that deleted the page

A filter meant to drop menus from extracted text removed link-index pages entirely: the Python library index went
from 20,615 characters to none, a Wikipedia list of countries from 43,298 to none. Navigation is now judged by link
density in the HTML and only on leaf blocks, a link with a description counts as content, and the filter may take
about a third of a page's text at most and never all of it.

### Windows Sandbox

Inside the sandbox, UI Automation reports process id 0 for every element, so `list_elements` came back empty in
every app until the id was taken from the element's Win32 window. The sandbox client window lingers for about ten
minutes after the VM stops, so `world_start` refused to start a new world; a lone client no longer counts, and a stop
takes 14 seconds. And the 24H2 sandbox has no Notepad, which my own quickstart example had missed; the first run now uses `cmd`.

## What's next

- Arena: three tasks with hidden tests, each run with and without autopilot, at least five runs per variant before
  any number goes into a README, under a hard spending cap. The first Arena runs (01.12, cron and semver, 5 runs per variant,
  [published unedited](https://github.com/Vobank/autopilot-arena)) gave the same hidden-test score with and without
  autopilot at 3–4× the cost on Sonnet and 20–36× on Haiku (on a build whose Stop hook still cut 13 of the 20
  autopilot runs short while they waited for a background reviewer, fixed since); the token-economy rules and Convergence came from that
  ([guide](guide.md#arena-results)). The 0.80 against 0.20 figure is a different, earlier eval
  ([architecture-first](evaluation.md): a weighted grader score: architecture doc, ADR files and exact money arithmetic
  1 point each, the LLM judge 2 — 4 of 5 points against 1 of 5; n=1, without the Stop hook; the ADR grader, which the
  plugin arm failed, was removed later, and no recomputed score is claimed).
- Publishing: signed commits with their real dates and an installer that lets you choose plugins.
- `/vobank:try`: start every MCP server, call every tool once and show green or red with the exact fix, in about
  three minutes.
- Project-aware worlds: `world_start(project=...)` will mount the project read-only into the world and forward one
  dev-server port, so autopilot can look at what it is building. A family-wide review called the current state
  "five strong products, not yet a family"; this is meant to close that gap.
