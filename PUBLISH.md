# Публикация на GitHub (инструкция для Claude Code)

Этот файл — задание для Claude Code. Откройте Claude Code в этой папке и напишите:

> Прочитай PUBLISH.md и опубликуй репозиторий по этой инструкции.

После публикации этот файл можно удалить или оставить: он не мешает.

---

## Для Claude Code

Опубликуй этот репозиторий как `Vobank/claude-code-autopilot` (публичный). Иди по шагам и останавливайся с понятным объяснением, если какой-то шаг не проходит.

1. **Проверь, что всё работает.**
   - `bash tests/run.sh` — должно быть «ошибок: 0».
   - `bash tools/build.sh --check` — «SKILL.md актуален».
   - Если установлен `shellcheck`: `shellcheck scripts/*.sh tools/*.sh tests/*.sh` — без замечаний.

2. **Проверь доступ к GitHub.**
   - `gh --version`. Если `gh` не установлен — помоги пользователю установить GitHub CLI (https://cli.github.com).
   - `gh auth status`. Если вход не выполнен — попроси пользователя выполнить `gh auth login` (это интерактивная команда, её он вводит сам) и дождись.
   - `gh api user --jq .login` должен вернуть `Vobank`. Если логин другой — спроси пользователя, публиковать ли под этим аккаунтом. Если да — замени `Vobank` на настоящий логин во всех файлах (`README.md`, `README.en.md`, `CHANGELOG.md`, `LICENSE`, `skills/autopilot/SKILL.md`, `scripts/*.sh`, `PUBLISH.md`), затем `bash tools/build.sh` и снова `bash tests/run.sh`.
   - Если репозиторий `claude-code-autopilot` у этого аккаунта уже существует (`gh repo view <логин>/claude-code-autopilot`) — ничего не перезаписывай, спроси пользователя, что делать.

3. **Создай репозиторий и отправь код.**
   ```bash
   git init -b main
   git add -A
   git commit -m "claude-code-autopilot 1.0.0"
   gh repo create Vobank/claude-code-autopilot --public --source . --remote origin --push \
     --description "Автопилот для Claude Code: работает над проектом без остановок, пока не скажете «стоп»"
   gh repo edit Vobank/claude-code-autopilot --add-topic claude-code,claude,claude-skills,autopilot,ai-agent,hooks
   ```

4. **Выпусти версию 1.0.0.** Тег запускает workflow `release`, который прогоняет тесты и выкладывает `autopilot.zip` в Releases.
   ```bash
   git tag v1.0.0
   git push origin v1.0.0
   ```

5. **Убедись, что GitHub Actions прошли.**
   - `gh run list --limit 5`, затем `gh run watch <id>` для каждого запуска `tests` и `release`.
   - Если что-то упало — посмотри лог (`gh run view <id> --log-failed`), исправь, закоммить, отправь. Если упал `release`, после исправления удали тег и выпусти заново: `git tag -d v1.0.0 && git push origin :refs/tags/v1.0.0`, затем шаг 4.
   - Проверь, что в релизе есть файл: `gh release view v1.0.0`.

6. **Сообщи пользователю** ссылку на репозиторий и на релиз, и что значок `tests` в README зелёный.
