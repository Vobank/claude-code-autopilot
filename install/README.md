# Installer for the Vobank Claude Code plugin family

[**English**](README.md) | [Українська](README.uk.md)

An interactive installer for **autopilot**, **autopilot-panel**, **autopilot-remote**, **fresh-web**, **arms** and **wake**
(marketplace `vobank`). It is a convenience wrapper: everything it does is a `claude plugin ...` command, the same
ones you can type by hand (see [the main README](../README.md#install)).

| Plugin | What it is |
|---|---|
| `autopilot` | Autonomous mode: works non-stop until you switch it off |
| `autopilot-panel` | Live panel: step, readiness, limits, stop button (needs Claude Code 2.1.330+) |
| `autopilot-remote` | Phone app: watch the run, send instructions (PWA + Android APK; Python 3.9+) |
| `fresh-web` | Keyless web search and page reading (Python 3.9+) |
| `arms` | Screenshots, mouse, keyboard in a sandbox world (Windows Sandbox or a Linux container; Python 3.9+) |
| `wake` | Turn your PC on from anywhere: Wake-on-LAN through your router or a tiny always-on relay, Remote Desktop only through Tailscale; after installing run `/wake:setup` ([Vobank/vobank-wake](https://github.com/Vobank/vobank-wake)) |

Presets: **Recommended** (autopilot + panel + fresh-web), **Everything**, **Custom** (a checklist).

## Run it

Download, read, then run (recommended):

```bash
# macOS, Linux, Git Bash
curl -fsSLO https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.sh
less install.sh        # read it first
bash install.sh
```

```powershell
# Windows PowerShell 5.1 or PowerShell 7
Invoke-WebRequest https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.ps1 -OutFile install.ps1
notepad install.ps1    # read it first
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

From a clone of this repository: `bash install/install.sh` or `powershell -File install\install.ps1`.

On Windows you can also just double-click `install\install.cmd`: it runs `install.ps1` from the same folder (the
execution policy is bypassed for that run only), passes any options through (`install.cmd --dry-run`), explains
the exit code in plain words and keeps the window open until you press a key.

To remove plugins the same way, double-click `install\uninstall.cmd`: it runs `install.ps1 --uninstall`, so you choose
among the installed plugins. It always keeps their saved options and data and refuses `--purge`; to delete that data
too, run `install.ps1 --uninstall --purge` yourself. Other options are passed through (`uninstall.cmd --dry-run`).

One-liner (runs a script from the internet without you reading it; use only if you trust the source):

```bash
curl -fsSL https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.sh | bash -s -- --yes --dry-run
```

```powershell
& ([scriptblock]::Create((irm https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.ps1).TrimStart([char]0xFEFF))) --dry-run
```

(`TrimStart` drops the byte-order mark that Windows PowerShell 5.1 keeps in the downloaded text. Both examples add `--dry-run` so you can see the plan first; remove it to install. A script piped into `bash` has
no keyboard, so that one needs `--yes`; to choose interactively, download the file instead.)

## What it does

1. **Preflight**, each finding with a fix: Claude Code (present, version), git, Python 3.9+ (only when
   autopilot-remote, fresh-web or arms is chosen), Git Bash on Windows (the autopilot hooks need bash), and for arms
   whether Windows Sandbox is present (or docker/podman on Linux and macOS). Windows Sandbox is **only reported**:
   enabling it needs admin rights and a restart, so that stays your decision. Only a missing Claude Code stops the
   installer; the rest are warnings.
2. **Choose** a preset or tick plugins. Arrow keys, Space, Enter in a terminal (`a` all, `r` recommended, `q` quit);
   numbered prompts when keys are not available or with `--simple`.
3. **Plan, confirm, run**: adds the `vobank` marketplace unless it is already there, then installs each plugin, or
   updates it if it is already installed (and refreshes the marketplace first).
4. **Summary** with next steps: restart Claude Code, say `enable autopilot` in a project, check with
   `/autopilot:doctor`. For autopilot-remote it prints the phone-app download page (Android APK from GitHub Releases);
   in an interactive run it asks before opening it. Nothing is downloaded.

## Options

| Option | Meaning |
|---|---|
| `--yes`, `-y` | Do not ask. Installs `--plugins`, or the Recommended preset when omitted |
| `--plugins a,b,c` | Names from the table (also `all`, `recommended`; `name@vobank` is accepted) |
| `--dry-run` | Print every command that would run and change nothing. Read-only queries (`claude --version`, `claude plugin list --json`, `claude plugin marketplace list --json`) still run so the plan is accurate |
| `--uninstall` | Remove plugins instead (you choose among the installed ones; with `--yes`, `--plugins` is required). The marketplace stays. Besides the `claude plugin uninstall` commands it also: for `autopilot-remote`, stops the phone server through its own `--stop` and removes its login autostart entry; for `autopilot`, puts your original status line back in `settings.json` (from `hooks/autopilot-statusline-orig.sh`) or removes autopilot's, only when `statusLine.command` runs `autopilot-statusline.sh` (needs Python 3; without it the exact steps are printed). `--dry-run` lists these and changes nothing |
| `--lang en\|ru\|de\|uk` | Language. Default: from the OS locale (English, Russian, German, Ukrainian), else English. `--help` is English only |
| `--purge` | With `--uninstall`: also delete the plugins' saved data (default: kept) |
| `--simple` | Numbered prompts instead of arrow keys; also reads answers from a pipe |
| `--no-color` | Plain output. Also automatic with `NO_COLOR` set or when output is not a terminal (then ASCII marks only) |
| `--help`, `-h` | Usage |

PowerShell accepts one or two dashes (`-yes`, `--yes`).

Examples:

```
install.sh --yes --plugins autopilot,fresh-web
install.sh --dry-run --yes --plugins all --lang de
install.sh --uninstall --yes --plugins arms
```

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Done, or nothing to do (also after `--dry-run`, `--help`) |
| 1 | A `claude plugin` command failed (the other plugins are still tried) |
| 2 | Bad usage: unknown option, plugin or language, `--uninstall --yes` without `--plugins`, no terminal and no `--yes` |
| 3 | Claude Code not found |
| 130 | Cancelled by you |

## Safety

- No admin rights, no system changes. Installing and updating change only what `claude plugin marketplace add|update` and
  `claude plugin install|update` change. `--uninstall` also does the following, and only that, for the plugin you remove:
  `autopilot-remote`: `<plugin>/launcher/autopilot-remote --stop` (the server's own stop, never a process name), then
  `reg delete` of the `VobankAutopilotRemote` Run value (Windows), `launchctl unload -w` and `rm -f` of its LaunchAgent
  (macOS), `systemctl --user disable` and `rm -f` of its unit or XDG autostart file (Linux), each only if the entry runs
  `autopilot_remote.py`; `autopilot`: one edit of `settings.json` under `$CLAUDE_CONFIG_DIR` (default `~/.claude`) if
  its `statusLine.command` runs `autopilot-statusline.sh`: restore it from `hooks/autopilot-statusline-orig.sh` if that
  exists, else delete the `statusLine` key (the rest of the file is kept; a status line of your own is never touched).
  Everything else is a read-only probe (`--version`, `git --version`, `python --version`, a file check for Windows
  Sandbox).
- Install and update never read or write files under `~/.claude`; Claude Code does that itself when you run its commands.
- It downloads nothing and runs no remote code. (Plugins from `Vobank/fresh-web`, `Vobank/claude-arms` and `Vobank/vobank-wake` are fetched
  by Claude Code from GitHub, as with a manual install.)
- An installed plugin is detected in any scope. New installs use Claude Code's default (`user`) scope; update and
  uninstall run once per scope the plugin is installed in (user, project, local), with the matching `--scope`.
- If a `vobank` marketplace already exists but does not point at GitHub `Vobank/claude-code-autopilot` (for example a
  local folder), the installer warns and installs from it; interactively you can keep it or cancel. It never switches
  the source for you: `claude plugin marketplace remove vobank` uninstalls all its plugins and deletes their saved
  options and data, so that is yours to run by hand (the warning prints the exact commands). `fresh-web`, `arms` and `wake`
  come from GitHub (`Vobank/fresh-web`, `Vobank/claude-arms`, `Vobank/vobank-wake`) as that marketplace's entries say.
- `--uninstall` passes `--keep-data`, so a plugin's saved options and data survive (a later reinstall finds them).
  Add `--purge` to delete that data too; the plan then says "and delete its saved data".
- Plugins installed in the `managed` scope (set by your organisation) are never touched.
- If `claude plugin list --json` fails, the installer stops with exit 1 and changes nothing.
- `claude` never receives the installer's stdin, so piping the script into `bash` is safe.

## Tests

`tests/installer.sh` (part of `bash tests/run.sh`) runs both scripts with a fake `claude` on PATH that logs its
arguments: exact commands, update, uninstall, bad names, exit codes, NO_COLOR, non-TTY and `--lang`.
