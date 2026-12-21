# Agent Ops Skills

Two portable skills for coding agents (Claude Code, Codex, and other skill-aware clients):

- **`remote-exec`** — route builds, tests, containers, caches, and dev servers to a remote node (home NAS / build box / cloud server) instead of the local machine.
- **`secrets-vault`** — keep API keys, server logins, and ops credentials in a single SOPS + age encrypted file, read through wrappers that never echo values.

Both skills are plain `SKILL.md` files with generic placeholders. Nothing in this repository is machine-specific; you supply your own hosts, paths, and keys.

## Why

- Local machines (especially laptops) have tight disks and are not ideal for heavy builds or long-running services.
- Agents that see raw secrets in chat, logs, or shell history leak them. A SOPS + age vault with a small wrapper gives agents access without ever printing values.
- Splitting "where work runs" (`remote-exec`) from "how credentials are read" (`secrets-vault`) keeps each skill reusable and independently shareable.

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

安装：`git clone` 后运行 `sh scripts/install.sh`，或手动把 `SKILL.md` 复制到 `~/.claude/skills/<name>/`。然后复制 `remote-exec/config.example.yaml` 为 `config.yaml` 并填入你自己的主机和路径。所有个人配置都在 `config.yaml`（已被 `.gitignore` 忽略），仓库里的 skill 本身不含任何机器特定信息。
