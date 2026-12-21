@echo off
rem Usage: vault-get KEY_NAME
if "%~1"=="" (echo usage: vault-get KEY_NAME 1>&2 & exit /b 2)
"%~dp0sops.exe" -d --extract "[\"%~1\"]" "%USERPROFILE%\.claude\secrets\vault.sops.yaml"
