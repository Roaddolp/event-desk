@echo off
cd /d "%~dp0"
title Event Desk - Weekly Dashboard
echo Preview: http://127.0.0.1:4190/
echo Keep this terminal open. Ctrl+C stops the server.
npm run dev
pause
