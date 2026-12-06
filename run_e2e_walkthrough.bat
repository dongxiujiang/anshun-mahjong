@echo off
chcp 65001 >nul
cd /d "%~dp0"
python -X utf8 "%~dp0remake\tools\e2e_player_walkthrough.py" --menu
echo.
pause
