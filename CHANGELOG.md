# История изменений

Формат — [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/), версии — [SemVer](https://semver.org/lang/ru/).

## [2.0.0] — 2026-11-21

Autopilot now works like a senior engineering team, not just a tireless one.

### Added
- Engineering playbook (`references/engineering.md`): discover → architecture → walking skeleton → vertical slices → hardening → polish, scaled to project size; pre-mortem, two-options rule, reversibility test, anti-pattern list, safe changes to existing codebases.
- Architecture artefacts: `docs/architecture.md` with ranked, measurable quality attributes and ADRs with real alternatives (`references/templates.md`).
- Micro-design and Definition of Done for every plan item.
- Quality gates per ecosystem (`references/quality-gates.md`): detection table, no-new-warnings policy, never weakening gates.
- Strict-review protocol with a rubric and a ready reviewer brief (`references/review.md`).
- Claude Code plugin: `.claude-plugin/plugin.json`, own marketplace (`/plugin marketplace add Vobank/claude-code-autopilot`), Stop hook registered by the plugin — no manual `settings.json` edits for the hook.
- Agents with pinned models: `autopilot:architect` (opus), `autopilot:reviewer` (opus), `autopilot:scout` (haiku).
- Commands `/autopilot:status` and `/autopilot:stop`.
- Session ownership: the hook holds only the session that switched autopilot on; other sessions in the same folder are free.
- Status-line marker `▶ autopilot` while a run is active; `lang=ru` setting for Russian labels.
- Guidance to lift Claude Code's consecutive Stop-block cap (`CLAUDE_CODE_STOP_HOOK_BLOCK_CAP`).
- Behavioural evals for `claude plugin eval`: activation (EN/RU/deadline; "do it yourself" and questions must not start it) and an `architecture-first` quality case with a no-plugin baseline.
- `docs/architecture.md` and ADRs for autopilot itself; SECURITY.md, CONTRIBUTING.md, issue/PR templates; an illustrative log in `examples/`; plugin icon.
- CI: `claude plugin validate --strict`; releases check that the tag matches the plugin version and take notes from this changelog.

### Changed
- Skill and hook messages are in English; Claude still talks to the user in their language. Trigger words in English and Russian.
- Flag file format is now `key=value` (`session=`, `until=`); v1 flags (empty or a bare deadline) keep working.
- Hook reasons carry the absolute log path and are JSON-escaped for any path (quotes, backslashes, Cyrillic).
- A standalone hook copy steps aside when the plugin is enabled, so the hook never runs twice.
- Hook and status-line scripts are embedded in `references/standalone-setup.md` instead of `SKILL.md`, keeping the skill lean.

## [1.0.0] — 2026-11-21

Первый публичный выпуск.

### Добавлено
- Навык `autopilot`: непрерывная работа над проектом до команды «стоп» с планкой готового продукта, приоритетом по ценности, проверкой «строгим ревьюером» и журналом `.claude/autopilot/log.md`.
- Stop-хук `autopilot-stop.sh`: удерживает Claude в работе, выключает автопилот по сроку, лимитам подписки и холостому ходу.
- Строка состояния `autopilot-statusline.sh`: сохраняет проценты 5-часового и недельного лимитов для хука, сохраняет прежнюю строку пользователя.
- Правила лимитов: стоп при 5-часовом лимите ≥ 70%; при недельном ≥ 70% запуск только после ответа «да-да-да».
- Экономия токенов: Opus для основной работы, Haiku и Sonnet для субагентов, Fable не используется.
- Включение только по явной команде со словом «автопилот» или `/autopilot`.
- Оценка «сколько ещё осталось» с поправкой на фактический темп.
- Точка отката: git-метка `autopilot-start-…` перед запуском.
- Настройки в `~/.claude/autopilot.conf`: пороги, свободные дни, предел холостого хода.
- Тесты для Linux, macOS и Windows (Git Bash), ShellCheck, сборка `autopilot.zip` для claude.ai в релизах.

[2.0.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.0.0
[1.0.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v1.0.0
