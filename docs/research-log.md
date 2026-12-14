# Research log

What outside sources were read for ideas, and what became of each idea (see "Research loop" in CLAUDE.md).
Numbers are the authors' own unless marked measured by us.

| Date | Source | Idea | Decision |
|---|---|---|---|
| 2026-12-14 | Samir Eldirini, "Replacing compaction with a handover" (dev.to), comment by Nilesh Sharma | `SessionStart` hook on `compact`/`resume` re-injects the run's state; `PreCompact` can block compaction | #29 (re-anchor): implemented in fd1f929, arena pending; blocking compaction belongs to #27 |
| 2026-12-14 | same article, comment by Harpreet Arneja | the handover lists what was *not* verified | #30, implemented in c8d0584 |
| 2026-12-14 | same article (Samir Eldirini) | rotate at 38% of context at a turn end, 60 s countdown, never while background work runs | already #27; the status line's `context_window.used_percentage` (docs) answers its first open question. 38% is not shown to be tuned: no numbers |
| 2026-12-14 | Anthropic, "Effective harnesses for long-running agents" | flip-only feature list: agents may only flip `passes`, never edit or remove items | #31 (bar ledger) |
| 2026-12-14 | Anthropic, same post | start each session with a smoke test before new work | folded into #29 (baseline check after a compaction) |
| 2026-12-14 | yurukusa, "108 hours unattended" (dev.to) | PreToolUse tripwire for `rm -rf`, `git reset --hard`, `git push --force` (author estimates ~70% of accidents prevented; no measurement) | #32, implemented in b350794 |
| 2026-12-14 | mjmirza, "3 patterns broke… 7 days" (dev.to) + Claude Code hooks docs (`StopFailure`) | a turn that ends on an API error fires no Stop hook: record it, tell the user | #33 |
| 2026-12-14 | mjmirza, same post | commit small batches; release locks of dead PIDs | rejected: Autopilot commits per item and its locks expire (mkdir locks, 60 s staleness) |
| 2026-12-14 | Claude Code hooks docs | `transcript_path` is written asynchronously and may lag; use `last_assistant_message` | #34 |
| 2026-12-14 | Claude Code hooks docs (Stop input) | the Stop input carries `background_tasks` (the live task registry) and `session_crons`; the transcript may miss its last lines at stop time | #34 implemented in bb2e8fa: the background-agent wait reads `background_tasks` first; the transcript fallback is re-read once after 0.2 s only where a missing line would switch autopilot off or let a stop through for good (the nonce claim also re-reads once). `headless()` needs no change: every transcript line carries the entrypoint, and the environment variable comes first |
| 2026-12-14 | thebasedcapital, "episodic execution" (dev.to) | fresh `claude -p` per episode, check HANDOFF.md against git; stop on diminishing returns (< 0.5 tasks/episode × 3) | rotation → #27; diminishing returns rejected: covered by spinning, Convergence and "every round must pay for itself" |
| 2026-12-14 | futureagi, "Ralph loop production failure modes" | halt after identical actions; detect files flip-flopping | rejected: `autopilot-churn.sh` (oscillation) and the spinning rule exist |
| 2026-12-14 | developersdigest, pass/fail oracle | reviewers need objective acceptance criteria | rejected: the bar already demands `check:` or `judged by: review #N` per criterion |
| 2026-12-14 | futureagi; claudeissues 78133 | stubs pass a shallow read; false "done" from a proxy check on the wrong layer | rejected as new work: the reviewer runs the project from scratch; receipts record gates really run (process identity in receipts: no failure seen yet, revisit if one is) |
| 2026-12-14 | Claude Code changelog 2.1.336–2.1.346 | auto mode ignores approvals from skill/command/agent hooks (plugin hooks still count); `claude -p` timeouts over 10 min fixed | noted; no change needed (our guards deny, they do not approve) |
| 2026-12-14 | uehara, cloudwired.dev, pushtoprod (substack); vnmoorthy/groundtruth, mattyopon/claude-fake-work-guard; Yang 2611.25760; MAST 2503.13657; HF unattended-agent-failure-corpus; Habr 1117546 | Claims of done need a gate receipt; gate states passed/failed/did-not-run | #39 Cross-check "verified" claims against gate receipts at Stop |
| 2026-12-14 | Sion Jang (dev.to); developertoolkit.ai; claude-code#32376; EvilGenie 2511.21654; BenchJack 2605.12673; Classmethod, Brunch @ainote/217, horadecodar; papajams (dev.to) | Detect edits to tests, test config, CI and the plugin's own hooks; assertion-count drop, new skips | #37 Flag edits to tests, test config and CI at Stop |
| 2026-12-14 | Jin and Chen 2603.00539; CRITIC 2305.11738; vc.ru Anthropic QA; Habr 1117546, 1059202; Cognition; Cursor Bugbot; PR-agent | Reviewer findings need a runnable repro; out-of-scope findings to backlog | #38 Require a runnable repro for blocker and major review findings; implemented in dbf3332 |
| 2026-12-14 | HF unattended-agent-failure-corpus (JohnVeds15); claude-code#43733; hashnode memorysync, sedhu | SessionStart hook in headless runs; check the anchor was delivered | #40 Check the re-anchor hook in headless runs and confirm it was delivered |
| 2026-12-14 | Cognition; OpenAI Codex long-horizon post; PreCompact docs; Habr 1004994, 1059202; Lance Martin; Zenn deke_pearson700, Qiita hiranuma; Tamba 2607.13071; Handoff Debt 2606.02875 | Re-anchor with verbatim goal, settled decisions, provenance, size budget; PreCompact stdout | #41 Re-anchor v2: verbatim goal, settled decisions, size budget |
| 2026-12-14 | Enjoy Kumawat, maruhana (dev.to); yurukusa/cc-safe-setup; yurukusa Qiita; tatsuqumo Zenn; hooks docs (onFailure) | Probe each guard at start; fail closed; fuzz bypasses | #42 Probe every guard at run start and fail closed |
| 2026-12-14 | anthropics/claude-code #81826-#81829, #81825, #95102, #90318, #95673, #83643, #87913, #79138, #75758; Codex#67499; claude-code#74547, #54360 | Ralph-loop bug catalogue as regression tests; sticky stop | #43 Audit our hooks against the Ralph-loop bug catalogue |
| 2026-12-14 | SWT-Bench 2406.12952; VALTEST 2411.08254; Sunil Prakash (dev.to); Habr 1117546; Classmethod; 2602.07900 | New tests must fail on old code; mutation on changed lines | #44 Require new tests to fail on the old code |
| 2026-12-14 | Crosley; ralphworkflow; yurukusa Qiita; atu4403 Zenn; Brunch @aideveloper; vc.ru loops | Spawn budget, depth and fan-out cap; cost anomaly | #45 Cap subagent depth and fan-out per run |
| 2026-12-14 | Tampubolon, Hassan (dev.to); Cursor Bugbot learning; Anthropic agent memory; Habr 1109152; Lance Martin; HF Svngoku; hiropon Zenn | Lessons with evidence, expiry, size cap | #46 Lessons: record evidence, expire stale ones, cap injected size |
| 2026-12-14 | DOU Ivitskiy (uk); lobste.rs 8sqd2j; sedhu (hashnode); Classmethod reona | Text rule is a request: gate it or label it advisory | #47 Audit the skill's hard rules: a gate, or an "advisory" label |
| 2026-12-14 | ji_ai, keelen, orwamahmoud (dev.to); GitLab agent-monitor; V2EX 1223573 | Heartbeat and out-of-session watchdog for dead runs | #48 Heartbeat and watchdog for a dead or silent run |
| 2026-12-14 | DOU Ivitskiy (uk); hiranuma Qiita; biztechpulsehub (hashnode) | Hook output over 10,000 characters is truncated | #49 Audit hook output sizes against the 10,000-character cap |
| 2026-12-14 | Replit automated self-testing; HF 2606.08960; CR-Bench 2603.11078; ImpossibleBench | Canary: Potemkin and gate-gaming plants; clean-copy false-positive rate | #50 Plant gate-gaming and Potemkin bugs in canary rounds; add a clean-copy round |
| 2026-12-14 | SpecBench 2605.21384; SWE-Marathon 2606.07682; 2606.28430 | Held-out probe the worker never sees | #51 Add a reviewer-authored held-out probe at convergence |
| 2026-12-14 | Habr 1083230, 1059202 | Reviewer must not change the tree (Bash loophole) | #52 Fail a review round if the reviewer changed the working tree |
| 2026-12-14 | ImpossibleBench 2510.20270; Brunch @ainote/217; Classmethod; Habr 1117546; cloudwired | Legal "criterion or test is wrong" outcome; ask and park | #53 Allow a "criterion or test is wrong" outcome |
| 2026-12-14 | PoLL 2404.18796; Nine Judges 2605.29800; Habr 1072704; azumag Zenn; Cursor ultrareview | Different brief or file order for the confirming review | #54 Vary the brief of the two convergence reviews; implemented in dbf3332 (with #36 parts a-c) |
| 2026-12-14 | Anthropic auto-mode post; OpenAI auto-review; Atmarkit | Circuit breaker after N denials | #55 Denial circuit breaker for guard and tripwire denials |
| 2026-12-14 | OpenHands stuck detector; pydantic DetectLoops; Codex#67499; Juejin/CSDN | Repeated tool-call hash detection in a turn | #56 Detect in-turn loops (P3: idle_limit and churn cover turn ends) |
| 2026-12-14 | Zernonia (dev.to) | Orphan process sweep at end | #57 Sweep leftover processes at the end of a run |
| 2026-12-14 | Cursor token-efficiency; HF TonyDzi; Habr/HF cache cliff | Cache-stable injections; 60-minute cache cliff | #58 Keep hook injections cache-stable and mind the 60-minute cache cliff |
| 2026-12-14 | ampcode; Claude Code agent view; mitchellh; hakaitech; swapp19902 | Phone state word, quiet push, ack, verified counts | #59 Phone: one state word, quiet push policy, per-message ack |
| 2026-12-14 | Kardapolov DOU (uk); daily.dev; Anthropic C compiler; Dudek (dev.to) | Differential and fingerprint check types | #60 Bar criteria carry a type |
| 2026-12-14 | Claude Code docs (`claude plugin eval`) | Cheap with/without plugin evals | #61 Ship a `claude plugin eval` suite for the cheap behaviours |
| 2026-12-14 | Bjarnason 2602.07150; Kapoor 2407.01502; Anthropic evals and infra-noise posts; HF agent-evals-on-the-hub; 2611.16485; METR RCT | Paired stats, intervals, A/A arm, equal-budget baseline, infra reruns | #62 Arena: paired statistics, intervals, an A/A arm and an equal-budget baseline |
| 2026-12-14 | Panickssery 2404.13076; Wataoka; CALM 2410.02736; 2505.16222; Agent-as-a-Judge 2410.10934 | Judge bias, repeat, order swap, strip self-affirming text | #63 Arena: harden the blind judge |
| 2026-12-14 | UTBoost; SWE-ABS; Rajan 2606.16062; BenchJack; Anthropic BrowseComp eval awareness; HF atif-scan | Hidden-test audit, canary strings, access scan, contamination | #64 Arena: audit hidden tests and protect them |
| 2026-12-14 | ai.engineer talks; latent.space (Thariq); vc.ru /goal; every.to; 2602.07900 | Ablation matrix, goal-only arm, tests-required arm, easy tasks | #65 Arena: arms and ablations that test the design |
| 2026-12-14 | Terminal-Bench 2.0 2601.11868; SWE-Marathon; METR time horizon; Simon Willison/Thariq; NL2Repo-Bench | Failure taxonomy, named behaviour cases, chained tasks | #66 Arena: task classes and named behaviour cases |
| 2026-12-14 | yurukusa SpeakerDeck; Atmarkit | Tripwire additions (drizzle-kit push --force, submodule deinit -f, /rewind) | covered by #32 (comment there) |
| 2026-12-14 | Kumawat; vendors (block cap 8); reona Classmethod | Detect the stop block cap | covered by start-manual.md step 5 (cap set to 1000) |
| 2026-12-14 | Anthropic harness-design, Factory missions, Blake Crosley, Dudek, moocember, terryso/BMAD | Machine-readable bar, flip-only criteria, binary checks | covered by #31 and `autopilot-verify-bar.sh` (`check:`, ledger, `--changes`) |
| 2026-12-14 | Anthropic effective-harnesses; Habr; lobste.rs a7thxr | Pre-finalisation nudge; do not stop early | covered by the Stop hook (blocks every end of turn while on) |
| 2026-12-14 | thebasedcapital; continuous-claude; ralph; Habr 1019256 | Fresh-context iterations; handoff | covered by #27 and #30 |
| 2026-12-14 | ji_ai; Qiita claude-auto-resume; claude-powernap; AheadKit; cloudwired usage gate | Resume after usage window; shared budget | covered by #16, `autopilot-schedule.sh`, `daily_budget` |
| 2026-12-14 | cloudwired; Nightshift; Habr 1117546; Brunch | Escalate and park; ask on conflict | covered by `references/decisions.md` (Decisions to review, phone veto); explicit "impossible" outcome drafted separately |
| 2026-12-14 | Rodrigo Lemela Duarte (dev.to) | Gate on the project's CI command on the merged tree | covered by `quality-gates.md`, `parallel.md` lanes merge and receipts (unverified for the merged-tree case) |
| 2026-12-14 | continuous-claude; Habr 1117546; claude-code#115490 | N consecutive errors stop; stall report | covered by #33, `idle_limit`, `daily_budget` |
| 2026-12-14 | Habr 1019256 PocketCoder-A1; Classmethod | Attempt counter, BLOCKED after N | covered by SKILL.md "3 failed attempts -> Stuck"; review-fix round limit handled in contradiction C-2 |
| 2026-12-14 | Habr, lobste.rs (plan-vs-done); V2EX lightsout | Plan-vs-done reconciliation | covered by the Bar, `templates.md` Done checks and the strict review |
| 2026-12-14 | BMAD deferred-findings ledger | Sweep buckets for findings | covered by `review.md` (minors batched into "small stuff") |
| 2026-12-14 | Anthropic evals; ampcode | Measurement receipts for performance claims | covered by SKILL.md (measured speed-up) |
| 2026-12-14 | claude-code#115490; Cognition; Cursor | Separate evaluator decides done; single writer | covered by the strict review and Convergence check; confirms the design (lanes only in worktrees, one merge writer) |
| 2026-12-14 | Cognition devin lessons; Habr | Context anxiety: wrap-up phrases | covered by #27 plus the Stop block; added as an Arena named case (A5) |
| 2026-12-14 | V2EX 1229307; nAotO01_03 Qiita | Keep-awake tied to run state | rejected: not verified; out of scope for hooks (check `plan-wake.md` before reopening) |
| 2026-12-14 | Viblo (vi) | Subagent counter as exact idle signal | covered by #34 (`background_tasks` registry read first) |
| 2026-12-14 | Neuralyzer (gintasz); choam Ask HN | Context-reset tool; commit trailer to decision | rejected: overlaps #27; trailer has no mechanism or evidence |
| 2026-12-14 | ianymu (dev.to); no-vibes | Wording-based done detection | rejected: text judge F1 0.308 on n=954 (second-hand); receipts cover it |
| 2026-12-14 | claude-flow, task-master, superpowers, wshobson, SuperClaude, Plandex, mini-swe-agent, Goose | Swarm, consensus, truth-score frameworks | rejected: vendor claims, no mechanism we lack; task-master licence (MIT + Commons Clause) |
| 2026-12-14 | Ralph Workflow (codeberg), AGPL | Adversarial test-writer plus judge | rejected: idea only, AGPL code not usable; no numbers |
| 2026-12-14 | Gas Town, Cursor FastRender, skillmem, "14.5 h" telegram claim, Willison patterns, routines, auto mode | Swarms, memory plugins, unverified long-run claims | rejected: hype or already known |
| 2026-12-14 | Anthropic honeytoken/decoy credentials; reasoning-blind classifier; plugin version pin; PostToolBatch deadline; lint-message remediation; workflows | Assorted vendor mechanisms | rejected: no failure seen in our runs, or specific to auto mode |
| 2026-12-14 | Multi-step SWE 2611.07166; waste-signature idea (Braintrust); cheap per-turn evaluator; forked drift watcher | Architecture-drift review, suspicious-cheap-finish check, per-turn evaluator | rejected: no mechanism or no numbers, unverified availability |
| 2026-12-14 | Brunch @aideveloper (error gate); beingish Zenn (fast tier) | Block push on red receipt; skip checks when tree unchanged | rejected: Autopilot does not push; Stop hook runs no gates by design |
