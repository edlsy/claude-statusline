#!/bin/bash
# =============================================================================
# Portable installer for the truecolor Claude Code statusline.
#
# 이 파일 하나만 대상 머신/계정으로 복사한 뒤 실행하면, 현재 세션에서 보던
# 상태줄(repo · branch · C/S/W usage · cost · +/- · style · perm · effort ·
# think · model)을 그대로 재현합니다.
#
#   bash port-statusline.sh
#
# 동작:
#   1) ~/.claude/statusline-command.sh        설치
#   2) ~/.claude/hooks/sync-permission-mode.sh 설치
#   3) ~/.claude/settings.json 에 statusLine + SessionStart/Stop hook 병합
#      (기존 설정은 보존, 같은 hook 중복 추가 방지)
#
# 의존성: jq, git, bash, truecolor(24-bit) 지원 터미널.
# CLAUDE_CONFIG_DIR 환경변수를 설정해두면 그 경로를 ~/.claude 대신 사용합니다.
# =============================================================================
set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$CLAUDE_DIR/settings.json"

# jq 는 설치(settings.json 병합) + 런타임(상태줄 렌더링) 양쪽에 필수.
# 없으면 멈추되, 먼저 이 환경에 맞는 설치 방법을 안내한다.
if ! command -v jq >/dev/null 2>&1; then
  {
    echo "jq 가 없습니다 — statusline 설치/렌더링에 모두 필요합니다."
    echo
    echo "이 환경에서 쓸 수 있는 설치 명령:"
    if   command -v brew    >/dev/null 2>&1; then echo "  brew install jq"
    elif command -v apt-get >/dev/null 2>&1; then echo "  sudo apt-get update && sudo apt-get install -y jq"
    elif command -v dnf     >/dev/null 2>&1; then echo "  sudo dnf install -y jq"
    elif command -v yum     >/dev/null 2>&1; then echo "  sudo yum install -y jq"
    elif command -v pacman  >/dev/null 2>&1; then echo "  sudo pacman -S --noconfirm jq"
    elif command -v apk     >/dev/null 2>&1; then echo "  sudo apk add jq"
    elif command -v zypper  >/dev/null 2>&1; then echo "  sudo zypper install -y jq"
    else echo "  (알려진 패키지 매니저를 찾지 못했습니다 — 아래 무권한 방법을 쓰세요)"
    fi
    echo
    echo "패키지 매니저나 sudo 권한이 없다면, 단일 바이너리를 직접 받으세요:"
    echo '  mkdir -p "$HOME/.local/bin"'
    echo '  curl -fsSL https://github.com/jqlang/jq/releases/latest/download/jq-linux-amd64 -o "$HOME/.local/bin/jq"'
    echo '  chmod +x "$HOME/.local/bin/jq"'
    echo '  export PATH="$HOME/.local/bin:$PATH"   # 셸 설정에도 추가'
    echo '  (macOS: jq-macos-amd64 / jq-macos-arm64,  ARM 리눅스: jq-linux-arm64)'
    echo
    echo "설치 후 이 스크립트를 다시 실행하세요."
  } >&2
  exit 1
fi

mkdir -p "$CLAUDE_DIR/hooks"

# ---------------------------------------------------------------------------
# 1. statusline 메인 스크립트
# ---------------------------------------------------------------------------
cat > "$CLAUDE_DIR/statusline-command.sh" <<'STATUSLINE_EOF'
#!/bin/bash
# Claude Code statusLine command — fully color-coded truecolor RGB gradient status line

input=$(cat)

# ---------------------------------------------------------------------------
# Helper: emit a truecolor foreground escape
# Usage: rgb R G B
rgb() { printf '\033[38;2;%d;%d;%dm' "$1" "$2" "$3"; }
reset() { printf '\033[0m'; }
bold()  { printf '\033[1m'; }
dim()   { printf '\033[2m'; }

PIPE="$(dim)$(rgb 100 100 100)|$(reset)"

# ---------------------------------------------------------------------------
# 1. Repo name — bold yellow
repo_name=$(echo "$input" | jq -r '.workspace.repo.name // empty' 2>/dev/null)
if [ -z "$repo_name" ]; then
  repo_name=$(basename "$(echo "$input" | jq -r '.workspace.project_dir // empty' 2>/dev/null)")
fi
[ -z "$repo_name" ] && repo_name=$(basename "$PWD")

repo_part="$(bold)$(rgb 255 210 0)${repo_name}$(reset)"

# ---------------------------------------------------------------------------
# 2. Git branch — leaf icon + bold cyan in parentheses
branch=""
git_worktree=$(echo "$input" | jq -r '.workspace.git_worktree // empty' 2>/dev/null)
if [ -n "$git_worktree" ]; then
  branch="$git_worktree"
else
  branch=$(git -C "$(echo "$input" | jq -r '.workspace.current_dir // empty' 2>/dev/null)" \
    --no-optional-locks rev-parse --abbrev-ref HEAD 2>/dev/null)
fi
if [ -n "$branch" ]; then
  branch_part="$(bold)$(rgb 0 210 220)(${branch})$(reset)"
else
  branch_part=""
fi

# ---------------------------------------------------------------------------
# 3. Usage percentages — Context (C), Session 5h (S), Week 7d (W)
# Unified single segment. Context always shown (defaults to 0); S/W only if present.
# Context uses 20/70/90 thresholds (token-input urgency); S/W use 50/80/95
# (cumulative quota burn — earlier alerts not needed).
fmt_ctx_pct() {
  local pct="$1" color
  if   [ "$pct" -lt 20 ]; then color="$(rgb 0 220 80)"
  elif [ "$pct" -lt 70 ]; then color="$(rgb 220 200 0)"
  elif [ "$pct" -lt 90 ]; then color="$(rgb 220 130 0)"
  else                         color="$(rgb 220 40 20)"
  fi
  printf '%s%d%%%s' "$color" "$pct" "$(reset)"
}
fmt_usage_pct() {
  local pct="$1" color
  if   [ "$pct" -lt 50 ]; then color="$(rgb 0 220 80)"
  elif [ "$pct" -lt 80 ]; then color="$(rgb 220 200 0)"
  elif [ "$pct" -lt 95 ]; then color="$(rgb 220 130 0)"
  else                         color="$(rgb 220 40 20)"
  fi
  printf '%s%d%%%s' "$color" "$pct" "$(reset)"
}

ctx_pct=$(echo "$input" | jq -r '.context_window.used_percentage // 0' 2>/dev/null)
ctx_pct=${ctx_pct%.*}
[ -z "$ctx_pct" ] && ctx_pct=0

sess_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' 2>/dev/null)
week_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' 2>/dev/null)
sess_pct=${sess_pct%.*}
week_pct=${week_pct%.*}

context_part="C $(fmt_ctx_pct "$ctx_pct")"
[ -n "$sess_pct" ] && context_part="${context_part} S $(fmt_usage_pct "$sess_pct")"
[ -n "$week_pct" ] && context_part="${context_part} W $(fmt_usage_pct "$week_pct")"
usage_segments=""  # legacy var no longer used; kept to avoid downstream null

# ---------------------------------------------------------------------------
# 4. Session cost — yellow $X.XX (omit entirely if .cost or .cost.total_cost_usd absent)
cost_usd=$(echo "$input" | jq -r '.cost.total_cost_usd // empty' 2>/dev/null)
if [ -n "$cost_usd" ]; then
  cost_fmt=$(printf '%.2f' "$cost_usd" 2>/dev/null)
  cost_part="$(rgb 255 210 0)\$${cost_fmt}$(reset)"
else
  cost_part=""
fi

# ---------------------------------------------------------------------------
# 5. Code velocity — +N in green, -N in red (omit entirely if both fields absent/null)
lines_added=$(echo "$input" | jq -r '.cost.total_lines_added // empty' 2>/dev/null)
lines_removed=$(echo "$input" | jq -r '.cost.total_lines_removed // empty' 2>/dev/null)
if [ -n "$lines_added" ] || [ -n "$lines_removed" ]; then
  added_str=""
  removed_str=""
  [ -n "$lines_added" ]   && added_str="$(rgb 0 200 80)+${lines_added}$(reset)"
  [ -n "$lines_removed" ] && removed_str="$(rgb 220 40 20)-${lines_removed}$(reset)"
  if [ -n "$added_str" ] && [ -n "$removed_str" ]; then
    velocity_part="${added_str} ${removed_str}"
  elif [ -n "$added_str" ]; then
    velocity_part="${added_str}"
  else
    velocity_part="${removed_str}"
  fi
else
  velocity_part=""
fi

# ---------------------------------------------------------------------------
# 6. Output style mode — always shown (fallback to "default")
output_style=$(echo "$input" | jq -r '.output_style.name // "default"' 2>/dev/null)
[ -z "$output_style" ] && output_style="default"
mode_part="$(rgb 200 150 255)${output_style}$(reset)"

# ---------------------------------------------------------------------------
# 7. Reasoning effort — color-coded level. Omit if absent.
effort=$(echo "$input" | jq -r '.effort.level // empty' 2>/dev/null)
if [ -n "$effort" ]; then
  case "$effort" in
    low)    effort_color="$(rgb 130 130 130)" ;;
    medium) effort_color="$(rgb 100 220 255)" ;;
    high)   effort_color="$(rgb 255 170 60)"  ;;
    xhigh)  effort_color="$(rgb 255 100 50)"  ;;
    max)    effort_color="$(rgb 255 60 60)"   ;;
    *)      effort_color="$(rgb 200 200 200)" ;;
  esac
  effort_part="${effort_color}${effort}$(reset)"
else
  effort_part=""
fi

# ---------------------------------------------------------------------------
# 8. Thinking indicator — "think" text if extended thinking enabled
thinking_enabled=$(echo "$input" | jq -r '.thinking.enabled // false' 2>/dev/null)
if [ "$thinking_enabled" = "true" ]; then
  thinking_part="$(rgb 180 140 220)think$(reset)"
else
  thinking_part=""
fi

# ---------------------------------------------------------------------------
# 9. Permission mode — color = risk semantics. Read from session-keyed cache
# file populated by ~/.claude/hooks/sync-permission-mode.sh (SessionStart + Stop).
session_id=$(echo "$input" | jq -r '.session_id // empty' 2>/dev/null)
perm_mode=""
if [ -n "$session_id" ] && [ -f "/tmp/claude-mode/$session_id" ]; then
  perm_mode=$(cat "/tmp/claude-mode/$session_id" 2>/dev/null)
fi
if [ -n "$perm_mode" ]; then
  case "$perm_mode" in
    default)           perm_label="ask";       perm_color="$(rgb 130 130 130)" ;;
    acceptEdits)       perm_label="auto-edit"; perm_color="$(rgb 80 200 120)"  ;;
    plan)              perm_label="plan";      perm_color="$(rgb 90 170 230)"  ;;
    auto)              perm_label="auto";      perm_color="$(rgb 255 170 60)"  ;;
    bypassPermissions) perm_label="yolo";      perm_color="$(rgb 255 60 60)"   ;;
    *)                 perm_label="$perm_mode"; perm_color="$(rgb 200 200 200)" ;;
  esac
  perm_part="${perm_color}${perm_label}$(reset)"
else
  perm_part=""
fi

# ---------------------------------------------------------------------------
# 10. Model name — bold magenta
model_name=$(echo "$input" | jq -r '.model.display_name // .model.id // "Claude"' 2>/dev/null)
model_part="$(bold)$(rgb 200 80 220)${model_name}$(reset)"

# ---------------------------------------------------------------------------
# 11. Assemble
out="${repo_part}"
[ -n "$branch_part" ]    && out="${out} ${branch_part}"
out="${out} ${PIPE} ${context_part}"
[ -n "$cost_part" ]      && out="${out} ${PIPE} ${cost_part}"
[ -n "$velocity_part" ]  && out="${out} ${PIPE} ${velocity_part}"
out="${out} ${PIPE} ${mode_part}"
[ -n "$perm_part" ]      && out="${out} ${PIPE} ${perm_part}"
[ -n "$effort_part" ]    && out="${out} ${PIPE} ${effort_part}"
[ -n "$thinking_part" ]  && out="${out} ${PIPE} ${thinking_part}"
out="${out} ${PIPE} ${model_part}"

printf '%s' "$out"
STATUSLINE_EOF
chmod +x "$CLAUDE_DIR/statusline-command.sh"

# ---------------------------------------------------------------------------
# 2. permission-mode 동기화 hook
# ---------------------------------------------------------------------------
cat > "$CLAUDE_DIR/hooks/sync-permission-mode.sh" <<'HOOK_EOF'
#!/bin/bash
# Sync Claude Code's permission_mode into a session-keyed cache file
# so statusline-command.sh can display it.
#
# Registered on:
#   - SessionStart : initialize using settings.json's defaultMode (stdin's
#                    permission_mode may not yet reflect post-apply state).
#   - Stop         : capture mid-session mode (stdin's permission_mode is
#                    authoritative for the current runtime state).
#
# Cache layout: /tmp/claude-mode/<session_id>
# Auto-cleaned on reboot via /tmp.

set -u

input=$(cat)
session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
[ -z "$session_id" ] && exit 0

event=$(printf '%s' "$input" | jq -r '.hook_event_name // empty' 2>/dev/null)
stdin_mode=$(printf '%s' "$input" | jq -r '.permission_mode // empty' 2>/dev/null)

# Resolve the mode to record. Different sources are trusted per event:
#   SessionStart → settings.json defaultMode is authoritative
#   Stop / other → stdin permission_mode is authoritative
mode=""
if [ "$event" = "SessionStart" ]; then
  mode=$(jq -r '.permissions.defaultMode // empty' ~/.claude/settings.json 2>/dev/null)
  # Fallback chain if settings.json is missing/incomplete
  [ -z "$mode" ] && mode="$stdin_mode"
  [ -z "$mode" ] && mode="default"
else
  mode="$stdin_mode"
  # If stdin gave us nothing (unexpected), use settings.json as last resort
  if [ -z "$mode" ]; then
    mode=$(jq -r '.permissions.defaultMode // "default"' ~/.claude/settings.json 2>/dev/null)
  fi
fi

mkdir -p /tmp/claude-mode 2>/dev/null
printf '%s\n' "$mode" > "/tmp/claude-mode/$session_id"

exit 0
HOOK_EOF
chmod +x "$CLAUDE_DIR/hooks/sync-permission-mode.sh"

# ---------------------------------------------------------------------------
# 3. settings.json 병합 (기존 설정 보존, 동일 hook 중복 방지)
# ---------------------------------------------------------------------------
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"

SL_CMD="bash $CLAUDE_DIR/statusline-command.sh"
HOOK_CMD="bash $CLAUDE_DIR/hooks/sync-permission-mode.sh"

tmp=$(mktemp)
jq --arg sl "$SL_CMD" --arg hook "$HOOK_CMD" '
  def addhook(arr):
    ((arr // []) | map(select((.hooks[0].command // "") != $hook)))
    + [{hooks: [{type: "command", command: $hook}]}];
  .statusLine = {type: "command", command: $sl}
  | .hooks = (.hooks // {})
  | .hooks.SessionStart = addhook(.hooks.SessionStart)
  | .hooks.Stop         = addhook(.hooks.Stop)
' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"

echo "✓ statusline 설치 완료: $CLAUDE_DIR"
echo "  - statusline-command.sh"
echo "  - hooks/sync-permission-mode.sh"
echo "  - settings.json (statusLine + SessionStart/Stop hook 병합됨)"
echo
echo "Claude Code를 재시작하면 상태줄이 적용됩니다."
echo "퍼센트(C/S/W)·cost·+/- 는 데이터가 있을 때만 표시됩니다."
