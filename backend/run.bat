@echo off
REM Starts the OOTD backend without needing to activate the venv.
cd /d "%~dp0"
venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0
