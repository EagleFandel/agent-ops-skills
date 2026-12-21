@echo off
rem Open the encrypted vault in %EDITOR% and re-encrypt on save.
"%~dp0sops.exe" "%USERPROFILE%\.claude\secrets\vault.sops.yaml"
