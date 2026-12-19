@echo off
setlocal
set "engine=%LOCALAPPDATA%\Programs\Godot-4.8\Godot_v4.8-stable_win64.exe"
if not exist "%engine%" set "engine=godot.exe"
start "" "%engine%" --path "%~dp0."
