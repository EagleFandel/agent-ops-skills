@echo off
rem Usage: vault-run COMMAND [ARGS...]
setlocal
if "%~1"=="" (echo usage: vault-run COMMAND [ARGS...] 1>&2 & exit /b 2)
"%~dp0sops.exe" exec-env "%USERPROFILE%\.claude\secrets\vault.sops.yaml" "%*"
