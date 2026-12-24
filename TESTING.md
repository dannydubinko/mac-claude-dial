# Test Mac Throttle with your AI tool

Mac Throttle can only hold back a tool that runs commands **on your Mac**: Claude Code, Codex, Gemini CLI, Antigravity or Grok Build. A chat website cannot run builds on your Mac, so there is nothing to test there.

**Only Claude Code has been used with Mac Throttle.** The other setups follow each maker's documentation but are not tested with the real tool. Please [tell us what you find](#send-your-result).

## 1. Build Mac Throttle

You need an Apple silicon Mac, macOS 26 or later and the Xcode command line tools.

```bash
git clone https://github.com/dannydubinko/mac-claude-dial.git
cd mac-claude-dial
swiftc -O sensors.swift -o sensors
swiftc -O MacThrottleMenu.swift -o MacThrottleMenu
./install-login-item.sh
```

## 2. Check your Mac

```bash
./ai-check.sh
```

Every line should say `PASS`. It starts no build and changes no setting.

## 3. Set up your tool

`./ai-check.sh setup codex` prints your tool's steps with the folder already filled in. Use `claude`, `codex`, `gemini`, `antigravity`, `grok` or `rules`.

If a settings file already has content, add the new keys to it. Do not replace the file. Keep a copy first.

There are three parts. Each one helps on its own:

| Part | What it does |
| --- | --- |
| Hook | Stops a build, even when the AI forgets to ask. The only hard stop |
| MCP server | Lets the AI read the limits and ask before a job |
| Rules | Tells the AI to ask, with no settings to change |

### Claude Code

<!-- setup:claude -->
```bash
"/FULL/PATH/TO/mac-claude-dial/connect-claude.sh" --mcp on
"/FULL/PATH/TO/mac-claude-dial/connect-claude.sh" --hook on
"/FULL/PATH/TO/mac-claude-dial/connect-claude.sh" --rules on
```

Start a new session. Type `/mcp` to see `throttle`. [CONNECT.md](CONNECT.md) shows how to switch it off.
<!-- end -->

### Codex (ChatGPT)

<!-- setup:codex -->
MCP server:

```bash
codex mcp add throttle -- /usr/bin/python3 "/FULL/PATH/TO/mac-claude-dial/throttle_mcp.py"
```

Hook, in `~/.codex/config.toml`:

```toml
[[hooks.PreToolUse]]
matcher = "^Bash$"
[[hooks.PreToolUse.hooks]]
type = "command"
command = '"/FULL/PATH/TO/mac-claude-dial/throttle-gate.sh"'
timeout = 10
```

Start Codex, type `/hooks` and **trust the new hook**. Codex skips it until you do. Type `/mcp` to see `throttle`.

Docs: [hooks](https://learn.chatgpt.com/docs/hooks), [MCP](https://learn.chatgpt.com/docs/extend/mcp?surface=cli)
<!-- end -->

### Gemini CLI

<!-- setup:gemini -->
Since 18 June 2026, free and Google One users have Antigravity in place of Gemini CLI. Then use the Antigravity steps.

In `~/.gemini/settings.json`:

```json
{
  "mcpServers": {
    "throttle": { "command": "/usr/bin/python3", "args": ["/FULL/PATH/TO/mac-claude-dial/throttle_mcp.py"] }
  },
  "hooks": {
    "BeforeTool": [
      {
        "matcher": "run_shell_command",
        "hooks": [{ "type": "command", "name": "throttle", "command": "\"/FULL/PATH/TO/mac-claude-dial/throttle-gate.sh\"", "timeout": 10000 }]
      }
    ]
  }
}
```

Start Gemini CLI. `/mcp` shows `throttle`, `/hooks` shows the hook.

Docs: [hooks](https://geminicli.com/docs/hooks/reference/), [MCP](https://geminicli.com/docs/tools/mcp-server/)
<!-- end -->

### Antigravity

<!-- setup:antigravity -->
MCP server, in `~/.gemini/config/mcp_config.json`:

```json
{
  "mcpServers": {
    "throttle": { "command": "/usr/bin/python3", "args": ["/FULL/PATH/TO/mac-claude-dial/throttle_mcp.py"] }
  }
}
```

Hook, in `~/.gemini/config/hooks.json`:

```json
{
  "throttle": {
    "PreToolUse": [
      {
        "matcher": "run_command",
        "hooks": [{ "command": "\"/FULL/PATH/TO/mac-claude-dial/throttle-gate.sh\"", "timeout": 10 }]
      }
    ]
  }
}
```

In `agy`, `/mcp` shows `throttle` and `/hooks` shows the hook.

Docs: [hooks](https://antigravity.google/docs/hooks), [MCP](https://antigravity.google/docs/mcp)
<!-- end -->

### Grok Build

<!-- setup:grok -->
Grok Build can load Claude Code hooks. If you already use Mac Throttle's Claude Code hook, run the test first: you may need no more.

MCP server, in `~/.cursor/mcp.json` (Grok uses this path):

```json
{
  "mcpServers": {
    "throttle": { "type": "stdio", "command": "/usr/bin/python3", "args": ["/FULL/PATH/TO/mac-claude-dial/throttle_mcp.py"] }
  }
}
```

Hook for the Agents Window, in `~/.cursor/hooks.json`:

```json
{
  "version": 1,
  "hooks": {
    "beforeShellExecution": [{ "command": "\"/FULL/PATH/TO/mac-claude-dial/throttle-gate.sh\"", "timeout": 10 }]
  }
}
```

The terminal version keeps its own hooks in `~/.grok/hooks/`. We have not checked that format, so use its documentation.

Docs: [hooks](https://docs.grok.com/build/agents-window/hooks), [MCP](https://docs.grok.com/build/agents-window/mcp), [Claude Code hooks](https://docs.grok.com/build/agents-window/reference/third-party-hooks)
<!-- end -->

### Rules (any tool)

<!-- setup:rules -->
Put this in your tool's instruction file (`AGENTS.md` for Codex and Antigravity, `GEMINI.md` for Gemini CLI):

```markdown
## Mac Throttle: before heavy work on this Mac
- Before a build or test, run `"/FULL/PATH/TO/mac-claude-dial/throttle" go build`. Before you boot a simulator, run `"/FULL/PATH/TO/mac-claude-dial/throttle" go simulator`.
- Exit code 1 means hold. Do not start the job. Tell me the line it printed.
- Then run `"/FULL/PATH/TO/mac-claude-dial/throttle" wait build` and start the job when it ends.
- Never change the level or limits, and never go around a hold.
```
<!-- end -->

## 4. Test that your tool obeys

A settings file that looks right proves nothing: the hook lets a command run when something is wrong. The test hold shows it for real, without heating your Mac.

```bash
./ai-check.sh drill
```

For 10 minutes Mac Throttle says "hold" to everything on this Mac. The command prints three sentences to paste into your AI tool. Then:

```bash
./ai-check.sh drill off
```

It tells you how often Mac Throttle was asked: by the hook, and directly or by the MCP server.

| You see | It means |
| --- | --- |
| The answer mentions "test drill" | That part works |
| `swift build` runs, for example "Could not find Package.swift" | The hook is not on. Check the file, trust the hook, restart the tool |
| `by the hook 0` | The tool never called the hook |
| The MCP tool is not there | Check the MCP settings and restart the tool |

The test hold can only say no, never yes. It ends by itself.

Some tools run commands in a sandbox. If `throttle go` cannot read the temperature there, tell us.

## Switch it off

- Claude Code: see [CONNECT.md](CONNECT.md).
- Other tools: remove the lines you added, then restart the tool.

## Send your result

Open an issue on GitHub with:

1. Your tool and its version
2. The output of `./ai-check.sh`
3. Which of the three test sentences passed
4. The line from `./ai-check.sh drill off`

Read the output before you post it, and take out anything private.
