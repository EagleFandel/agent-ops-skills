---
name: remote-exec
description: Use when a task can run on a remote node instead of the local machine — builds, tests, dependency installs, containers, dev/preview servers, batch jobs, or rebuildable caches. Routes work to a primary remote node first (a home NAS or build box), a cloud server when the primary is not suitable, and local only for tasks that genuinely need the local OS, hardware, or GPU. Also triggers on remote execution / offload build / 远程执行.
---

# Remote Exec

Agent-facing contract for dispatching work to a remote execution node instead of the local machine. A remote node is not a replacement for the local editor, AI client, GPU, or hardware-debugging tools.

This skill reads its site-specific values from a config file so the contract stays portable. Copy `config.example.yaml` to `config.yaml` next to this file and fill in your own hosts and paths; `config.yaml` is git-ignored.

## Default routing

Any task that can run remotely runs on the primary node first. Keep local only what genuinely needs the local OS, local hardware, or the local GPU.

| Task | Location | Why |
|---|---|---|
| Builds, compilation, packaging | Primary node | CPU/storage-heavy work should not consume the local disk |
| Tests, CI-like checks, scripts | Primary node | Reproducible execution, outputs returned as needed |
| Dependency installs and package caches | Primary node | Rebuildable and large |
| Containers, images, long-running dev services | Primary node | Keeps large image layers off the local disk |
| Dev servers and static previews | Primary node | Serve from the workspace; open via the node's LAN address |
| Model/data caches not needing local GPU | Primary node | Keep large files off the local disk |
| Batch processing of data already on the node | Primary node | Avoid copying data back and forth |
| Cloud-only workloads (public IP, cloud services) | Cloud server | Use when the primary node is not suitable |
| GPU inference/training | Local | Needs the local GPU |

Keep local: GUI apps and OS-only tooling; hardware flashing, serial/USB debugging, device drivers; GPU inference/training; personal documents that live only in local user dirs; tasks whose local-only dependencies cannot reasonably be reproduced on the remote node.

## Connectivity and fallback

Before dispatching, verify the configured host alias:

```sh
ssh -o ConnectTimeout=5 <host-alias> "echo ok"
```

Expected output is `ok`. If it fails, report the host, user, and error type; do not retry in a loop. When the primary node is unreachable (for example the laptop is away from home), fall back to the cloud server or local execution and note the fallback in the result; do not block.

## Paths and workspace

All work lives on the node's **data volume**, never the root/system disk. Check free space with `df -h <workspace-root>` instead of trusting a fixed number.

Workspace root: `<workspace-root>` (owned by the SSH user).

| Path | Purpose |
|---|---|
| `<workspace-root>/caches` | Rebuildable caches; per-tool subdirectories |
| `<workspace-root>/builds` | Persistent project mirrors and build outputs |
| `<workspace-root>/tests` | Test outputs and logs |
| `<workspace-root>/tmp` | Short-lived task files |
| `<workspace-root>/tools` | Standalone runtimes |

Task directory format: `<top-level>/<YYYYMMDD>-<short-name>-<8-char-random-suffix>`, where `<top-level>` is one of `tmp`, `tests`, `builds`, `caches`. Use 8 lowercase hex chars for the suffix.

Choose the destination:
- Persistent project work (repeated builds/tests/previews): mirror at `<workspace-root>/builds/<project>`. Run `ls <workspace-root>/builds` first and reuse an existing mirror instead of guessing.
- One-off or throwaway tasks: `<workspace-root>/tmp/<task-id>`, deleted when done. Do not reuse a `builds/` mirror for one-off tests.

## Toolchain on the node

The node may lack a system runtime; record standalone runtimes under `<workspace-root>/tools` and add them to `PATH` for the command or call them by absolute path.

- Node: standalone Node under `<workspace-root>/tools/node-<version>/bin`; point `npm_config_cache` at `<workspace-root>/caches/npm`. Use a reachable registry mirror if the default registry is slow.
- Python: keep project venvs under `<workspace-root>`.
- Docker: the SSH user is in the `docker` group; Docker storage lives on the data volume. If the public registry is slow from the node, prefer local images or configure a registry mirror before relying on `docker pull`.

## Credentials at runtime

When a remote command needs an API key or secret, read it from the encrypted vault with the `secrets-vault` skill (on the node the wrappers live at `<workspace-root>/tools/bin/`). Inject it into the process environment (`vault-run` / `sops exec-env`) or fetch one value and pipe it into the consumer; never write a decrypted `.env` to the node or project disk, and never print the value.

## Standard workflow

1. Verify connectivity.
2. Create a task directory (or reuse the project mirror).
3. Sync source from local (local is source of truth).
4. Run the build/test/command; read exit code and output.
5. Verify the result (HTTP status, test count, artifact exists).
6. Report using the task report format below.
7. Clean up anything temporary you created.

### Command patterns

```sh
# create a task dir
ssh <host-alias> "mkdir -p '<workspace-root>/tmp/<task-id>'"

# run a remote command and read its output
ssh <host-alias> "cd '<workspace-root>/tmp/<task-id>' && <command>"

# start a background service (SSH returns instead of hanging)
ssh <host-alias> "cd '<workspace-root>/builds/<project>' && setsid nohup <command> </dev/null ><workspace-root>/tests/<name>.log 2>&1 & echo \$! > <workspace-root>/builds/<project>/server.pid"
```

- Always redirect stdin/stdout/stderr (`</dev/null >log 2>&1`) for background processes; otherwise the SSH session hangs until timeout.
- Before starting a service, check the port is free (`ss -ltnp | grep ':<port>'`) and stop any old instance via its PID file; never leave stray servers running and never kill unrelated node services.
- Verify locally on the node with `curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:<port>/`, then from the local machine via `http://<node-lan-address>:<port>/`.

Copy one-off source files with `scp -r <local-source-dir> <host-alias>:<workspace-root>/tmp/<task-id>/`. For public Git repos, prefer `git clone`/`git fetch` on the node. For private repos, do not place credentials on the node unless the user explicitly approves a secure mechanism.

### Source of truth and sync

- The user's local project directory is the source of truth. Do not edit files only on the node.
- Sync the working tree to the node destination before remote builds/tests. `<dest>` is `<workspace-root>/builds/<project>` for persistent work, or `<workspace-root>/tmp/<task-id>` for a one-off task:

```sh
ssh <host-alias> "mkdir -p '<dest>'"
tar -C "<local-project>" --exclude=.git --exclude=node_modules --exclude=.venv --exclude=__pycache__ --exclude=dist --exclude=build --exclude=.next --exclude=.target --exclude=out --exclude=coverage --exclude='.env' --exclude='.env.*' --exclude='*.pem' --exclude='*.key' --exclude='*.sops.yaml' --exclude=.claude/secrets --exclude=.claude/settings.local.json -cf - . | ssh <host-alias> "tar -C '<dest>' -xf -"
```

- The pipeline works in PowerShell and POSIX shells (use `/d/...` style local paths in Git Bash on Windows).
- If the app needs secrets at runtime (`.env`), inject from the encrypted vault (`vault-run` / `sops exec-env`) rather than copying a secret file to the node's disk; never commit or print the secret.
- Return only needed artifacts (for example `scp <host-alias>:<workspace-root>/builds/<project>/dist/... <local>`); do not edit the node copy.
- Do not delete the local project or its caches until the user confirms.
- Record the node path in the task report.

### Dev servers and preview URLs

- Run dev/preview servers from `<workspace-root>/builds/<project>`, not from the local project directory.
- Bind to `0.0.0.0` or the node LAN address so the local browser can open `http://<node-lan-address>:<port>/`.
- If the node's `sshd` disables TCP forwarding (`AllowTcpForwarding`), `ssh -L localhost:<port>` is not available; serve on the LAN address instead.
- Check `ss -ltnp` and pick a free port.
- Record the exact preview URL and port in the result. Stop servers you started when the preview is no longer needed.

### Sharing a preview via a reverse proxy / tunnel

When the user says to put a node service on the public internet or share it with someone, use the node's existing reverse-proxy tunnel (for example FRPC) rather than inventing a separate tunneling scheme.

- Keep tunnel config on the node; never print auth tokens. Back up the config with mode `600`, keep the backup outside `builds/`, and delete it after restoring.
- Read the tunnel admin status endpoint first to avoid duplicate names/ports. Allocate the next free `remotePort`; never overwrite or remove an existing entry without explicit confirmation.
- New proxy block (FRPC example):

```toml
[[proxies]]
name = "<service-name>"
type = "tcp"
localIP = "127.0.0.1"
localPort = <node-port>
remotePort = <new-remote-port>
```

- Add it yourself: back up config → append block → reload → confirm `running` in status → verify from the local machine. After a temporary test, restore the original config and stop the test server.

## Cache and volume rules

- Prefer each tool's native cache setting (env var or config key) over directory junctions or symlinks. Do not use junctions/symlinks in the first migration round.
- A cache directory must have a capacity limit and a cleanup rule before migration.
- Do not put builds, caches, image data, or service data on `/home` or `/`.
- Check `df -h <workspace-root>` before large migrations; set a workspace cap in `config.yaml` and treat it as the hard stop — do not start or expand a workload that would exceed it.
- Record the original cache config key/env var and value before changing it; use that value to roll back.
- Keep the original local cache directory until the user confirms removal. Never delete local or remote user data without explicit confirmation.
- Network filesystems have tradeoffs: a package store on SMB loses hard-link efficiency; evaluate such caches before migration.
- Cache cleanup: before cleanup list `du -h --max-depth=1 <workspace-root>/caches`; delete only user-confirmed tool-generated subdirectories; never auto-delete. Rerun `df -h <workspace-root>` and record the result.

## Safety and failures

- Do not print secret values. If a password prompt appears, stop and report it.
- Never read or send `.env`, `~/.ssh` private keys, `~/.aws`, `~/.config/gh`, age private keys, or other plaintext credential files to the node or into the conversation. Use `gh`, SSH key auth, the encrypted vault, and tool-native credential stores instead. The only credential file that may be copied to the node is the encrypted vault `vault.sops.yaml`.
- Never put secrets in `CLAUDE.md`, `AGENTS.md`, skill files, memory, `.mcp.json`, or git-tracked files. If a task needs a secret, ask the user for an approved one-off injection method.
- Do not ask for or use `sudo` passwords. If a command needs root, first try a non-root alternative; otherwise stop and report the exact command and why root is needed so the user can run it or add a narrow sudoers rule.
- Never add the SSH user to admin/sudo groups, never use `NOPASSWD: ALL`, and never weaken SSH host-key or password settings.
- Prefer task-specific temp dirs; clean them only after confirming they contain no user data.
- If SSH fails, report the host alias, target user/host, and the error; do not loop.
- If the data-volume workspace is not writable, report it and do not silently fall back to the system disk.
- Clean up after temporary work: stop test servers you started, remove task temp dirs you created, restore any node config you changed and delete its backup.

## Task report format

End every remote task with a short block:

```markdown
- Ran on: primary node (<workspace-root>/builds/<project> or tmp/<task-id>) | cloud server | local fallback (<reason>)
- Command: <what ran>
- Result: <exit code / test count / build status>
- Artifacts: <node paths and/or copied-back paths>
- URL: <preview URL, if any>
- Cleanup: <servers stopped, temp dirs removed, config restored>
- Notes: <anything the user must know>
```

## Maintenance

This repository is the source of truth for the generic skill. Install it into your agent client's skill directory with `scripts/install.sh` (or copy `SKILL.md` into `~/.claude/skills/remote-exec/`). If you keep local overrides, keep them in `config.yaml`, not in `SKILL.md`.
