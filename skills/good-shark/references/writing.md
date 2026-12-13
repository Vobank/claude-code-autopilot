# Writing PRs, comments and answers

Plain words, short, specific. What changed, why, how it was tested. Match the project's tone and template; if
the project has a PR template, fill it in instead of these. Never invent results, never claim a test ran when it
did not. Every PR ends with the disclosure line (or the project's own format):

> Prepared with help from Claude Code; I reviewed and tested the change.

Fill in the angle-bracket parts; delete lines that do not apply.

## PR: bug fix

```
<One sentence: what was wrong, as the user sees it.>

Cause: <one or two sentences, with file:line if it helps>.
Fix: <one or two sentences>.

Tested: added <test name>, which fails before this change and passes after. Full suite: <N passed>
<, the same <K> failures as on main: <names>>.

Fixes #<N>

Prepared with help from Claude Code; I reviewed and tested the change.
```

## PR: CI or build fix

```
CI on <branch> has been failing since <date or run link>: <the error in a few words>.

<What changed and why it is the smallest fix.> <If there is an obvious alternative the maintainer might prefer,
name it in one sentence: "Another option is to drop Python 3.9, which reached end of life; happy to switch.">

Tested: green run in my fork: <link>.

Prepared with help from Claude Code; I reviewed and tested the change.
```

## Comment: plan before a non-trivial fix

```
I looked into this: <cause in one sentence, with file:line>.
I'd fix it by <approach in one sentence> and add a test for <case>. Would a PR for that be welcome?
```

## Comment: findings without a fix

```
I traced this to <file:line>: <what happens>. <"I checked this by reading the code only; I could not run it on
<platform>." if that is the case.>
Possible fixes: <a> or <b>. Which would you prefer?
```

## Discussion answer

```
<The direct answer in one or two sentences.>

<A short, runnable example or the exact setting.>

<Why it works, with a link to the code or docs line.> <Edge case, if any: "If the server answers 204, ...">
```

## Reply to a review

Thank once, answer each point briefly, push the changes, then say what changed:

```
Thanks, done: <point 1>; <point 2>. <For anything you did not change: why, in one sentence, and ask.>
```

## The one ping (only after 14 days without any answer, never twice)

```
Friendly ping in case this got buried. Happy to change anything, or close it if it's not a fit.
```

## After a decline

```
Understood, thanks for taking a look.
```

Then close it if it is still open, log it as closed, and move on. Never argue.
