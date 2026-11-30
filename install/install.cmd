@echo off
rem Double-click launcher for install.ps1 (Windows).
rem Runs install.ps1 from this folder; the execution policy is bypassed for this run only.
rem Options are passed through, for example:  install.cmd --dry-run
rem The exit code is the installer's: 0 ok, 1 a claude command failed, 2 bad usage,
rem 3 Claude Code not found, 130 cancelled.

setlocal
set "PS1=%~dp0install.ps1"

if not exist "%PS1%" (
    echo.
    echo [ERROR] install.ps1 was not found next to install.cmd.
    echo         Keep both files in the same folder and run install.cmd again.
    echo.
    pause
    exit /b 2
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
set "RC=%ERRORLEVEL%"

rem Any non-zero code counts as a failure (this also catches negative codes, which "if errorlevel 1" misses).
set "MSG="
if not "%RC%"=="0" set "MSG=[ERROR] The installer stopped with exit code %RC%. Read the messages above."
if "%RC%"=="1" set "MSG=[ERROR] A claude command failed. Read the messages above, fix the cause and run install.cmd again."
if "%RC%"=="2" set "MSG=[ERROR] Invalid options. To list the options, run:  install.cmd --help"
if "%RC%"=="3" set "MSG=[ERROR] Claude Code was not found. Install it from https://docs.claude.com/en/docs/claude-code/setup and run install.cmd again."
if "%RC%"=="130" set "MSG=Installation cancelled."
if "%RC%"=="9009" set "MSG=[ERROR] Windows PowerShell was not found, so the installer could not start."
if defined MSG echo.
if defined MSG echo %MSG%

echo.
pause
exit /b %RC%
