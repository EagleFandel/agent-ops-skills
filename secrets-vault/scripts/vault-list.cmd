@echo off
rem List key names only (never values).
for /f "usebackq tokens=1 delims==" %%A in (`"%~dp0sops.exe" -d --output-type dotenv "%USERPROFILE%\.claude\secrets\vault.sops.yaml"`) do echo %%A
