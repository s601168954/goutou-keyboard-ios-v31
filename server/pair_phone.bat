@echo off
chcp 65001 >nul
python "%~dp0goutou_brain_server.py" --pair %*
pause
