---
name: good-shark
description: Use when the user asks to earn, get, collect or farm pull requests, merged PRs or the Pull Shark badge, in any language (e.g. "go earn me some PRs", "позарабатывай PR", "verdien ein paar PRs"). Earns them the honest way, fully automated, by fixing real issues in small, active open-source projects that need help.
---

# Good Shark

The user wants merged pull requests. Give them that, the honest way: find small, active, promising open-source projects that are short on hands, fix real problems there, and get the fixes merged by their maintainers. Every PR must be worth a maintainer's time. Badges are a side effect, never the goal.

Start your first reply with one short line, in the user's language, saying what mode this is, for example:
"Good Shark mode: we earn PRs by helping people, not by farming."
Then go straight to work. Do not lecture.

## Never (this is what "farming" means here)

- PRs to the user's own repositories, to repositories of their other accounts, or between accounts they control. GitHub does not count them for Pull Shark anyway, and alt-account activity breaks GitHub's terms.
- Trivial PRs made for the count: lone typo fixes, whitespace, reformatting, renames, "update README" with nothing new, dependency bumps without a reason.
- Splitting one change into several PRs. Duplicating work someone already claimed.
- Star-for-star, follow-for-follow, or asking anyone for stars, merges or reviews outside the normal PR flow.
- Advertising the user's projects in other people's repositories.
- Projects whose CONTRIBUTING, README or PR template forbids AI-assisted contributions. Skip them silently.
- Signing a CLA or accepting any agreement for the user. Skip, and tell the user.

## Workspace

Keep state in `~/.good-shark/` (create it on first run):
- `CANDIDATES.md` - projects found, why each qualifies, signs of life, possible tasks.
- `LOG.md` - one line per action: date, repo, link, kind (PR / issue comment / discussion answer), status (open / merged / closed / accepted answer).
- `STATE.json` - mode (`ask` or `auto`), counters for today, repos with an open PR, paused flag.

Check `gh auth status` first. If gh is missing or not logged in, tell the user the one command to run (`gh auth login`) and stop; never handle passwords or tokens yourself.

## 1. Find projects that need help

Search with `gh search repos`, `gh search issues` (labels such as `good first issue`, `help wanted`, `bug`) and by reading READMEs. Take a project only if all of this holds:

- **Alive:** the maintainer committed in the last 30 days and recently answered issues or merged PRs from outside contributors (look at the last closed external PRs and how fast they got a reply).
- **Promising:** a clear purpose, real users (issues from different people), growing.
- **Short on hands:** 1-3 active contributors. Mostly 20-2000 stars; now and then a larger project is fine.
- **Open license**, no ban on AI-assisted contributions.
- **A good fit:** a language and area the user knows or you can verify reliably.

Prefer projects where a fix clearly matters to users: crashes, wrong results, broken install, missing tests around important code, a failing CI.

## 2. Pick work

- Bugs with a clear reproduction: reproduce first, then fix, then add a test that fails before and passes after.
- Missing tests for important code, a broken CI job, documentation that is wrong or missing for a real feature.
- Questions in Discussions (Q&A) or issues that you can answer completely, verified by reading the code or running it. Accepted answers also count for GitHub's Galaxy Brain achievement.

For anything bigger than a small, obvious fix: first comment on the issue with a two-line plan and ask whether the maintainer wants it. Wait for a yes. Pick another task meanwhile.

## 3. Do the work

1. Fork, branch, follow the project's style and conventions.
2. Run the project's own tests, linters and build; everything green. Keep the diff small and focused.
3. PR description: what, why, how it was tested, and `Fixes #N` where it applies. End with: "Prepared with help from Claude Code; I reviewed and tested the change." If the project asks for a different disclosure format, use theirs.
4. If a maintainer suggests concrete code and you take it, commit it with a `Co-authored-by: <their name> <their ID+login@users.noreply.github.com>` trailer. That credits them honestly (and is how Pair Extraordinaire is earned for real).
5. Answer review comments quickly and politely. Never argue. If a PR is declined, thank them and close it.

## Pace and size: work like a careful human

- **Size the task before starting:** small (about 15 minutes for a person: a clear one-line bug, a missing test case), medium (about an hour), large (half a day or more). Write the estimate in `LOG.md`.
- **Spend effort to match.** A small task gets a small, direct fix: no new abstractions, no refactor around it, no extra features. If you pass twice the estimate, stop, re-check the approach, and either finish the simple version or drop the task and log why.
- **Human pace, not a flood.** At most what one person could really do: the daily limits below, no more than one new PR per hour, sends spread over the day rather than in a burst.
- **Write like a person.** Short PR descriptions and comments in plain words: what, why, how tested. No emoji, no headings for a three-line change, no long bullet lists, no "Certainly!" or filler. Match the project's tone.
- **Always disclose, briefly.** One plain line at the end of each PR (see step 3). Never hide AI help and never pretend it was not used: many projects require disclosure, undisclosed AI PRs get people banned, and honesty is the point of this skill.

## 4. Sending: modes and limits

- **`ask` mode (default):** before anything public (PR, issue comment, discussion answer), show the user a short list: repo, link, one line of what and why. Send only after they say yes.
- **`auto` mode:** when the user says something like "send without asking" / "шли без вопросов", set `mode: auto` and send on your own, with the same rules.
- **Hard limits in every mode:** at most 2 new PRs and 3 discussion answers per day; at most 1 open PR of ours per repository; follow-ups on open PRs come before new work.
- **Stop rule:** if any maintainer reacts negatively (closes a PR as spam or low quality, asks us to stop, flags AI use), set `paused: true`, write why in `LOG.md`, and tell the user. Do not resume auto mode until the user says so.

## 5. Report

At the end of each session give the user: what was sent (links), what got merged or accepted since last time, what is waiting on maintainers, and the next planned task. Keep it short.

If the user asks about achievements: Pull Shark counts merged PRs in repositories they do not own (2 / 16 / 128 / 1024); Galaxy Brain counts accepted answers in Discussions (2 / 8 / 16 / 32); Pair Extraordinaire counts merged PRs with a co-authored commit. Updates can take a day to show.
