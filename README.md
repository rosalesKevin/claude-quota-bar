# claude-quota-bar

Two-line status bar for Claude Code. Shows context usage, your Pro/Max session and weekly quotas, current model, and working directory.

```
███░░░░░░░ ctx 35%  │  5h 14%  7d 3%  │  claude-sonnet-4-6
~/Projects/my-project
```

Green below 70%, yellow from 70–89%, red above 90%.

`5h` is your rolling 5-hour session limit, `7d` is your weekly limit. Both reset on a schedule, not when you start a new chat. The context percentage is calculated locally from Claude Code's own data. The quota numbers require an API call, so they're cached for 60 seconds.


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

Restart Claude Code. The bar shows up after the first response.

## How it works

Claude Code sends a JSON object to the script via stdin after each response. Context data comes straight from that. For quotas, the script reads your OAuth token from `~/.claude/.credentials.json` and calls `https://api.anthropic.com/api/oauth/usage`.

This only works with a Claude Pro or Max subscription. It won't work if you're using an API key — those accounts don't have the session/weekly quota system this script reads from.

## Credits

- [codelynx.dev](https://codelynx.dev/posts/claude-code-usage-limits-statusline) for documenting the quota API
- [vildanbina's gist](https://gist.github.com/vildanbina/af6b1186fa529093bdd5d61bdf6d7b33) for the credentials approach
