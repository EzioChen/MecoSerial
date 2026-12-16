<p align="center">
  <img src=".github/images/logo.png" alt="MecoSerial" width="128" height="128">
</p>

<h1 align="center">MecoSerial</h1>

<p align="center">
  <b>This repository is a fork of <a href="https://github.com/HeyMeco/MecoSerial">HeyMeco/MecoSerial</a>.</b><br>
  本仓库是 <a href="https://github.com/HeyMeco/MecoSerial">HeyMeco/MecoSerial</a> 的 Fork，在原版基础上增强了 MCP 串口调试能力，便于 AI Agent 读取设备日志。
</p>

<p align="center">
  <a href="INSTALL.md"><b>安装步骤 / Installation Guide</b></a> — 在任意 Mac 上从零搭建（前置条件、构建、注册 MCP、验证）
</p>

<h3 align="center">Fork 增强 / Fork enhancements</h3>

<p align="center">
  <b>中文：</b>在保留原版全部功能的基础上，为 MCP bridge 增加了面向 AI Agent 的日志读取能力：
</p>

- 新增 `tail` 工具：**不消耗缓冲区**地偷看最新 N 行，用于低成本的「当前状态」检查。
- `read` / `wait_for` 支持 `max_lines`、`strip_ansi`（去除转义色码）、`collapse_repeats`（重复行折叠为 `[xN]`）、`include_host_time`（每行加 `[HOST 时:分:秒.毫秒]` 前缀），并新增 `truncated` 返回值。
- `wait_for` 支持 `context_lines`（命中行前后各取 N 行），超时返回最新 20 行且不消耗缓冲区。
- 终端与会话日志每行可选加上 Mac 主机时间戳（工具栏时钟按钮切换），设备原始字节不受影响，MCP 流始终为原始数据。
- 波特率上限提升到 2 Mbps。
- 修复高波特率下日志缓冲区频繁整体拷贝导致的性能问题。

<p align="center">
  <b>English:</b> On top of all upstream features, this fork adds agent-friendly log reading to the MCP bridge:
</p>

- New `tail` tool: peek the newest lines **without consuming** the buffer.
- `read` / `wait_for` gain `max_lines`, `strip_ansi`, `collapse_repeats`, `include_host_time`, and a `truncated` flag.
- `wait_for` supports `context_lines`; on timeout it returns a 20-line tail without consuming.
- Optional per-line Mac host timestamps in the terminal and session log (toolbar clock toggle); device bytes and the MCP stream stay raw.
- Baud rate ceiling raised to 2 Mbps.
- Fixed a high-baud performance issue caused by repeatedly copying the whole session-log buffer.

<p align="center">
  Native macOS serial console built with SwiftUI and embedded Ghostty
  (<code>libghostty</code> via <a href="https://github.com/Lakr233/libghostty-spm">GhosttyTerminal</a>).
</p>

<p align="center">
  <img src=".github/images/Screenshot.png" alt="MecoSerial screenshot" width="900">
</p>

## Features

- Overview window listing `/dev/cu.*` serial adapters under **USB** and **Bluetooth**
- Per-device settings (baud rate, data bits, parity, stop bits, flow control) that persist across launches
- **Profiles** for reusable line settings across devices — built-in **Generic** (115200) and **Rockchip Preset** (1500000), plus custom profiles
- Separate connection window per adapter — connect manually with **Start**
- Fixed top bar with baud rate control, Start/Stop serial connection, terminal clear, and session logging (save on stop)
- Automatic reconnect: a started session survives the device resetting or re-enumerating on USB and reopens the port as soon as it returns, so boot messages are not missed
- Baud presets up to 2 Mbps plus manual entry (commits on Enter, focus loss, or preset pick)
- Ghostty terminal surface for fast VT100/xterm rendering

## Requirements

- macOS 13+
- Xcode 26+

## Build

### Xcode

1. Open `MecoSerial.xcodeproj` in Xcode.
2. Resolve Swift Package dependencies when prompted.
3. Build and run the `MecoSerial` scheme.

### Command line

From the repository root:

```bash
# Resolve Swift Package dependencies
xcodebuild -resolvePackageDependencies \
  -project MecoSerial.xcodeproj \
  -scheme MecoSerial

# Debug build
xcodebuild \
  -project MecoSerial.xcodeproj \
  -scheme MecoSerial \
  -configuration Debug \
  -destination 'platform=macOS' \
  build

# Release build
xcodebuild \
  -project MecoSerial.xcodeproj \
  -scheme MecoSerial \
  -configuration Release \
  -destination 'platform=macOS' \
  build
```

The built app is written to Xcode DerivedData, for example:

```text
~/Library/Developer/Xcode/DerivedData/MecoSerial-*/Build/Products/Debug/MecoSerial.app
```

To build and launch the Debug app in one step:

```bash
xcodebuild \
  -project MecoSerial.xcodeproj \
  -scheme MecoSerial \
  -configuration Debug \
  -destination 'platform=macOS' \
  build && \
open "$(find ~/Library/Developer/Xcode/DerivedData/MecoSerial-* \
  -path '*/Build/Products/Debug/MecoSerial.app' \
  -type d | head -1)"
```

The app is intentionally **not sandboxed** so it can open local serial device nodes.

## Usage

1. Launch MecoSerial to see connected serial adapters grouped by USB and Bluetooth.
2. Click the gear on a row (or use **Settings…** in the context menu) to set baud rate and line settings for that device. Settings are remembered per device path.
3. In device settings, pick a **Profile** (Generic 115200 or Rockchip Preset 1500000) to fill line settings instantly, or use **Save as Profile…** to store the current settings for other devices. Manage custom profiles in **MecoSerial → Settings…**.
4. Click **Open** (or double-click a row) to open a terminal window — the port stays disconnected until you press **Start**.
5. Adjust baud from the top bar; pick a preset or type any rate from 1 to 2,000,000 (applied on Enter, click-away, or preset selection). Baud changes in the connection window are also saved for that device.
6. Use **Stop** / **Start** to close or reopen the serial port without closing the window. While started, the session keeps the port: if the device disappears (reset, unplug), the status shows **Waiting for device…** and the port reopens automatically when it comes back. Its tab and sidebar row stay put in the meantime.
7. Use **Clear Terminal** to clear the Ghostty surface without closing the serial port.
8. Use **Start Logging** to capture received console output in memory, then **Stop Logging** to choose a file and save the transcript.

## MCP integration (Cursor / Claude)

MecoSerial exposes open serial sessions to AI agents through a **bridge MCP server**. The app owns the UART; the MCP CLI forwards tool calls over a local Unix socket.

### Requirements

1. **MecoSerial must be running** — the bridge listens at `~/Library/Application Support/MecoSerial/bridge.sock`.
2. Build the MCP CLI once:

```bash
./Scripts/build-mcp.sh release
```

This prints the path to `meco-serial-mcp`, for example:

```text
/Users/you/Documents/GitHub/MecoSerial/mcp/.build/release/meco-serial-mcp
```

### Cursor setup

Add to your project `.cursor/mcp.json` (see `.cursor/mcp.json.example`):

```json
{
  "mcpServers": {
    "meco-serial": {
      "command": "/absolute/path/to/meco-serial-mcp"
    }
  }
}
```

Restart Cursor or reload MCP servers in **Settings → Tools & MCP**.

### Claude Code setup

```bash
claude mcp add --transport stdio --scope user meco-serial -- /absolute/path/to/meco-serial-mcp
```

Restart Claude Code (or run `/mcp`) to pick up the server.

### Available tools

| Tool | Purpose |
|------|---------|
| `ping` | Verify the app bridge is reachable |
| `list_ports` | Enumerate `/dev/cu.*` adapters |
| `list_sessions` | List open terminal sessions in the app |
| `open_session` | Open a port in the MecoSerial UI |
| `connect` / `disconnect` | Start or stop the serial link |
| `write` / `write_hex` | Send data to the device |
| `read` / `tail` / `wait_for` | Read incrementally, peek recent lines, or wait for a match |
| `apply_settings` | Change baud and line settings |
| `session_status` | Connection state and buffer size |

Identify a session with `session_id` (from `list_sessions`) or `port_path` (e.g. `/dev/cu.usbserial-110`).

### Token-efficient agent workflow

- `tail` peeks the newest lines **without consuming** them — use it for a cheap "what is happening now" check.
- `read` consumes only the lines it returns and defaults to 200 lines / 64 KiB with ANSI escapes stripped. Raise `max_lines` explicitly when needed.
- `wait_for` returns only the matching line plus `context_lines` on each side, not the whole boot log. It consumes through the returned block.
- `collapse_repeats: true` folds repeated identical lines into `line  [xN]`, which keeps repetitive logs out of the context window.
- `include_host_time` adds a plain `[HOST HH:mm:ss.SSS]` prefix per line. It defaults to `true` for `tail`/`wait_for` (clock alignment) and `false` for `read` (bulk content). Device timestamps are never altered.
- Use `session_status.buffered_bytes` to see backlog without reading.
- The MCP stream is raw device bytes otherwise: terminal colours and UI formatting are not included.

Typical loop:

```text
wait_for(pattern="READY|ERROR", context_lines=1, timeout_ms=10000)
read(max_lines=100)
tail(max_lines=50)
```

### Notes

- MCP traffic shares the same live session as the Ghostty terminal — RX still appears in the UI.
- The MCP server does not open serial ports on its own; exclusive access stays with MecoSerial.
- Tool names use underscores for Cursor compatibility.

## Author

Mecid Urganci

## License

MIT — see [LICENSE](LICENSE).
