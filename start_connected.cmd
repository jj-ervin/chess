@echo off
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" (
  echo Python environment is missing. Run the Setup commands in README.md.
  pause
  exit /b 1
)
".venv\Scripts\python.exe" connected.py
pause
