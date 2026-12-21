---
name: secrets-vault
description: Use when a task needs a stored credential, API key, server login, or any ops/API-call secret — read, list, run with, or add/rotate a value in the SOPS + age encrypted vault. Also triggers on 密钥 / API key / 凭据 / vault / 存 key / 取 key. Skip when the secret is already in an environment variable or a tool-native credential store (gh, ssh-agent, cloud CLI profiles).
---

# Secrets Vault

One SOPS + age encrypted file holds every API key, server login, and ops credential. Agents read values through small wrappers that never echo them to a terminal, a log, or the conversation.

- The vault is a single encrypted YAML file (`vault.sops.yaml`) whose recipients are the age public keys of each machine allowed to decrypt it.
- Secrets are injected into a process environment (`vault-run` / `sops exec-env`) or fetched one at a time and piped into the consumer (`vault-get`). They are never written to plaintext `.env`, `.npmrc`, or any git-tracked file.
- Rule of thumb for what belongs in the vault: **reusable, cross-project credentials** — provider API keys, cloud accounts, server logins, shared tokens. A project's own local config (its JWT secret, its database password, its service-role key) stays in that project's `.env`; do not copy it into the global vault.

## Layout

| Item | Path |
|---|---|
| Encrypted vault | `~/.claude/secrets/vault.sops.yaml` |
| SOPS config (recipients) | `~/.claude/secrets/.sops.yaml` |
| age private key | `%APPDATA%\sops\age\keys.txt` (Windows), `~/.config/sops/age/keys.txt` (Linux/macOS) |
| Wrappers | `~/bin/vault-get`, `vault-list`, `vault-run`, `vault-edit` (`.cmd` twins on Windows) |

## Commands

| Task | Command |
|---|---|
| Read one value | `vault-get <KEY>` |
| List key names only | `vault-list` |
| Run a command with every key in its environment | `vault-run <command>` |
| Edit the vault in `$EDITOR` | `vault-edit` |

- On Windows, `sops exec-env` needs the command as one string with an absolute executable path, for example `vault-run.cmd "C:\Windows\System32\cmd.exe /c echo %MY_KEY%"`; a bare `cmd /c ...` gets mis-split. On Linux/macOS the wrappers take a normal command: `vault-run sh -c 'echo "$MY_KEY"'`.
- When the vault is shared between machines, copy the ciphertext (`vault.sops.yaml` is safe to copy) after every edit. Never copy the age private key.

## Adding, updating, rotating

- Add or update a key without putting the value in the command line or shell history:

```sh
printf '%s' '"<json-escaped-value>"' | sops set vault.sops.yaml '["KEY_NAME"]' --value-stdin
```

- `--value-stdin` takes a JSON-encoded string (so the value needs its surrounding double quotes). The value never appears in the process list.
- Rotate: update the value in the vault, sync the ciphertext, then change the credential at the provider. If a secret was pasted into chat or a log, treat it as exposed and rotate it.
- Adding a new machine: generate an age key on it (`age-keygen -o <path>`), add the public key to `.sops.yaml` recipients, then run `sops updatekeys vault.sops.yaml` so both machines can decrypt.

## Hard rules

- Never echo, print, log, or paste a secret value into chat, a command argument, a commit, or a file that is not the vault.
- Never put secrets in `CLAUDE.md`, `AGENTS.md`, skill files, memory, `.mcp.json`, or git-tracked files.
- Never open or print the age private key. It is the one file that must never leave its machine.
- If a task needs a credential that is not in the vault, ask the user to add it (or provide a one-off injection method); do not create a plaintext store.
- Do not read `.env`, `~/.ssh` private keys, `~/.aws`, or `~/.config/gh` files to obtain a secret — use `gh`, SSH agent, or the vault.

## Machine-specific notes

Fill these in for your own setup (kept out of the generic skill on purpose):

- Vault location, vault sync command, wrapper install path.
- Windows: `sops.exe` finds the age key automatically at `%APPDATA%\sops\age\keys.txt`.
- Linux: a bare `sops -d` needs `SOPS_AGE_KEY_FILE` set to the age key path; the wrappers can set it.
