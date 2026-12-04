@echo off
rem Starts the autopilot-remote server on Windows: prefers the py launcher, then python.
where py >nul 2>nul && (py -3 "%~dp0..\server\autopilot_remote.py" %* & exit /b)
python "%~dp0..\server\autopilot_remote.py" %*
