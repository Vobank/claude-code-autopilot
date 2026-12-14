# Installer tests (install/install.sh and install/install.ps1). Sourced by tests/run.sh; needs ok(), bad(),
# shellcheck shell=bash
# ROOT and REPO. A fake `claude` on PATH logs its arguments, so nothing real is ever installed.
# The PowerShell script is tested when pwsh or powershell.exe exists.
echo "Installer: install.sh and install.ps1 (fake claude)"

IT="$ROOT/installer"; STUB="$IT/bin"; mkdir -p "$STUB"
cat > "$STUB/claude" <<'STUB_EOF'
#!/bin/sh
echo "$*" >> "${STUB_LOG:-/dev/null}"
if [ -n "${STUB_READ_STDIN:-}" ]; then echo "stdin=$(cat)" >> "${STUB_LOG:-/dev/null}"; fi
if [ -n "${STUB_LISTFAIL:-}" ] && [ "$2" = "list" ]; then echo "stub: list failed" >&2; exit 1; fi
if [ "$1" = "--version" ]; then echo "2.1.332 (Claude Code)"; exit 0; fi
if [ "$1" = "plugin" ] && [ "$2" = "list" ]; then echo "${STUB_LIST:-[]}"; exit 0; fi
if [ "$1" = "plugin" ] && [ "$2" = "marketplace" ] && [ "$3" = "list" ]; then echo "${STUB_MKT:-[]}"; exit 0; fi
if [ -n "${STUB_FAIL:-}" ] && [ "$2" = "$STUB_FAIL" ]; then echo "stub: refusing $*" >&2; exit 1; fi
exit 0
STUB_EOF
chmod +x "$STUB/claude"
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) printf '@bash "%%~dp0claude" %%*\r\n' > "$STUB/claude.cmd"; IT_WIN=1 ;;
  *) IT_WIN=0 ;;
esac
PSH="$(command -v pwsh 2>/dev/null || command -v powershell.exe 2>/dev/null || true)"
ITLOG="$IT/log"

# it <flavour: sh|ps> <args...>: runs the installer with the stub first on PATH, stdin closed; sets OUT and RC.
it() {
  local fl="$1"; shift
  : > "$ITLOG"
  if [ "$fl" = sh ]; then
    OUT="$(env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" LC_ALL="${IT_LOCALE:-C}" bash "$REPO/install/install.sh" "$@" </dev/null 2>&1)"; RC=$?
  else
    local f="$REPO/install/install.ps1"; [ "$IT_WIN" = 1 ] && f="$(cygpath -w "$f")"
    OUT="$(env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" "$PSH" -NoProfile -ExecutionPolicy Bypass -File "$f" "$@" </dev/null 2>&1)"; RC=$?
  fi
  OUT="$(printf '%s' "$OUT" | tr -d '\r')"
}
has() { printf '%s\n' "$OUT" | grep -qF -- "$1"; }
changes() { grep -E '^plugin (install|update|uninstall)|^plugin marketplace (add|update|remove)' "$ITLOG" 2>/dev/null; }
tcase() { # tcase <flavour> <name> <condition result 0/1> <detail>
  if [ "$3" = 0 ]; then ok "$1: $2"; else bad "$1: $2" "$4"; fi
}

flavours="sh"; [ -n "$PSH" ] && flavours="sh ps"
[ -z "$PSH" ] && echo "  (no PowerShell here: install.ps1 is not run)"
for fl in $flavours; do
  # dry run: exact commands, none executed, only read-only queries reach claude
  it "$fl" --dry-run --yes --plugins autopilot,fresh-web
  has '$ claude plugin marketplace add Vobank/claude-code-autopilot' && has '$ claude plugin install autopilot@vobank' \
    && has '$ claude plugin install fresh-web@vobank' && [ "$RC" = 0 ]; tcase "$fl" "dry run prints the exact commands" $? "rc=$RC: $OUT"
  [ -z "$(changes)" ]; tcase "$fl" "dry run runs no changing command" $? "$(changes)"
  grep -qx -- '--version' "$ITLOG" && grep -qx 'plugin list --json' "$ITLOG"; tcase "$fl" "dry run only queries" $? "$(cat "$ITLOG")"

  # default preset with --yes
  it "$fl" --dry-run --yes
  has 'plugin install autopilot@vobank' && has 'plugin install autopilot-panel@vobank' && has 'plugin install fresh-web@vobank' \
    && ! has 'plugin install arms@vobank' && ! has 'autopilot-remote@vobank'; tcase "$fl" "--yes alone is the Recommended preset" $? "$OUT"
  it "$fl" --dry-run --yes --plugins all
  has 'install autopilot-remote@vobank' && has 'install arms@vobank'; tcase "$fl" "--plugins all" $? "$OUT"
  has 'install wake@vobank'; tcase "$fl" "--plugins all includes wake" $? "$OUT"
  it "$fl" --dry-run --yes --plugins recommended
  ! has 'wake@vobank'; tcase "$fl" "the Recommended preset does not include wake" $? "$OUT"
  for lg in en ru de uk; do
    it "$fl" --dry-run --yes --plugins wake --lang "$lg"
    has 'plugin install wake@vobank' && has '/wake:setup' && has 'Vobank/vobank-wake'; tcase "$fl" "wake next step in --lang $lg" $? "$OUT"
  done
  # every language block has d_wake and next_wake
  if [ "$fl" = sh ]; then
    [ "$(grep -c '^    d_wake)' "$REPO/install/install.sh")" = 4 ] && [ "$(grep -c '^    next_wake)' "$REPO/install/install.sh")" = 4 ]; tcase sh "d_wake and next_wake exist in all four languages" $? ""
  else
    [ "$(grep -c "^        'd_wake' =" "$REPO/install/install.ps1")" = 4 ] && [ "$(grep -c "^        'next_wake' =" "$REPO/install/install.ps1")" = 4 ]; tcase ps "d_wake and next_wake exist in all four languages" $? ""
  fi

  # installed plugin: update, marketplace present: no add, marketplace refresh
  export STUB_LIST='[{"id": "autopilot@vobank", "scope": "user"}]' STUB_MKT='[{"name":"vobank"}]'; it "$fl" --dry-run --yes --plugins autopilot,arms; unset STUB_LIST STUB_MKT
  has '$ claude plugin update autopilot@vobank' && has '$ claude plugin install arms@vobank' && has '$ claude plugin marketplace update vobank' \
    && ! has 'marketplace add Vobank/claude-code-autopilot   #'; tcase "$fl" "installed plugin is updated, marketplace not added twice" $? "$OUT"

  # uninstall
  export STUB_LIST='[{"id":"arms@vobank"},{"id":"fresh-web@vobank"}]'
  it "$fl" --uninstall --dry-run --yes --plugins arms,autopilot
  has '$ claude plugin uninstall arms@vobank --keep-data' && ! has 'uninstall autopilot@vobank' && has 'autopilot is not installed' && [ "$RC" = 0 ]; tcase "$fl" "uninstall removes only installed plugins" $? "rc=$RC $OUT"
  [ -z "$(changes)" ]; tcase "$fl" "uninstall dry run changes nothing" $? "$(changes)"
  it "$fl" --uninstall --purge --dry-run --yes --plugins arms
  has '$ claude plugin uninstall arms@vobank   #' && ! has 'keep-data' && has 'and delete its saved data'; tcase "$fl" "--purge drops --keep-data and says so in the plan" $? "$OUT"
  unset STUB_LIST
  it "$fl" --uninstall --dry-run --yes
  [ "$RC" = 2 ]; tcase "$fl" "--uninstall --yes without --plugins is a usage error (2)" $? "rc=$RC"
  it "$fl" --uninstall --dry-run --yes --plugins arms
  has 'nothing to do' && [ "$RC" = 0 ]; tcase "$fl" "uninstall with nothing installed exits 0" $? "rc=$RC $OUT"

  # bad input
  it "$fl" --dry-run --yes --plugins autopilot,bogus
  [ "$RC" = 2 ] && has "Unknown plugin 'bogus'" && [ ! -s "$ITLOG" ]; tcase "$fl" "bad plugin name: exit 2 before any claude call" $? "rc=$RC $OUT"
  it "$fl" --dry-run --yes --frobnicate
  [ "$RC" = 2 ]; tcase "$fl" "unknown option: exit 2" $? "rc=$RC"
  it "$fl" --dry-run --yes --lang xx
  [ "$RC" = 2 ]; tcase "$fl" "unknown language: exit 2" $? "rc=$RC"
  it "$fl" --dry-run
  [ "$RC" = 2 ] && has 'Use --yes'; tcase "$fl" "no terminal and no --yes: exit 2" $? "rc=$RC $OUT"
  it "$fl" --help
  [ "$RC" = 0 ] && has 'Exit codes' && [ ! -s "$ITLOG" ]; tcase "$fl" "--help documents exit codes, calls nothing" $? "rc=$RC"

  # real run against the stub: commands in order, failure gives exit 1
  it "$fl" --yes --plugins fresh-web,arms
  [ "$RC" = 0 ] && [ "$(changes | tr '\n' '|' | tr -d '\r')" = "plugin marketplace add Vobank/claude-code-autopilot|plugin install fresh-web@vobank|plugin install arms@vobank|" ]; tcase "$fl" "real run issues the commands in order" $? "rc=$RC $(changes)"
  export STUB_FAIL=install; it "$fl" --yes --plugins fresh-web,arms; unset STUB_FAIL
  [ "$RC" = 1 ] && has 'FAILED' && [ "$(grep -c '^plugin install' "$ITLOG")" = 2 ]; tcase "$fl" "a failing install: exit 1, the others still run" $? "rc=$RC $OUT"

  # scope: a project-scope install is updated/removed with --scope project
  export STUB_LIST='[{"id":"autopilot@vobank","scope":"project"},{"id":"arms@vobank","scope":"user"}]' STUB_MKT='[{"name":"vobank","source":"github","repo":"Vobank/claude-code-autopilot"}]'
  it "$fl" --dry-run --yes --plugins autopilot,arms
  has '$ claude plugin update autopilot@vobank --scope project' && has '$ claude plugin update arms@vobank   #'; tcase "$fl" "update passes the install scope (project only)" $? "$OUT"
  it "$fl" --uninstall --dry-run --yes --plugins autopilot
  has '$ claude plugin uninstall autopilot@vobank --scope project --keep-data'; tcase "$fl" "uninstall passes the install scope" $? "$OUT"
  ! has 'points at'; tcase "$fl" "a GitHub vobank marketplace gives no warning" $? "$OUT"
  # repo is compared exactly (case-insensitive), never as a substring
  export STUB_MKT='[{"name":"vobank","source":"github","repo":"vobank/Claude-Code-Autopilot"}]'
  it "$fl" --dry-run --yes --plugins fresh-web
  ! has 'points at'; tcase "$fl" "the repo is matched case-insensitively" $? "$OUT"
  export STUB_MKT='[{"name":"vobank","source":"github","repo":"Vobank/claude-code-autopilot-fork"}]'
  it "$fl" --dry-run --yes --plugins fresh-web
  has "points at Vobank/claude-code-autopilot-fork"; tcase "$fl" "a repo that only contains the name is foreign" $? "$OUT"
  unset STUB_MKT

  # dual scope: one command per scope, the plan lists the scopes
  export STUB_LIST='[{"id":"autopilot@vobank","scope":"user"},{"id":"autopilot@vobank","scope":"project"}]'
  it "$fl" --dry-run --yes --plugins autopilot
  has '$ claude plugin update autopilot@vobank   #' && has '$ claude plugin update autopilot@vobank --scope project' && has '[user, project]'; tcase "$fl" "installed in two scopes: update runs once per scope" $? "$OUT"
  it "$fl" --uninstall --dry-run --yes --plugins autopilot
  has '$ claude plugin uninstall autopilot@vobank --keep-data   #' && has '$ claude plugin uninstall autopilot@vobank --scope project --keep-data'; tcase "$fl" "installed in two scopes: uninstall runs once per scope" $? "$OUT"
  unset STUB_LIST STUB_MKT

  # a local-folder 'vobank' marketplace: warning, kept with --yes (no add)
  export STUB_MKT='[{"name":"vobank","source":"directory","path":"/home/dev/vobank"}]'
  it "$fl" --dry-run --yes --plugins fresh-web
  has "'vobank' points at /home/dev/vobank" && has '$ claude plugin install fresh-web@vobank' && ! has 'marketplace add Vobank/claude-code-autopilot   #' && ! has 'marketplace remove vobank   #' && ! has 'Switch to GitHub' \
    && has 'UNINSTALLS all its plugins' && has '$ claude plugin marketplace remove vobank' && has '$ claude plugin marketplace add Vobank/claude-code-autopilot' && ! has '&&'; tcase "$fl" "local vobank marketplace: warned with the manual commands, kept with --yes" $? "$OUT"
  unset STUB_MKT

  # github fork entry (repo and installLocation, no url): the repo is named, not the install dir
  export STUB_MKT='[{"name":"vobank","source":"github","repo":"x/fork","installLocation":"/home/u/.claude/plugins/marketplaces/vobank"}]'
  it "$fl" --dry-run --yes --plugins fresh-web
  has "'vobank' points at x/fork" && ! has 'points at /home'; tcase "$fl" "a github fork is reported by its repo" $? "$OUT"
  export STUB_LIST='[{"id":"arms@vobank","scope":"user"}]'
  it "$fl" --uninstall --dry-run --yes --plugins arms
  ! has 'points at'; tcase "$fl" "no marketplace warning while uninstalling" $? "$OUT"
  unset STUB_LIST STUB_MKT
  export STUB_LIST='[{"id":"autopilot@vobank","scope":"managed"}]'
  it "$fl" --dry-run --yes --plugins autopilot
  has 'autopilot is managed by your organisation, not touched' && ! has '$ claude plugin update'; tcase "$fl" "managed-scope plugins are not touched" $? "$OUT"
  unset STUB_LIST

  # plugin list failing: stop with exit 1, change nothing
  export STUB_LISTFAIL=1; it "$fl" --yes --plugins fresh-web; unset STUB_LISTFAIL
  [ "$RC" = 1 ] && [ -z "$(changes)" ] && has 'Nothing was changed'; tcase "$fl" "unreadable plugin list: exit 1, nothing changed" $? "rc=$RC $OUT"

  # globbing: a star is not a plugin name
  it "$fl" --dry-run --yes --plugins '*'
  [ "$RC" = 2 ]; tcase "$fl" "a glob in --plugins is a bad name (2)" $? "rc=$RC $OUT"
  it "$fl" --dry-run --yes --plugins autopilot
  [ "$(printf '%s\n' "$OUT" | grep -c '^Plan$')" = 1 ]; tcase "$fl" "the Plan heading is printed once" $? "$OUT"

  # no colour / not a terminal: plain text, no escape codes; NO_COLOR too
  it "$fl" --dry-run --yes --plugins autopilot
  ! printf '%s' "$OUT" | grep -q "$(printf '\033')"; tcase "$fl" "non-TTY output has no escape codes" $? ""
  NO_COLOR=1 it "$fl" --dry-run --yes --plugins autopilot --no-color
  ! printf '%s' "$OUT" | grep -q "$(printf '\033')" && has 'installer v'; tcase "$fl" "NO_COLOR output is plain" $? ""

  # languages
  it "$fl" --dry-run --yes --plugins autopilot --lang ru
  has "Проверка системы" && has '$ claude plugin install autopilot@vobank'; tcase "$fl" "--lang ru" $? "$OUT"
  it "$fl" --dry-run --yes --plugins autopilot --lang de
  has "Systemprüfung" && has '$ claude plugin install autopilot@vobank'; tcase "$fl" "--lang de" $? "$OUT"
  it "$fl" --dry-run --yes --plugins autopilot --lang uk
  has "Перевірка системи" && has '$ claude plugin install autopilot@vobank'; tcase "$fl" "--lang uk" $? "$OUT"
  it "$fl" --dry-run --yes --plugins autopilot --lang uk
  has "Перевірка системи" && has '$ claude plugin install autopilot@vobank'; tcase "$fl" "--lang uk" $? "$OUT"
  it "$fl" --dry-run --yes --plugins autopilot --lang EN
  has "Checking your system"; tcase "$fl" "--lang is case-insensitive" $? "$OUT"
  if [ "$fl" = sh ]; then
    IT_LOCALE=ru_RU.UTF-8 it sh --dry-run --yes --plugins autopilot; IT_LOCALE=
    has "Проверка системы"; tcase sh "language from the locale (ru)" $? "$OUT"
    IT_LOCALE=de_DE.UTF-8 it sh --dry-run --yes --plugins autopilot; IT_LOCALE=
    has "Systemprüfung"; tcase sh "language from the locale (de)" $? "$OUT"
    IT_LOCALE=uk_UA.UTF-8 it sh --dry-run --yes --plugins autopilot; IT_LOCALE=
    has "Перевірка системи"; tcase sh "language from the locale (uk)" $? "$OUT"
    IT_LOCALE=fr_FR.UTF-8 it sh --dry-run --yes --plugins autopilot; IT_LOCALE=
    has "Checking your system"; tcase sh "other locales fall back to en" $? "$OUT"
  fi

  # BSD sed (macOS) reads \n in a replacement as the letter n: a sed shim that refuses GNU-only escapes must not matter
  if [ "$fl" = sh ]; then
    mkdir -p "$IT/bsd"; REALSED="$(command -v sed)"
    cat > "$IT/bsd/sed" <<SED_EOF
#!/bin/sh
for a in "\$@"; do case "\$a" in *'\\n'*) echo "sed: GNU-only escape" >&2; exit 1 ;; esac; done
exec "$REALSED" "\$@"
SED_EOF
    chmod +x "$IT/bsd/sed"
    export STUB_LIST='[{"id":"autopilot@vobank","scope":"user"},{"id":"fresh-web@vobank","scope":"project"},{"id":"autopilot@vobank","scope":"project"}]' STUB_MKT='[{"name":"vobank","source":"github","repo":"Vobank/claude-code-autopilot"}]'
    : > "$ITLOG"; OUT="$(env PATH="$IT/bsd:$STUB:$PATH" STUB_LOG="$ITLOG" LC_ALL=C bash "$REPO/install/install.sh" --dry-run --yes --plugins autopilot,fresh-web </dev/null 2>&1)"; RC=$?
    has '$ claude plugin update autopilot@vobank --scope project' && has '$ claude plugin update fresh-web@vobank --scope project' && ! has 'GNU-only'; tcase sh "scope lookup uses no GNU sed escapes (BSD-like sed)" $? "$OUT"
    unset STUB_LIST STUB_MKT
  fi

  # stdin is never passed on to claude (curl ... | bash -s --)
  if [ "$fl" = sh ]; then
    : > "$ITLOG"; OUT="$(printf 'SECRET\n' | env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" STUB_READ_STDIN=1 LC_ALL=C bash "$REPO/install/install.sh" --yes --plugins fresh-web 2>&1)"; RC=$?
    ! grep -q 'SECRET' "$ITLOG" && grep -q '^plugin install fresh-web@vobank' "$ITLOG"; tcase sh "claude never receives the installer's stdin" $? "$(cat "$ITLOG")"
    # interactive marketplace choice (numbered prompts): preset 1, then 1 = keep, then confirm. There is no switch option.
    export STUB_MKT='[{"name":"vobank","source":"directory","path":"/home/dev/vobank"}]'
    : > "$ITLOG"; OUT="$(printf '1\n1\n\n' | env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" LC_ALL=C bash "$REPO/install/install.sh" --simple 2>&1)"; RC=$?
    [ "$(changes | tr '\n' '|')" = "plugin install autopilot@vobank|plugin install autopilot-panel@vobank|plugin install fresh-web@vobank|" ] && ! has 'Switch to GitHub'; tcase sh "interactive: keep the local marketplace (no switch, no remove, no add)" $? "rc=$RC $(changes)"
    : > "$ITLOG"; OUT="$(printf '1\n2\n' | env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" LC_ALL=C bash "$REPO/install/install.sh" --simple 2>&1)"; RC=$?
    [ "$RC" = 130 ] && [ -z "$(changes)" ]; tcase sh "interactive: cancel at the marketplace question (130)" $? "rc=$RC $(changes)"
    unset STUB_MKT
  fi

  # numbered fallback: piped answers: preset 3 (Custom), toggle 4 (fresh-web off... on), confirm
  if [ "$fl" = sh ]; then
    OUT="$(printf '3\n3 4\n\n' | env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" LC_ALL=C bash "$REPO/install/install.sh" --simple --dry-run 2>&1)"; RC=$?
    has 'plugin install autopilot-remote@vobank' && ! has 'plugin install fresh-web@vobank' && has 'plugin install autopilot@vobank' && [ "$RC" = 0 ]; tcase sh "numbered prompts (--simple) toggle plugins" $? "rc=$RC $OUT"
  fi
done

# PowerShell: the documented one-liner with a BOM-prefixed text (as irm returns it), CamelCase flags, no leaked names
if [ -n "$PSH" ]; then
  cat > "$IT/oneliner.ps1" <<'PS_EOF'
param($File)
$text = [char]0xFEFF + [IO.File]::ReadAllText($File)
& ([scriptblock]::Create($text.TrimStart([char]0xFEFF))) --dry-run --yes --plugins autopilot
$leak = @(Get-Command Show-Header, Invoke-Installer, T -ErrorAction SilentlyContinue).Count + @(Get-Variable Market, S, Z -ErrorAction SilentlyContinue).Count
Write-Host "LEAKED=$leak"
& ([scriptblock]::Create($text.TrimStart([char]0xFEFF))) -DryRun -Yes -Plugins fresh-web -NoColor -Lang de
PS_EOF
  f="$REPO/install/install.ps1"; o="$IT/oneliner.ps1"; [ "$IT_WIN" = 1 ] && { f="$(cygpath -w "$f")"; o="$(cygpath -w "$o")"; }
  OUT="$(env PATH="$STUB:$PATH" STUB_LOG="$ITLOG" "$PSH" -NoProfile -ExecutionPolicy Bypass -File "$o" "$f" </dev/null 2>&1 | tr -d '\r')"
  has '$ claude plugin install autopilot@vobank' && has 'LEAKED=0' && has '$ claude plugin install fresh-web@vobank' && has 'Systemprüfung'; tcase ps "one-liner with a BOM, CamelCase flags, no leaked names" $? "$OUT"
fi

# uninstall removes the phone server's login autostart (autopilot-remote --autostart on), and only that: fake reg,
# launchctl and systemctl on PATH, a temporary HOME, the platform forced with AUTOPILOT_INSTALL_OS (sh flavour).
RA="$IT/autostart"; RASH="$RA/bin"; rm -rf "$RA"; mkdir -p "$RASH"
cat > "$RASH/reg" <<'SH_EOF'
#!/bin/sh
# fake reg: state file REG_STATE holds "name|data" lines; every call is logged
echo "reg $*" >> "$SHIM_LOG"
KEY='HKCU\Software\Microsoft\Windows\CurrentVersion\Run'
[ "$2" = "$KEY" ] || exit 1
name="$4"
case "$1" in
  query) l="$(grep "^$name|" "$REG_STATE" 2>/dev/null)" || exit 1; printf '\n%s\n    %s    REG_SZ    %s\n' "$KEY" "$name" "${l#*|}"; exit 0 ;;
  delete) grep -q "^$name|" "$REG_STATE" 2>/dev/null || exit 1; grep -v "^$name|" "$REG_STATE" > "$REG_STATE.n"; mv "$REG_STATE.n" "$REG_STATE"; exit 0 ;;
esac
exit 1
SH_EOF
for c in launchctl systemctl; do printf '#!/bin/sh\necho "%s $*" >> "$SHIM_LOG"\nexit 0\n' "$c" > "$RASH/$c"; done
chmod +x "$RASH/reg" "$RASH/launchctl" "$RASH/systemctl"
[ "$IT_WIN" = 1 ] && printf '@bash "%%~dp0reg" %%*\r\n' > "$RASH/reg.cmd"
RA_CMD='"C:\py\pythonw.exe" "C:\cache\autopilot-remote\server\autopilot_remote.py" --no-browser'
# ra_run <flavour> <os> <installer args...>: runs the installer with HOME=$RA/home and the shims first on PATH
ra_run() {
  local fl="$1" os="$2" oh="$HOME"; shift 2
  : > "$RA/shim.log"; export HOME="$RA/home" SHIM_LOG="$RA/shim.log" REG_STATE="$RA/reg.state" AUTOPILOT_INSTALL_OS="$os"
  PATH="$RASH:$PATH" it "$fl" "$@"
  export HOME="$oh"; unset SHIM_LOG REG_STATE AUTOPILOT_INSTALL_OS
}
ra_seed() { # our entries plus unrelated ones, for linux, macos and windows
  rm -rf "$RA/home"; mkdir -p "$RA/home/.config/systemd/user" "$RA/home/.config/autostart" "$RA/home/Library/LaunchAgents"
  H="$RA/home"
  printf '[Service]\nExecStart=/usr/bin/python3 /c/autopilot_remote.py --no-browser\n' > "$H/.config/systemd/user/autopilot-remote.service"
  printf '[Desktop Entry]\nExec=/usr/bin/python3 /c/autopilot_remote.py --no-browser\n' > "$H/.config/autostart/autopilot-remote.desktop"
  printf '[Service]\nExecStart=/usr/bin/other\n' > "$H/.config/systemd/user/other.service"
  printf '[Desktop Entry]\nExec=other\n' > "$H/.config/autostart/other.desktop"
  printf '<plist><string>/c/autopilot_remote.py</string></plist>\n' > "$H/Library/LaunchAgents/com.vobank.autopilot-remote.plist"
  printf '<plist><string>other</string></plist>\n' > "$H/Library/LaunchAgents/com.example.other.plist"
  printf 'VobankAutopilotRemote|%s\nOtherApp|"C:\\other\\app.exe"\n' "$RA_CMD" > "$RA/reg.state"
}
export STUB_LIST='[{"id":"autopilot-remote@vobank"},{"id":"arms@vobank"}]'
ra_seed
ra_run sh linux --uninstall --yes --plugins autopilot-remote
[ "$RC" = 0 ] && [ ! -e "$H/.config/systemd/user/autopilot-remote.service" ] && [ ! -e "$H/.config/autostart/autopilot-remote.desktop" ] \
  && grep -qx 'systemctl --user disable autopilot-remote.service' "$RA/shim.log"; tcase sh "uninstall removes the phone server's systemd unit and XDG entry" $? "rc=$RC $OUT $(cat "$RA/shim.log")"
[ -f "$H/.config/systemd/user/other.service" ] && [ -f "$H/.config/autostart/other.desktop" ] && [ -f "$H/Library/LaunchAgents/com.vobank.autopilot-remote.plist" ]; tcase sh "linux uninstall leaves unrelated and other-platform entries" $? "$(ls -R "$H")"
ra_run sh linux --uninstall --yes --plugins autopilot-remote
[ "$RC" = 0 ] && ! grep -q systemctl "$RA/shim.log" && ! has 'login autostart'; tcase sh "a missing autostart entry is no error" $? "rc=$RC $OUT"
ra_seed; printf '[Service]\nExecStart=/usr/bin/mine\n' > "$H/.config/systemd/user/autopilot-remote.service"
ra_run sh linux --uninstall --yes --plugins autopilot-remote
[ -f "$H/.config/systemd/user/autopilot-remote.service" ] && ! grep -q systemctl "$RA/shim.log"; tcase sh "a unit of that name that does not run autopilot_remote.py is kept" $? "$OUT"
ra_seed
ra_run sh linux --uninstall --yes --plugins arms
[ -f "$H/.config/systemd/user/autopilot-remote.service" ] && ! grep -q systemctl "$RA/shim.log"; tcase sh "uninstalling other plugins leaves the autostart alone" $? "$OUT"
ra_run sh linux --uninstall --dry-run --yes --plugins autopilot-remote
[ -f "$H/.config/systemd/user/autopilot-remote.service" ] && [ -f "$H/.config/autostart/autopilot-remote.desktop" ] && ! grep -q systemctl "$RA/shim.log" \
  && has '$ systemctl --user disable autopilot-remote.service'; tcase sh "dry run lists the autostart removal and changes nothing" $? "$OUT"
ra_run sh macos --uninstall --yes --plugins autopilot-remote
[ ! -e "$H/Library/LaunchAgents/com.vobank.autopilot-remote.plist" ] && [ -f "$H/Library/LaunchAgents/com.example.other.plist" ] \
  && grep -q "^launchctl unload -w .*com.vobank.autopilot-remote.plist" "$RA/shim.log" && [ -f "$H/.config/systemd/user/autopilot-remote.service" ]; tcase sh "macOS: our LaunchAgent is unloaded and removed, others stay" $? "$OUT $(cat "$RA/shim.log")"
ra_run sh macos --uninstall --yes --plugins autopilot-remote
[ "$RC" = 0 ] && ! grep -q launchctl "$RA/shim.log"; tcase sh "macOS: missing LaunchAgent is no error" $? "rc=$RC $OUT"
ra_seed
ra_run sh windows --uninstall --yes --plugins autopilot-remote
! grep -q '^VobankAutopilotRemote|' "$RA/reg.state" && grep -q '^OtherApp|' "$RA/reg.state" && [ "$RC" = 0 ] && has 'login autostart'; tcase sh "Windows: only the VobankAutopilotRemote Run value is deleted" $? "rc=$RC $OUT $(cat "$RA/reg.state")"
ra_run sh windows --uninstall --yes --plugins autopilot-remote
[ "$RC" = 0 ] && ! grep -q '^reg delete' "$RA/shim.log"; tcase sh "Windows: a missing Run value is no error" $? "rc=$RC $OUT"
printf 'VobankAutopilotRemote|"C:\\mine\\tool.exe"\n' > "$RA/reg.state"
ra_run sh windows --uninstall --yes --plugins autopilot-remote
grep -q '^VobankAutopilotRemote|' "$RA/reg.state" && ! grep -q '^reg delete' "$RA/shim.log"; tcase sh "Windows: a same-named value that does not run autopilot_remote.py is kept" $? "$OUT"
if [ -n "$PSH" ] && [ "$IT_WIN" = 1 ]; then
  ra_seed
  ra_run ps x --uninstall --yes --plugins autopilot-remote
  ! grep -q '^VobankAutopilotRemote|' "$RA/reg.state" && grep -q '^OtherApp|' "$RA/reg.state" && [ "$RC" = 0 ] && has 'login autostart'; tcase ps "Windows: only the VobankAutopilotRemote Run value is deleted" $? "rc=$RC $OUT $(cat "$RA/reg.state")"
  ra_run ps x --uninstall --yes --plugins autopilot-remote
  [ "$RC" = 0 ] && ! grep -q '^reg delete' "$RA/shim.log"; tcase ps "Windows: a missing Run value is no error" $? "rc=$RC $OUT"
  ra_seed
  ra_run ps x --uninstall --dry-run --yes --plugins autopilot-remote
  grep -q '^VobankAutopilotRemote|' "$RA/reg.state" && ! grep -q '^reg delete' "$RA/shim.log" && has 'reg delete HKCU'; tcase ps "dry run lists the Run value removal and changes nothing" $? "$OUT"
fi
unset STUB_LIST

# uninstalling autopilot also fixes the status line it registered in settings.json (the rule of references/uninstall.md):
# ours is restored from the -orig file or removed, a foreign one and everything else stay as they are; --dry-run changes nothing.
# CLAUDE_CONFIG_DIR points at a temporary config directory; the user's real one is never read.
SLD="$IT/statusline"
sl_seed() { # $1 = statusLine command (JSON text) or "" for none; $2 = orig file text or "" for none
  rm -rf "$SLD"; mkdir -p "$SLD/cfg/hooks"
  if [ -n "$1" ]; then printf '{\n  "model": "opus",\n  "statusLine": {\n    "type": "command",\n    "command": %s\n  },\n  "env": {\n    "A": "\xc3\xa9"\n  }\n}\n' "$1" > "$SLD/cfg/settings.json"
  else printf '{\n  "model": "opus"\n}\n' > "$SLD/cfg/settings.json"; fi
  [ -n "$2" ] && printf '%s' "$2" > "$SLD/cfg/hooks/autopilot-statusline-orig.sh"
  cp "$SLD/cfg/settings.json" "$SLD/before.json"
}
sl_run() { # <flavour> <extra args...>
  local fl="$1"; shift
  export CLAUDE_CONFIG_DIR="$SLD/cfg" STUB_LIST='[{"id":"autopilot@vobank","scope":"user"}]'
  it "$fl" --uninstall --yes --plugins autopilot "$@"
  unset CLAUDE_CONFIG_DIR STUB_LIST
}
SL_OURS='"bash \"$HOME/.claude/hooks/autopilot-statusline.sh\""'
for fl in $flavours; do
  sl_seed "$SL_OURS" ""; sl_run "$fl"
  printf '{\n  "model": "opus",\n  "env": {\n    "A": "\xc3\xa9"\n  }\n}\n' > "$SLD/want.json"
  [ "$RC" = 0 ] && cmp -s "$SLD/cfg/settings.json" "$SLD/want.json" && has "autopilot's line removed"; tcase "$fl" "uninstall removes autopilot's status line and keeps the rest of settings.json as it was" $? "rc=$RC $OUT $(cat "$SLD/cfg/settings.json")"
  sl_seed "$SL_OURS" 'bash "/x/my line.sh"'; sl_run "$fl"
  printf '{\n  "model": "opus",\n  "statusLine": {\n    "type": "command",\n    "command": "bash \\"/x/my line.sh\\""\n  },\n  "env": {\n    "A": "\xc3\xa9"\n  }\n}\n' > "$SLD/want.json"
  [ "$RC" = 0 ] && cmp -s "$SLD/cfg/settings.json" "$SLD/want.json" && has "your original line is back"; tcase "$fl" "uninstall restores the user's own status line from the -orig file" $? "rc=$RC $OUT $(cat "$SLD/cfg/settings.json")"
  sl_seed '"bash /home/me/mine.sh"' 'bash "/x/other.sh"'; sl_run "$fl"
  [ "$RC" = 0 ] && cmp -s "$SLD/cfg/settings.json" "$SLD/before.json" && ! has "Status line"; tcase "$fl" "a status line that is not autopilot's is left alone (even with an -orig file)" $? "rc=$RC $OUT"
  sl_seed "$SL_OURS" 'bash "/x/my line.sh"'; sl_run "$fl" --dry-run
  [ "$RC" = 0 ] && cmp -s "$SLD/cfg/settings.json" "$SLD/before.json" && has "Would put your original status line back"; tcase "$fl" "dry run reports the status line change and changes nothing" $? "rc=$RC $OUT"
done
sl_seed "$SL_OURS" ""; export CLAUDE_CONFIG_DIR="$SLD/cfg" STUB_LIST='[{"id":"arms@vobank"}]'; it sh --uninstall --yes --plugins arms; unset CLAUDE_CONFIG_DIR STUB_LIST
cmp -s "$SLD/cfg/settings.json" "$SLD/before.json"; tcase sh "uninstalling another plugin leaves the status line alone" $? "$OUT"
sl_seed '{"x":' ""; printf '{ broken' > "$SLD/cfg/settings.json"; cp "$SLD/cfg/settings.json" "$SLD/before.json"; sl_run sh
[ "$RC" = 0 ] && cmp -s "$SLD/cfg/settings.json" "$SLD/before.json" && has "not valid JSON"; tcase sh "an unreadable settings.json is not touched" $? "rc=$RC $OUT"

# uninstalling autopilot-remote stops the server it started, through the launcher's own --stop (found via installPath)
SRV="$IT/srv"; rm -rf "$SRV"; mkdir -p "$SRV/plug/launcher"
printf '#!/bin/sh\necho "launcher $*" >> "%s/calls.log"\n' "$SRV" > "$SRV/plug/launcher/autopilot-remote"
printf '@bash "%%~dp0autopilot-remote" %%*\r\n' > "$SRV/plug/launcher/autopilot-remote.cmd"
SRVP="$SRV/plug"; [ "$IT_WIN" = 1 ] && SRVP="$(cygpath -m "$SRV/plug")"
: > "$SRV/calls.log"
STUB_LIST="[{\"id\":\"autopilot-remote@vobank\",\"scope\":\"user\",\"installPath\":\"$SRVP\"}]" it sh --uninstall --dry-run --yes --plugins autopilot-remote
[ "$RC" = 0 ] && [ ! -s "$SRV/calls.log" ] && has "autopilot-remote --stop"; tcase sh "dry run lists the server stop and runs nothing" $? "rc=$RC $OUT"
STUB_LIST="[{\"id\":\"autopilot-remote@vobank\",\"scope\":\"user\",\"installPath\":\"$SRVP\"}]" it sh --uninstall --yes --plugins autopilot-remote
grep -qx 'launcher --stop' "$SRV/calls.log"; tcase sh "uninstall stops the phone server with the launcher's --stop" $? "rc=$RC $OUT $(cat "$SRV/calls.log")"

# the installer's only writes outside the claude commands: the autostart entries and autopilot's status line (settings.json)
grep -Eq 'curl|wget|Invoke-WebRequest|Invoke-RestMethod|\birm\b|DownloadString' "$REPO/install/install.sh" "$REPO/install/install.ps1" \
  && bad "installer downloads nothing" "network call found" || ok "installer downloads nothing"
[ "$(head -c 3 "$REPO/install/install.ps1")" = "$(printf '\357\273\277')" ] && ok "install.ps1 has a UTF-8 BOM (PowerShell 5.1)" || bad "install.ps1 BOM" "missing"

# install.cmd and uninstall.cmd (Windows double-click launchers): only where cmd.exe exists
if command -v cmd.exe >/dev/null 2>&1; then
  CMDF="$(cygpath -w "$REPO/install/install.cmd" 2>/dev/null)"
  if [ -n "$CMDF" ]; then
    o="$(echo | PATH="$STUB:$PATH" cmd.exe //c "$CMDF" --bogus 2>&1)"; rc=$?
    [ "$rc" = 2 ] && printf '%s' "$o" | grep -qF "Invalid options" && ok "install.cmd: bad option -> exit 2 with a plain message" || bad "install.cmd bad option" "rc=$rc"
    TD="$(mktemp -d)"; cp "$REPO/install/install.cmd" "$TD/"
    o="$(echo | cmd.exe //c "$(cygpath -w "$TD/install.cmd")" 2>&1)"; rc=$?
    [ "$rc" = 2 ] && printf '%s' "$o" | grep -qF "install.ps1 was not found" && ok "install.cmd: missing install.ps1 -> exit 2" || bad "install.cmd missing ps1" "rc=$rc"
    rm -rf "$TD"
    # uninstall.cmd: runs install.ps1 --uninstall, keeps the data, refuses --purge in any spelling
    UCMDF="$(cygpath -w "$REPO/install/uninstall.cmd")"
    o="$(echo | env PATH="$STUB:$PATH" STUB_LIST='[{"id":"arms@vobank"}]' cmd.exe //c "$UCMDF" --dry-run --yes --plugins arms 2>&1)"; rc=$?
    [ "$rc" = 0 ] && printf '%s' "$o" | grep -qF '$ claude plugin uninstall arms@vobank --keep-data' && ok "uninstall.cmd: runs --uninstall and keeps the data" || bad "uninstall.cmd --uninstall" "rc=$rc $o"
    for pg in --purge -PURGE --purge=1; do
      o="$(echo | PATH="$STUB:$PATH" cmd.exe //c "$UCMDF" --dry-run --yes --plugins arms "$pg" 2>&1)"; rc=$?
      [ "$rc" = 2 ] && printf '%s' "$o" | grep -qF "does not accept --purge" && ok "uninstall.cmd: $pg is refused" || bad "uninstall.cmd $pg" "rc=$rc $o"
    done
    TD="$(mktemp -d)"; cp "$REPO/install/uninstall.cmd" "$TD/"
    o="$(echo | cmd.exe //c "$(cygpath -w "$TD/uninstall.cmd")" 2>&1)"; rc=$?
    [ "$rc" = 2 ] && printf '%s' "$o" | grep -qF "install.ps1 was not found next to uninstall.cmd" && ok "uninstall.cmd: missing install.ps1 -> exit 2" || bad "uninstall.cmd missing ps1" "rc=$rc"
    rm -rf "$TD"
    UCMD="$(cygpath -w "$REPO/install/uninstall.cmd")"
    for pv in --purge -PURGE --purge=1; do
      o="$(echo | cmd.exe //c "$UCMD" --yes --plugins autopilot "$pv" 2>&1)"; rc=$?
      [ "$rc" = 2 ] && printf '%s' "$o" | grep -qF "does not accept --purge" && ok "uninstall.cmd refuses $pv (data is always kept)" || bad "uninstall.cmd $pv" "rc=$rc"
    done
    TD="$(mktemp -d)"; cp "$REPO/install/uninstall.cmd" "$TD/"
    o="$(echo | cmd.exe //c "$(cygpath -w "$TD/uninstall.cmd")" 2>&1)"; rc=$?
    [ "$rc" = 2 ] && printf '%s' "$o" | grep -qF "install.ps1 was not found next to uninstall.cmd" && ok "uninstall.cmd: missing install.ps1 -> exit 2" || bad "uninstall.cmd missing ps1" "rc=$rc"
    rm -rf "$TD"
  fi
fi
