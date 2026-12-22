# Agent Ops Skills

Two portable skills for coding agents (Claude Code, Codex, and other skill-aware clients):

- **`remote-exec`** — route builds, tests, containers, caches, and dev servers to a remote node (home NAS / build box / cloud server) instead of the local machine.
- **`secrets-vault`** — keep API keys, server logins, and ops credentials in a single SOPS + age encrypted file, read through wrappers that never echo values.

Both skills are plain `SKILL.md` files with generic placeholders. Nothing in this repository is machine-specific; you supply your own hosts, paths, and keys.

## Why this exists

These skills were built to fix three problems that show up as soon as an agent does real work on a personal machine.

### 1. The local machine is the wrong place for heavy work

A laptop (or a small Windows dev box with a tight C: drive) fills up fast once builds, `node_modules`, package caches, container images, and long-running dev servers pile up. One machine also can't run the same thing on Windows and Linux without pain. The fix is to move everything rebuildable off the local disk and onto a node with real CPU, disk, and Linux — while keeping the editor, AI client, GPU, and hardware debugging local.

**Pain points this removes**
- "C: is almost full again" after every build or `npm install`.
- Rebuilding or re-cloning the same dependency cache on every machine.
- Preview servers and containers tying up the machine you are actually using.
- Recreating the same ad-hoc SSH + `scp` + `tar` dance in every session and getting it subtly wrong (hanging background processes, deleted files on the wrong side, secrets copied into the wrong directory).

**What `remote-exec` adds**
- A fixed routing table: remote node first, cloud server when needed, local only for GUI / hardware / GPU.
- A single workspace on the node's data volume with per-task directories and a capacity cap.
- Reusable command patterns for background services, port checks, and source sync that exclude `.env` / keys by default.
- A fallback path when the node is unreachable, so work never blocks.

### 2. Agents leak secrets the moment they see them

Once a key is pasted into a chat, written into a command line, or dumped into a log, it has left the vault. Plain `.env` files, `echo $TOKEN`, and `cat ~/.aws/credentials` are the usual leaks.

**Pain points this removes**
- Keys appearing in chat transcripts, shell history, process lists, and CI logs.
- Copying the same secret into several project `.env` files until nobody knows which copy is current.
- "Where is that API key stored?" taking minutes every time.
- Losing access to all keys when a laptop is lost or reinstalled, or being unable to share the same set of keys across two machines securely.

**What `secrets-vault` adds**
- One encrypted file for reusable, cross-project credentials, readable only by the age keys of machines you explicitly add.
- Wrappers (`vault-get`, `vault-list`, `vault-run`) that never print a value unless you ask for that exact key.
- A stdin-based way to add or rotate a value without it ever appearing in shell history or the process list.
- A clear rule for what does **not** belong in the vault: project-local config stays in the project.

### 3. One skill tried to do both jobs

The first version of this was a single site-specific skill that mixed routing, paths, toolchain notes, and credential handling. It was useful locally but impossible to share: it was full of private IPs, usernames, paths, and assumptions about one particular NAS.

**What the split gives you**
- Two skills that can be installed independently, read independently, and shared without editing out personal details.
- Site-specific values isolated in `config.yaml` (git-ignored), so the committed `SKILL.md` stays generic.
- A clean boundary: `remote-exec` decides *where* work runs; `secrets-vault` decides *how* a credential is read. Each can be reused without the other.

## Install

Requirements: `git`, `sops`, `age` (and `age-keygen`), an SSH key for your remote node.

```sh
git clone https://github.com/<you>/agent-ops-skills.git
cd agent-ops-skills
sh scripts/install.sh            # copies SKILL.md into ~/.claude/skills, ~/.codex/skills, ~/.agents/skills
```

Or copy manually:

```sh
mkdir -p ~/.claude/skills/remote-exec ~/.claude/skills/secrets-vault
cp remote-exec/SKILL.md ~/.claude/skills/remote-exec/
cp secrets-vault/SKILL.md ~/.claude/skills/secrets-vault/
```

Then configure your own site values:

```sh
cp remote-exec/config.example.yaml ~/.claude/skills/remote-exec/config.yaml
# edit config.yaml: host_alias, lan_address, workspace_root, toolchain, limits
```

### Install sops + age

- macOS: `brew install sops age`
- Linux: use your package manager or the release binaries from `getsops/sops` and `FiloSottile/age`
- Windows: `winget install sops` / `winget install age`, or download release binaries

## secrets-vault setup

1. Generate an age key on each machine that should decrypt the vault:

   ```sh
   age-keygen -o ~/.config/sops/age/keys.txt     # Linux/macOS
   # Windows: %APPDATA%\sops\age\keys.txt
   ```

2. Create `~/.claude/secrets/.sops.yaml` listing the age public keys as recipients:

   ```yaml
   creation_rules:
     - path_regex: .*\.sops\.ya?ml$
       age: >-
         age1...recipient-one...,
         age1...recipient-two...
   ```

3. Create and encrypt the vault from a JSON object of key/value pairs:

   ```sh
   SOPS_CONFIG=~/.claude/secrets/.sops.yaml \
     sops encrypt --input-type json --output-type yaml \
     --filename-override vault.sops.yaml < initial.json \
     > ~/.claude/secrets/vault.sops.yaml
   ```

4. Install the wrappers from `secrets-vault/scripts/` into `~/bin` (POSIX sh versions) or keep the `.cmd` twins next to `sops.exe` on Windows.

5. Verify: `vault-list` prints key names only; `vault-get KEY` prints one value.

### Adding keys

```sh
printf '%s' '"<json-escaped-value>"' | sops set ~/.claude/secrets/vault.sops.yaml '["KEY_NAME"]' --value-stdin
```

The value is passed on stdin and never appears in shell history or the process list. Sync the ciphertext file (never the age private key) to other machines after edits.

### What belongs in the vault

Reusable, cross-project credentials only: provider API keys, cloud accounts, server logins, shared tokens. Project-local secrets (JWT secret, database password, service-role key) stay in that project's `.env`.

## remote-exec setup

1. Add an SSH alias to `~/.ssh/config`:

   ```
   Host nas
     HostName 192.168.1.50
     User youruser
     IdentityFile ~/.ssh/id_ed25519
   ```

2. Make sure the node has a data volume with a workspace root you own (never `/` or `/home`), e.g. `/mnt/data/agent-exec/{caches,builds,tests,tmp,tools}`.

3. Verify: `ssh -o ConnectTimeout=5 nas "echo ok"` prints `ok`.

4. Optional: install the vault wrappers on the node at `<workspace-root>/tools/bin/` so remote commands can use `vault-run`.

## Usage

Once installed, the agent picks the skill up automatically from its description. You can also trigger it explicitly:

- "Run the tests on the NAS" / "远程执行这个构建" → `remote-exec`
- "Read `OPENAI_API_KEY` from the vault" / "把 key 存进 vault" → `secrets-vault`

## Security notes

- Never commit `config.yaml`, `.env`, `vault.sops.yaml` (ciphertext is safe to copy between your own machines, but do not publish your vault), or age private keys.
- The repository runs a `gitleaks` workflow on push/PR to catch accidental secret commits.
- Wrappers only print the requested value or key names; they never dump the whole vault.

## License

MIT — see [LICENSE](LICENSE).

## 中文简介

本仓库包含两个可移植的 Agent skill：

- **`remote-exec`**：把构建、测试、容器、缓存、开发服务器等任务路由到远程节点（家里的 NAS / 构建机 / 云服务器），本地只保留 GUI、硬件调试和 GPU 任务。
- **`secrets-vault`**：用 SOPS + age 加密的单个文件保存 API key、服务器登录和运维凭据，通过包装脚本读取，永不回显密钥值。

### 为什么做这两个 skill

1. **本地机器不适合干重活**：C 盘很快被 `node_modules`、构建产物、包缓存、镜像和开发服务器占满；每次会话还要重新拼 SSH / `scp` / `tar`，容易出错。`remote-exec` 把可重建的工作固定路由到数据盘工作区，并给出后台服务、端口检查和源码同步的固定写法。
2. **Agent 一看到密钥就等于泄漏**：密钥一旦贴进聊天、命令行或日志就收不回来了。`secrets-vault` 把跨项目复用的凭据集中到一个加密文件，包装脚本只按需取单个值，写入走 stdin，不进 shell 历史。
3. **原来一个 skill 混了路由和密钥两件事**：第一版是绑定单台 NAS 的私有 skill，满是自己机器的 IP、用户名和路径，没法直接开源。拆成两个后，站点参数放进被 git 忽略的 `config.yaml`，`SKILL.md` 保持通用，两者可独立安装和分享。

安装：`git clone` 后运行 `sh scripts/install.sh`，或手动把 `SKILL.md` 复制到 `~/.claude/skills/<name>/`。然后复制 `remote-exec/config.example.yaml` 为 `config.yaml` 并填入你自己的主机和路径。所有个人配置都在 `config.yaml`（已被 `.gitignore` 忽略），仓库里的 skill 本身不含任何机器特定信息。
