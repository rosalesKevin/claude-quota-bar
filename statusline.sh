#!/usr/bin/env bash
input=$(cat)

MODEL_ID=$(echo "$input" | jq -r '.model.id // "claude"')
CWD=$(echo "$input" | jq -r '.cwd // .workspace.current_dir // ""' | sed "s|$HOME|~|")
USED_TOKENS=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
CTX_SIZE=$(echo "$input" | jq -r '.context_window.context_window_size // 200000')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
TRANSCRIPT_PATH=$(echo "$input" | jq -r '.transcript_path // empty')

# Build 10-char progress bar
build_bar() {
  local pct=$1 width=10
  local filled=$(( pct * width / 100 ))
  [ "$filled" -gt "$width" ] && filled=$width
  local empty=$(( width - filled ))
  local bar=""
  for ((i=0; i<filled; i++)); do bar="${bar}█"; done
  for ((i=0; i<empty; i++)); do bar="${bar}░"; done
  echo "$bar"
}

# Color based on usage percentage
bar_color() {
  local pct=$1
  if [ "$pct" -ge 90 ]; then echo '\033[31m'   # red
  elif [ "$pct" -ge 70 ]; then echo '\033[33m'  # yellow
  else echo '\033[32m'                           # green
  fi
}

RESET='\033[0m'
CYAN='\033[36m'
DIM='\033[2m'
YELLOW='\033[33m'

# --- Context window bar ---
CTX_BAR=$(build_bar "$PCT")
CTX_COLOR=$(bar_color "$PCT")

# --- Session & weekly quota (cached 60s) ---
CACHE_FILE="/tmp/claude_usage_cache"
CACHE_MAX_AGE=60
SESSION_PCT=""
WEEKLY_PCT=""
SESSION_RESET=""
WEEKLY_RESET=""

cache_is_stale() {
  [ ! -f "$CACHE_FILE" ] && return 0
  local mtime
  mtime=$(stat -c %Y "$CACHE_FILE" 2>/dev/null || stat -f %m "$CACHE_FILE" 2>/dev/null || echo 0)
  [ $(( $(date +%s) - mtime )) -gt $CACHE_MAX_AGE ]
}

# Parse ISO 8601 timestamp to Unix seconds (cross-platform)
parse_ts() {
  local ts="$1"
  date -d "$ts" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%SZ" "$ts" +%s 2>/dev/null || echo 0
}

# Format seconds remaining as "1h23m" or "3d14h"
format_remaining() {
  local secs=$1
  [ "$secs" -le 0 ] && echo "now" && return
  local days=$(( secs / 86400 ))
  local hours=$(( (secs % 86400) / 3600 ))
  local mins=$(( (secs % 3600) / 60 ))
  if [ "$days" -gt 0 ]; then
    echo "${days}d${hours}h"
  else
    echo "${hours}h${mins}m"
  fi
}

if cache_is_stale; then
  CREDS="${CC_CREDENTIALS:-$HOME/.claude/.credentials.json}"
  TOKEN=$(jq -r '.claudeAiOauth.accessToken // empty' "$CREDS" 2>/dev/null)
  if [ -n "$TOKEN" ]; then
    RESP=$(curl -s --max-time 5 "https://api.anthropic.com/api/oauth/usage" \
      -H "Authorization: Bearer $TOKEN" \
      -H "anthropic-beta: oauth-2025-04-20" 2>/dev/null)
    S=$(echo "$RESP" | jq -r '.five_hour.utilization // empty' 2>/dev/null)
    W=$(echo "$RESP" | jq -r '.seven_day.utilization // empty' 2>/dev/null)
    SR=$(echo "$RESP" | jq -r '.five_hour.resets_at // empty' 2>/dev/null)
    WR=$(echo "$RESP" | jq -r '.seven_day.resets_at // empty' 2>/dev/null)
    if [ -n "$S" ] && [ -n "$W" ]; then
      echo "${S}|${W}|${SR}|${WR}" > "$CACHE_FILE"
      SESSION_PCT="${S%.*}"
      WEEKLY_PCT="${W%.*}"
      SESSION_RESET="$SR"
      WEEKLY_RESET="$WR"
    fi
  fi
else
  IFS='|' read -r S W SR WR < "$CACHE_FILE"
  SESSION_PCT="${S%.*}"
  WEEKLY_PCT="${W%.*}"
  SESSION_RESET="$SR"
  WEEKLY_RESET="$WR"
fi

# Compute time remaining from reset timestamps
NOW=$(date +%s)
SESSION_REM=""
WEEKLY_REM=""
if [ -n "$SESSION_RESET" ]; then
  SR_TS=$(parse_ts "$SESSION_RESET")
  [ "$SR_TS" -gt 0 ] && SESSION_REM=$(format_remaining $(( SR_TS - NOW )))
fi
if [ -n "$WEEKLY_RESET" ]; then
  WR_TS=$(parse_ts "$WEEKLY_RESET")
  [ "$WR_TS" -gt 0 ] && WEEKLY_REM=$(format_remaining $(( WR_TS - NOW )))
fi

SESSION_BAR=$(build_bar "${SESSION_PCT:-0}")
SESSION_COLOR=$(bar_color "${SESSION_PCT:-0}")
WEEKLY_BAR=$(build_bar "${WEEKLY_PCT:-0}")
WEEKLY_COLOR=$(bar_color "${WEEKLY_PCT:-0}")

# --- Agent/subagent tracking from transcript ---
AGENT_LINE=""
if [ -n "$TRANSCRIPT_PATH" ] && [ -f "$TRANSCRIPT_PATH" ]; then
  TAIL=$(tail -n 500 "$TRANSCRIPT_PATH" 2>/dev/null)

  # Extract Task tool_use entries: id <TAB> subagent_type <TAB> description (truncated)
  TASKS=$(echo "$TAIL" | jq -Rr '
    try fromjson |
    .message.content[]? |
    select(.type == "tool_use" and (.name == "Task" or .name == "Agent")) |
    [.id, (.input.subagent_type // "agent"), ((.input.description // "")[:40])] |
    @tsv
  ' 2>/dev/null | tail -n 5)

  # Extract completed tool_result IDs
  DONE_IDS=$(echo "$TAIL" | jq -Rr '
    try fromjson |
    .message.content[]? |
    select(.type == "tool_result") |
    .tool_use_id
  ' 2>/dev/null)

  if [ -n "$TASKS" ]; then
    PARTS=""
    while IFS=$'\t' read -r id type desc; do
      [ -z "$id" ] && continue
      label="${type}"
      [ -n "$desc" ] && label="${type}: ${desc}"
      if echo "$DONE_IDS" | grep -qx "$id"; then
        PARTS="${PARTS}${DIM}✓ ${label}${RESET}  "
      else
        PARTS="${PARTS}${YELLOW}▶ ${label}${RESET}  "
      fi
    done <<< "$TASKS"
    [ -n "$PARTS" ] && AGENT_LINE="$PARTS"
  fi
fi

# --- Output ---
if [ -n "$SESSION_PCT" ]; then
  SESSION_REM_STR="${SESSION_REM:+ ${DIM}${SESSION_REM}${RESET}}"
  WEEKLY_REM_STR="${WEEKLY_REM:+ ${DIM}${WEEKLY_REM}${RESET}}"
  printf "${CTX_COLOR}%s${RESET} ${DIM}ctx${RESET} %s%%  ${DIM}│${RESET}  ${SESSION_COLOR}5h${RESET} %s%%%b  ${WEEKLY_COLOR}7d${RESET} %s%%%b  ${DIM}│${RESET}  ${CYAN}%s${RESET}\n" \
    "$CTX_BAR" "$PCT" "$SESSION_PCT" "$SESSION_REM_STR" "$WEEKLY_PCT" "$WEEKLY_REM_STR" "$MODEL_ID"
else
  printf "${CTX_COLOR}%s${RESET} ${DIM}ctx${RESET} %s%%  ${CYAN}%s${RESET}\n" \
    "$CTX_BAR" "$PCT" "$MODEL_ID"
fi

if [ -n "$AGENT_LINE" ]; then
  printf "%b\n" "$AGENT_LINE"
fi

printf "${DIM}%s${RESET}\n" "$CWD"
