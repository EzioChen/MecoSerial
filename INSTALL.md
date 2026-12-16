# MecoSerial 安装步骤 / Installation Guide

本指南把 `meco-serial-console` skill 的**前置条件**展开为一份可照做的安装步骤，
让这台 MecoSerial（尤其是带 AI Agent MCP 增强的 Fork）能在**任意一台 Mac** 上跑起来。

This guide expands the **preconditions** of the `meco-serial-console` skill into a
step-by-step install procedure, so this MecoSerial fork (with the agent-friendly
MCP enhancements) works on **any Mac**.

> 约定：所有路径使用 `$HOME` 或 `<占位符>`。请把 `<仓库目录>` 替换为你实际 clone 的位置。
> 全程不要照抄别人机器上的 `/Users/xxx/...` 绝对路径。
>
> Convention: all paths use `$HOME` or `<placeholders>`. Replace `<repo-dir>` with
> where you actually cloned. Never copy someone else's `/Users/xxx/...` absolute path.

---

## 0. 系统要求 / Requirements

| 项目 / Item | 要求 / Requirement |
|-------------|--------------------|
| 操作系统 / OS | **macOS 13+** |
| 开发工具 / Toolchain | **Xcode 26+**（含 Swift 与 `xcodebuild`） |
| 硬件 / Hardware | USB/UART 适配器（CH340、CP210x、FTDI 等）+ 对应驱动 + 目标设备 |
| AI 客户端（可选）/ AI client (optional) | Claude Code、Cursor、Codex 或 WorkBuddy，用于调用 MCP 工具 |

MecoSerial 故意**不做沙盒**，以便打开本地串口设备节点；这也是它能被 MCP 桥接的前提。

---

## 1. 确认串口设备 / Verify the serial adapter

先插上适配器和设备，确认系统能看到串口节点：

```bash
ls /dev/cu.*
# 例如 /dev/cu.usbserial-11130、/dev/cu.usbmodem1101
```

- 若什么都看不到：先装适配器驱动（CH340 / CP210x / FTDI 各有官方驱动），或换一根数据线/接口。
- 有些适配器同时有 `cu.*` 和 `tty.*` 两个节点，串口工具用 `cu.*`。
- If nothing shows up: install the adapter driver or try another cable/port.
- Use the `cu.*` node (not `tty.*`) for serial console.

---

## 2. 获取源码 / Get the source

```bash
git clone https://github.com/EzioChen/MecoSerial.git
cd MecoSerial
```

>（可选）上游原版在 `https://github.com/HeyMeco/MecoSerial`；本 Fork 在其之上增加了 MCP 增强。

---

## 3. 构建并运行 MecoSerial app / Build & launch the app

**方式 A — Xcode（推荐）**：打开 `MecoSerial.xcodeproj`，按提示解析 Swift Package 依赖，
选择 `MecoSerial` scheme 点 Run。

**方式 B — 命令行**：

```bash
cd <repo-dir>
xcodebuild -resolvePackageDependencies -project MecoSerial.xcodeproj -scheme MecoSerial
xcodebuild -project MecoSerial.xcodeproj -scheme MecoSerial \
  -configuration Debug -destination 'platform=macOS' build && \
open "$(find ~/Library/Developer/Xcode/DerivedData/MecoSerial-* \
  -path '*/Build/Products/Debug/MecoSerial.app' -type d | head -1)"
```

app 启动后，**必须保持运行**——它持有串口并监听桥接 socket。确认 socket 已生成：

```bash
ls -l "$HOME/Library/Application Support/MecoSerial/bridge.sock"
```

> The app owns the UART and listens at `~/Library/Application Support/MecoSerial/bridge.sock`.
> Keep it running; the MCP server does not open ports on its own.

---

## 4. 构建 MCP server / Build the MCP CLI

在**同一个** clone 里构建一次：

```bash
cd <repo-dir>
./Scripts/build-mcp.sh release
# 输出构建产物路径，例如：
# <repo-dir>/mcp/.build/release/meco-serial-mcp
```

---

## 5. 安装到稳定路径 / Install to a stable path

把二进制放到一个稳定位置（推荐 `~/.local/bin`，需在 PATH 中），避免 clone 目录被清理后失效：

```bash
mkdir -p "$HOME/.local/bin"
cp <repo-dir>/mcp/.build/release/meco-serial-mcp "$HOME/.local/bin/"
chmod +x "$HOME/.local/bin/meco-serial-mcp"
```

运行时按以下顺序**发现**二进制路径（不要硬编码用户名）：

```bash
command -v meco-serial-mcp                          # 若在 PATH 中
ls -l "$HOME/.local/bin/meco-serial-mcp"            # 常见安装位置
ls -l <repo-dir>/mcp/.build/release/meco-serial-mcp # 直接构建产物
```

> Resolve the path at runtime — never assume another user's `/Users/<name>/...` path.

---

## 6. 注册到 AI 客户端 / Register with your AI client

用**当前用户的真实绝对路径**注册一个名为 `meco-serial` 的 stdio MCP server。
下面命令里的 `$HOME` 会自动展开成你的用户目录。

### Claude Code

在**受信任的工程目录**内运行：

```bash
claude mcp add --transport stdio --scope user meco-serial -- "$HOME/.local/bin/meco-serial-mcp"
claude mcp list | grep meco-serial   # 验证
```

重启 Claude Code（或执行 `/mcp`）使工具生效。

### Cursor / VS Code

在工程 `.cursor/mcp.json` 中添加（参见仓库的 `.cursor/mcp.json.example`）：

```json
{
  "mcpServers": {
    "meco-serial": {
      "command": "/absolute/path/to/meco-serial-mcp"
    }
  }
}
```

把 `command` 换成第 5 步发现的绝对路径，然后在 **Settings → Tools & MCP** 重载。

### Codex / WorkBuddy / 其他 MCP 客户端

按各自配置方式注册一个 stdio server：名称 `meco-serial`，command 为第 5 步的绝对路径。

---

## 7. 验证安装 / Verify

1. app 在运行、socket 存在（第 3 步）。
2. 客户端已注册并重启（第 6 步）。
3. 调用 MCP 工具自检：

```text
ping            # 桥接健康检查，应成功
list_ports      # 应列出 /dev/cu.* 适配器
```

4. 建立会话后才有 RX 数据：复用 `list_sessions` 里的会话，或 `open_session` → `connect`。
5. 读日志先用非消耗方式：`tail`，需要等待特定输出用 `wait_for`。

> Establish a session before expecting data: reuse one from `list_sessions`, or
> `open_session` then `connect`. Start with `tail`/`session_status`, not `read`.

---

## 8. 常见问题 / Troubleshooting

| 症状 / Symptom | 原因与处理 / Cause & action |
|----------------|------------------------------|
| `ping` 失败 / socket 缺失 | MecoSerial app 没启动；启动它（第 3 步） |
| 客户端里看不到 MCP 工具 | server 未注册或客户端未重启（第 6 步） |
| binary not found | 重新用第 5 步的发现命令定位路径并重新注册 |
| 找不到串口节点 | 驱动未装或线材/接口问题（第 1 步） |
| 端口被占用 / Port busy | 其他 app 占用了 `/dev/cu.*`；关闭它或换节点 |
| 已连接但无数据 | 波特率错误、设备空闲或选错端口 |
| `Could not set baud rate` | 适配器驱动不支持该速率；降低波特率 |

---

## 9.（可选）安装 `meco-serial-console` skill

MCP server 就绪后，装上让 Agent 自动使用这些工具的 skill：

```bash
cd <skills-repo>            # 含 apple-skills/meco-serial-console/SKILL.md 的仓库
./install.sh meco-serial-console --all-tools
```

该脚本把 skill 软链到 `~/.claude/skills`、`~/.agents/skills`、`~/.workbuddy/skills` 等目录；
重启会话后即可识别。skill 的触发条件、工具表和标准用法见其 `SKILL.md`。

---

参考 / References:
- Fork（本仓库）: https://github.com/EzioChen/MecoSerial
- 上游 / Upstream: https://github.com/HeyMeco/MecoSerial
- License: MIT
