@echo off
cd /d "%~dp0"
if exist "flutter_app\build\windows\x64\runner\Release\explorons_mali.exe" (
  start "" "flutter_app\build\windows\x64\runner\Release\explorons_mali.exe"
) else (
  echo Compilez depuis flutter_app : flutter build windows --release
  pause
)
