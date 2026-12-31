@echo off
cd /d "%~dp0"
py -3.13 usb_start.py %*
pause
