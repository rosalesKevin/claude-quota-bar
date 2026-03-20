# claude-quota-bar

Status bar for Claude Code. Shows context usage, Pro/Max session and weekly quotas with time remaining until reset, active agents/subagents, current model, and working directory.

```
███░░░░░░░ ctx 35%  │  5h 14% 1h23m  7d 3% 3d14h  │  claude-sonnet-4-6
▶ Explore: Fetch claude-hud repo  ✓ Plan: Writing implementation plan
~/Projects/my-project
```

- **Line 1** — context window bar, quota usage with time until reset, model name
- **Line 2** — active/completed agents (only shown when agents have run in the session)
- **Line 3** — working directory

Green below 70%, yellow from 70–89%, red above 90%. Running agents show in yellow (`▶`), completed agents show dim (`✓`).

`5h` is your rolling 5-hour session limit, `7d` is your weekly limit. Both reset on a rolling schedule, not when you start a new chat. The time remaining (e.g. `1h23m`, `3d14h`) counts down to the next reset. The context percentage is calculated locally from Claude Code's own data. Quota numbers require an API call and are cached for 60 seconds.

## Requirements

- [jq](https://jqlang.github.io/jq/)
- curl

## Installation

Copy the script:

```bash
cp statusline.sh ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh
```

Add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh"
  }
}
```

Restart Claude Code. The bar appears after the first response.

## How it works

Claude Code sends a JSON object to the script via stdin after each response. Context data and the transcript path come directly from that payload.

**Quota & reset timers:** reads your OAuth token from `~/.claude/.credentials.json` and calls `https://api.anthropic.com/api/oauth/usage`. The response includes utilization percentages and `resets_at` timestamps for both windows, which are used to calculate time remaining.

**Agent tracking:** reads the session transcript (a JSONL file whose path is provided via stdin) and scans for `Agent`/`Task` tool_use blocks. Running agents (no matching `tool_result` yet) show in yellow; completed ones show dim.

This only works with a Claude Pro or Max subscription. It won't work with an API key — those accounts don't have the session/weekly quota system this script reads from.

## Credits

- [codelynx.dev](https://codelynx.dev/posts/claude-code-usage-limits-statusline) for documenting the quota API
- [vildanbina's gist](https://gist.github.com/vildanbina/af6b1186fa529093bdd5d61bdf6d7b33) for the credentials approach
- [jarrodwatts/claude-hud](https://github.com/jarrodwatts/claude-hud) for the transcript-based agent tracking approach
