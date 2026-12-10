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
- `drafts/` - every text before it goes public (see "Drafts and an independent review").

Check `gh auth status` first. If gh is missing or not logged in, tell the user the one command to run (`gh auth login`) and stop; never handle passwords or tokens yourself.

## 1. Find projects that need help

Search with `gh search repos`, `gh search issues` (labels such as `good first issue`, `help wanted`, `bug`) and by reading READMEs. Take a project only if all of this holds:

- **Alive:** the maintainer committed in the last 30 days and recently answered issues or merged PRs from outside contributors.
- **Responsive, measured:** do not guess. With a small script over `gh api`, take the last 30 or fewer PRs from outside contributors and compute the median time to the first maintainer reply or merge. A few days or less: good for PRs. More than a week, or many external PRs left hanging: only answers and comments there, no PRs.
- **Promising:** a clear purpose, real users (issues from different people), growing.
- **Short on hands:** 1-3 active contributors. Mostly 20-2000 stars; now and then a larger project is fine.
- **Open license**, no CLA, no ban on AI-assisted contributions, and no rule that contributors must write their PR texts themselves. Read CONTRIBUTING, the README and the PR template for this.
- **A good fit:** a language and area the user knows or you can verify reliably.

Check about 10 projects, keep about 5 with a concrete task, and list the rest as spares in `CANDIDATES.md`, with the reason for every project you dropped. Prefer projects where a fix clearly matters to users: crashes, wrong results, broken install, missing tests around important code, a failing CI.

## 2. Pick work

- Bugs with a clear reproduction: reproduce first, then fix, then add a test that fails before and passes after.
- Missing tests for important code, a broken CI job, documentation that is wrong or missing for a real feature.
- Questions in Discussions (Q&A) or issues that you can answer completely, verified by reading the code or running it. Accepted answers also count for GitHub's Galaxy Brain achievement.

For anything bigger than a small, obvious fix: first comment on the issue with a two-line plan and ask whether the maintainer wants it. Wait for a yes. Pick another task meanwhile.

## 3. Do the work

1. Work locally first: clone, branch, follow the project's style and conventions. Fork and push only after the user approves sending (step 4).
2. Run the project's own tests, linters and build. Record the numbers before and after your change (for example "was: collection error and 14 failures; now: 306 passed"). If some tests fail without your change too, say which ones in the PR instead of hiding them.
3. Say how each claim was verified. If something was only checked by reading the code (no environment to run it), write exactly that in the text.
4. Run tests in temporary folders. Remove anything your runs created outside the clone (on Windows, a `/dev/null` path can become a real `C:\dev\null` folder). If you cannot remove it, give the user the exact path.
5. PR description: what, why, how it was tested, and `Fixes #N` where it applies. End with: "Prepared with help from Claude Code; I reviewed and tested the change." If the project asks for a different disclosure format, use theirs.
6. If a maintainer suggests concrete code and you take it, commit it with a `Co-authored-by: <their name> <their ID+login@users.noreply.github.com>` trailer. That credits them honestly (and is how Pair Extraordinaire is earned for real).
7. Answer review comments quickly and politely. Never argue. If a PR is declined, thank them and close it.

## Drafts and an independent review

Write every PR description, issue comment and discussion answer to `~/.good-shark/drafts/` first. Before showing them to the user, have them checked by a reviewer that has not seen your work (a fresh subagent, or a separate pass that starts from the draft and the code only): is every claim true, every number right, every edge case handled, every link correct? Fix what it finds and check again. A fix that is ready for a project where we already have an open PR waits in drafts until that PR is merged or closed.

## Pace and size: work like a careful human

- **Size the task before starting:** small (about 15 minutes for a person: a clear one-line bug, a missing test case), medium (about an hour), large (half a day or more). Write the estimate in `LOG.md`.
- **Spend effort to match.** A small task gets a small, direct fix: no new abstractions, no refactor around it, no extra features. If you pass twice the estimate, stop, re-check the approach, and either finish the simple version or drop the task and log why.
- **Human pace, not a flood.** At most what one person could really do: the daily limits below, no more than one new PR per hour, sends spread over the day rather than in a burst.
- **Write like a person.** Short PR descriptions and comments in plain words: what, why, how tested. No emoji, no headings for a three-line change, no long bullet lists, no "Certainly!" or filler. Match the project's tone.
- **Always disclose, briefly.** One plain line at the end of each PR (see step 3). Never hide AI help and never pretend it was not used: many projects require disclosure, undisclosed AI PRs get people banned, and honesty is the point of this skill.

## 4. Sending: modes and limits

- **`ask` mode (default):** before anything public (PR, issue comment, discussion answer), show the user a short list: repo, link, one line of what and why. Send only after they say yes. After a yes, still send one item at a time, 20-30 minutes apart, not as a burst.
- **Right before each send:** check again that nobody else has opened a PR or claimed the same issue meanwhile, and that the project's rules have not changed. For a PR, push to the fork first and wait for the project's CI to pass there when it runs on forks.
- **`auto` mode:** when the user says something like "send without asking" / "шли без вопросов", set `mode: auto` and send on your own, with the same rules.
- **Hard limits in every mode:** at most 2 new PRs and 3 discussion answers per day; at most 1 open PR of ours per repository; follow-ups on open PRs come before new work.
- **Stop rule:** if any maintainer reacts negatively (closes a PR as spam or low quality, asks us to stop, flags AI use), set `paused: true`, write why in `LOG.md`, and tell the user. Do not resume auto mode until the user says so.

## 5. Report

At the end of each session, and whenever the user asks what you have done, stop starting new things and answer in this order, short, facts and links only:

1. Projects: which ones were checked and chosen, and why (links); which were dropped and why.
2. Tasks: per task, the link, what is done, what is left.
3. What went public under the user's name: every PR, comment, answer and fork, with links, or plainly "nothing".
4. What is waiting for the user's OK (drafts).
5. Problems: what went wrong, what the review caught, what only the user can do (with exact paths or commands).
6. Next: what you will do, and roughly how long it takes.

Then send nothing until the user answers.

If the user asks about achievements: Pull Shark counts merged PRs in repositories they do not own (2 / 16 / 128 / 1024); Galaxy Brain counts accepted answers in Discussions (2 / 8 / 16 / 32); Pair Extraordinaire counts merged PRs with a co-authored commit. Updates can take a day to show.
