@echo off
rem Double-click launcher that removes Vobank plugins with install.ps1 (Windows).
rem Runs "install.ps1 --uninstall" from this folder, so you choose among the installed plugins; the execution
rem policy is bypassed for this run only. The plugins' saved options and data are always kept: --purge is refused.
rem To delete that data too, run install.ps1 --uninstall --purge yourself.
rem Other options are passed through, for example:  uninstall.cmd --dry-run
rem The exit code is the installer's: 0 ok, 1 a claude command failed, 2 bad usage,
rem 3 Claude Code not found, 130 cancelled.

setlocal
set "PS1=%~dp0install.ps1"

if not exist "%PS1%" (
    echo.
    echo [ERROR] install.ps1 was not found next to uninstall.cmd.
    echo         Keep both files in the same folder and run uninstall.cmd again.
    echo.
    pause
    exit /b 2
)

rem Refuse --purge in every spelling install.ps1 accepts: --purge, -PURGE, --purge=1, "--purge=1".
rem ARG starts with "." so it is never empty. SHIFT does not change %%*: all the options still reach install.ps1.
:scan
if [%1]==[] goto run
set "ARG=.%~1"
if /i "%ARG%"==".--purge" goto purge
if /i "%ARG%"==".-purge" goto purge
if /i "%ARG:~0,9%"==".--purge=" goto purge
if /i "%ARG:~0,8%"==".-purge=" goto purge
shift
goto scan

:purge
echo.
echo [ERROR] uninstall.cmd always keeps the plugins' saved data, so it does not accept --purge.
echo         To delete that data too, run:
echo         powershell -ExecutionPolicy Bypass -File "%PS1%" --uninstall --purge
echo.
pause
exit /b 2

:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" --uninstall %*
set "RC=%ERRORLEVEL%"

rem Any non-zero code counts as a failure (this also catches negative codes, which "if errorlevel 1" misses).
set "MSG="
if not "%RC%"=="0" set "MSG=[ERROR] The uninstaller stopped with exit code %RC%. Read the messages above."
if "%RC%"=="1" set "MSG=[ERROR] A claude command failed. Read the messages above, fix the cause and run uninstall.cmd again."
if "%RC%"=="2" set "MSG=[ERROR] Invalid options. To list the options, run:  uninstall.cmd --help"
if "%RC%"=="3" set "MSG=[ERROR] Claude Code was not found, so no plugin could be removed."
if "%RC%"=="130" set "MSG=Removal cancelled, nothing was changed."
if "%RC%"=="9009" set "MSG=[ERROR] Windows PowerShell was not found, so the uninstaller could not start."
if defined MSG echo.
if defined MSG echo %MSG%

echo.
pause
exit /b %RC%
