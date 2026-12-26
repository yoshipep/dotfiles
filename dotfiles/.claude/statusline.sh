#!/bin/bash

DATA=$(cat)

MODEL=$(echo "$DATA" | grep -oP '"display_name"\s*:\s*"\K[^"]+' 2>/dev/null)
REM_PCT=$(echo "$DATA" | grep -oP '"remaining_percentage"\s*:\s*\K\d+' 2>/dev/null | head -1)

# Subscription usage: rate_limits.{five_hour,seven_day}.{used_percentage,resets_at}.
# Absent with an API key and before the session's first reply, so every piece is optional.
# Scoped to each window's own {...}: context_window has a used_percentage too.
limit_field() {  # window field
    echo "$DATA" | grep -oP "\"$1\"\\s*:\\s*\\{[^}]*\\}" | head -1 |
        grep -oP "\"$2\"\\s*:\\s*\"?\\K[^\",}]+" | head -1
}
FIVE_PCT=$(limit_field five_hour used_percentage)
WEEK_PCT=$(limit_field seven_day used_percentage)
FIVE_RESET=$(limit_field five_hour resets_at)
[ -n "$FIVE_PCT" ] && FIVE_PCT=$(LC_ALL=C printf '%.0f' "$FIVE_PCT" 2>/dev/null)
[ -n "$WEEK_PCT" ] && WEEK_PCT=$(LC_ALL=C printf '%.0f' "$WEEK_PCT" 2>/dev/null)
# Epoch seconds or an ISO timestamp: date reads either, local time out.
if [[ "$FIVE_RESET" =~ ^[0-9]+$ ]]; then
    FIVE_RESET=$(date -d "@$FIVE_RESET" +%H:%M 2>/dev/null)
elif [ -n "$FIVE_RESET" ]; then
    FIVE_RESET=$(date -d "$FIVE_RESET" +%H:%M 2>/dev/null)
fi

BRANCH=$(git branch --show-current 2>/dev/null)
DIRTY=$(git status --porcelain 2>/dev/null | wc -l)
DIFF_STAT=$(git diff --shortstat 2>/dev/null)
ADDED=$(echo "$DIFF_STAT" | grep -oP '\d+(?= insertion)' || echo "0")
REMOVED=$(echo "$DIFF_STAT" | grep -oP '\d+(?= deletion)' || echo "0")

# Gruvbox colors
YELLOW='\033[38;2;215;153;33m'
GREEN='\033[38;2;0;215;95m'
BLUE='\033[38;2;131;165;152m'
ORANGE='\033[38;2;254;128;25m'
RED='\033[38;2;251;73;52m'
GRAY='\033[38;2;146;131;116m'
RESET='\033[0m'

if [ "${REM_PCT}" -le 20 ] 2>/dev/null; then
    CTX_COLOR=$RED
elif [ "${REM_PCT}" -le 40 ] 2>/dev/null; then
    CTX_COLOR=$ORANGE
else
    CTX_COLOR=$GREEN
fi

# Used, not remaining: the opposite scale to ctx.
used_color() {
    if [ "$1" -ge 80 ] 2>/dev/null; then echo "$RED"
    elif [ "$1" -ge 60 ] 2>/dev/null; then echo "$ORANGE"
    else echo "$GREEN"; fi
}

OUT="${BLUE}${MODEL}${RESET}"
OUT+=" ${GRAY}│${RESET} ctx: ${CTX_COLOR}${REM_PCT}%${RESET}"
if [ -n "$FIVE_PCT" ] || [ -n "$WEEK_PCT" ]; then
    OUT+=" ${GRAY}│${RESET} "
    if [ -n "$FIVE_PCT" ]; then
        OUT+="5h: $(used_color "$FIVE_PCT")${FIVE_PCT}%${RESET}"
        [ -n "$FIVE_RESET" ] && OUT+=" ${GRAY}↻${FIVE_RESET}${RESET}"
    fi
    [ -n "$FIVE_PCT" ] && [ -n "$WEEK_PCT" ] && OUT+=" ${GRAY}·${RESET} "
    [ -n "$WEEK_PCT" ] && OUT+="7d: $(used_color "$WEEK_PCT")${WEEK_PCT}%${RESET}"
fi
OUT+=" ${GRAY}│${RESET} "

if [ -n "$BRANCH" ]; then
    if [ "$DIRTY" -gt 0 ]; then
        OUT+="${YELLOW}${BRANCH} ●${RESET}"
    else
        OUT+="${GREEN}${BRANCH}${RESET}"
    fi
    if [ -n "$DIFF_STAT" ]; then
        OUT+=" ${GREEN}+${ADDED}${RESET} ${RED}-${REMOVED}${RESET}"
    fi
else
    OUT+="${GRAY}no git${RESET}"
fi

echo -e "$OUT"
