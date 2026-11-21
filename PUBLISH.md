# Публикация на GitHub (задание для Claude Code)

Откройте Claude Code в этой папке и напишите:

> Прочитай PUBLISH.md и опубликуй репозиторий по этой инструкции.

---

## For Claude Code

Publish this repository as `Vobank/claude-code-autopilot` (public) and release v2.0.0. Go step by step;
if a step fails, stop and explain clearly. Talk to the user in Russian.

1. **Verify everything works.**
   - `bash tests/run.sh` → `failed: 0`; `bash tools/build.sh --check` → current.
   - `claude plugin validate . --strict` → passed.
   - If `shellcheck` is installed: `shellcheck scripts/*.sh tools/*.sh tests/*.sh` → clean.
   - Make sure `.claude/autopilot/` and `evals/results/` are not tracked (`git status --ignored`).

2. **Check GitHub access.**
   - `gh auth status`; if not logged in, ask the user to run `! gh auth login` themselves.
   - `gh api user --jq .login` must be `Vobank`. If it differs, ask whether to publish under that
     account; if yes, replace `Vobank` with the real login in all files (`grep -rl Vobank .`), also the
     marketplace `owner`, then `bash tools/build.sh` and `bash tests/run.sh` again.
   - If `gh repo view <login>/claude-code-autopilot` already exists — overwrite nothing, ask the user.

3. **Create the repository and push** (the local repo already has history on `main`).
   ```bash
   gh repo create Vobank/claude-code-autopilot --public --source . --remote origin --push \
     --description "Autopilot for Claude Code: works until you say stop — architecture-first, verified, reviewed"
   gh repo edit Vobank/claude-code-autopilot --homepage "https://github.com/Vobank/claude-code-autopilot" \
     --add-topic claude-code,claude-code-plugin,claude,claude-skills,autopilot,ai-agent,autonomous-agents,software-architecture,hooks
   ```

4. **Release v2.0.0.** The tag triggers the `release` workflow: tests, `autopilot.zip`, GitHub Release.
   ```bash
   git tag v2.0.0 && git push origin v2.0.0
   ```

5. **Check GitHub Actions.** `gh run list --limit 5`, then `gh run watch <id>` for `tests` and `release`.
   On failure: `gh run view <id> --log-failed`, fix, commit, push. If `release` failed, after the fix:
   `git tag -d v2.0.0 && git push origin :refs/tags/v2.0.0`, then step 4 again.
   `gh release view v2.0.0` must list `autopilot.zip`.

6. **Smoke-test the public install** in a throwaway config so the user's setup is untouched:
   ```bash
   CLAUDE_CONFIG_DIR="$(mktemp -d)" bash -c 'claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank && claude plugin details autopilot@vobank'
   ```

7. **Tell the user** the repository and release links, that the `tests` badge is green, and the install
   line: `/plugin install autopilot --marketplace Vobank/claude-code-autopilot`.
