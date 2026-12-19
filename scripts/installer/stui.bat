@echo off
set NO_ANIMATIONS=1
where wt >nul 2>nul
if "%ERRORLEVEL%"=="0" (
    wt --title Selfactor TUI cmd /k "%~dp0stui.exe"
) else (
    "%~dp0stui.exe"
)
