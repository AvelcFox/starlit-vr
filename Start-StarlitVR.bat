@echo off
title StarlitVR Companion Server
cd /d "%~dp0"
start "" "http://localhost:8080/host"
".venv\Scripts\python.exe" -m server.main
pause
