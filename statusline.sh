#!/usr/bin/env bash
input=$(cat)

MODEL_ID=$(echo "$input" | jq -r '.model.id // "claude"')
CWD=$(echo "$input" | jq -r '.workspace.current_dir // ""' | sed "s|$HOME|~|")
USED_TOKENS=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
CTX_SIZE=$(echo "$input" | jq -r '.context_window.context_window_size // 200000')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)

# Format token counts as e.g. "15k" or "200k"
format_k() {
  local n=$1
  if [ "$n" -ge 1000 ]; then
    echo "$((n / 1000))k"
  else
    echo "${n}"
  fi
}

USED_FMT=$(format_k "$USED_TOKENS")
CTX_FMT=$(format_k "$CTX_SIZE")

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

# --- Context window bar ---
CTX_BAR=$(build_bar "$PCT")
CTX_COLOR=$(bar_color "$PCT")

# --- Session & weekly quota (cached 60s) ---
CACHE_FILE="/tmp/claude_usage_cache"
CACHE_MAX_AGE=60
SESSION_PCT=""
WEEKLY_PCT=""

cache_is_stale() {
  [ ! -f "$CACHE_FILE" ] && return 0
  local mtime
  mtime=$(stat -c %Y "$CACHE_FILE" 2>/dev/null || stat -f %m "$CACHE_FILE" 2>/dev/null || echo 0)
  [ $(( $(date +%s) - mtime )) -gt $CACHE_MAX_AGE ]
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
    if [ -n "$S" ] && [ -n "$W" ]; then
      echo "${S}|${W}" > "$CACHE_FILE"
      SESSION_PCT="${S%.*}"
      WEEKLY_PCT="${W%.*}"
    fi
  fi
else
  IFS='|' read -r S W < "$CACHE_FILE"
  SESSION_PCT="${S%.*}"
  WEEKLY_PCT="${W%.*}"
fi

SESSION_BAR=$(build_bar "${SESSION_PCT:-0}")
SESSION_COLOR=$(bar_color "${SESSION_PCT:-0}")
WEEKLY_BAR=$(build_bar "${WEEKLY_PCT:-0}")
WEEKLY_COLOR=$(bar_color "${WEEKLY_PCT:-0}")

# --- Output ---
if [ -n "$SESSION_PCT" ]; then
  printf "${CTX_COLOR}%s${RESET} ${DIM}ctx${RESET} %s%%  ${DIM}│${RESET}  ${SESSION_COLOR}5h${RESET} %s%%  ${WEEKLY_COLOR}7d${RESET} %s%%  ${DIM}│${RESET}  ${CYAN}%s${RESET}\n" \
    "$CTX_BAR" "$PCT" "$SESSION_PCT" "$WEEKLY_PCT" "$MODEL_ID"
  printf "${DIM}%s${RESET}\n" "$CWD"
else
  printf "${CTX_COLOR}%s${RESET} ${DIM}ctx${RESET} %s%%  ${CYAN}%s${RESET}\n" \
    "$CTX_BAR" "$PCT" "$MODEL_ID"
  printf "${DIM}%s${RESET}\n" "$CWD"
fi
