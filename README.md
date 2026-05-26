# claude-statusline

[Claude Code](https://claude.com/claude-code)용 truecolor RGB 상태줄(statusline)입니다.
한 줄 설치로 어떤 머신/계정에서든 동일한 상태줄을 재현합니다.

```
mediguard (main) | C 42% S 18% W 9% | $1.23 | +120 -34 | default | auto-edit | xhigh | think | Claude Opus 4.7
```

표시 항목:

| 세그먼트 | 의미 |
|---|---|
| `repo` | 워크스페이스/디렉터리 이름 (bold yellow) |
| `(branch)` | 현재 git 브랜치 / worktree (cyan) |
| `C / S / W` | Context · 5h Session · 7d Week 사용량 % (구간별 색상) |
| `$X.XX` | 세션 누적 비용 |
| `+N -N` | 추가/삭제된 코드 라인 수 |
| `default` | output style |
| `auto-edit` | permission mode (ask · auto-edit · plan · auto · yolo) |
| `xhigh` | reasoning effort 레벨 |
| `think` | extended thinking 활성 시 |
| `Claude Opus 4.7` | 모델 이름 (bold magenta) |

`S/W`·`$cost`·`+/-` 는 해당 데이터가 있을 때만 표시됩니다.

## 설치

```bash
curl -fsSL https://raw.githubusercontent.com/edlsy/claude-statusline/main/install.sh | bash
```

설치 후 **Claude Code를 재시작**하면 적용됩니다.

> `curl | bash`가 꺼려지면 먼저 내려받아 내용을 확인한 뒤 실행하세요:
> ```bash
> curl -fsSL https://raw.githubusercontent.com/edlsy/claude-statusline/main/install.sh -o install.sh
> less install.sh        # 검토
> bash install.sh
> ```

## 요구 사항

- **`jq`** — 설치(settings.json 병합)와 런타임(상태줄 렌더링) 양쪽에 필수.
  없으면 설치 스크립트가 **환경에 맞는 설치 방법을 안내**하고 멈춥니다
  (apt/dnf/yum/pacman/apk/zypper/brew 자동 감지, 무권한이면 단일 바이너리 다운로드 안내).
- **truecolor(24-bit) 지원 터미널** — RGB 색상을 사용합니다. WSL·iTerm2·대부분의 최신 터미널에서 동작.
- `bash`, `git`(브랜치 표시용, 없으면 그 부분만 조용히 생략).

## 설치되는 것

설치 스크립트는 다음을 생성/병합합니다 (`~/.claude`, 또는 `CLAUDE_CONFIG_DIR`):

1. `~/.claude/statusline-command.sh` — 상태줄 렌더러
2. `~/.claude/hooks/sync-permission-mode.sh` — permission mode를 `/tmp/claude-mode/<session_id>`에 캐싱하는 hook
3. `~/.claude/settings.json` — `statusLine` + `SessionStart`/`Stop` hook **병합** (기존 설정 보존, 동일 hook 중복 추가 안 함 → 재실행 안전)

커스텀 설정 경로를 쓰면:

```bash
CLAUDE_CONFIG_DIR=/path/to/.claude bash install.sh
```

## 제거

```bash
rm ~/.claude/statusline-command.sh ~/.claude/hooks/sync-permission-mode.sh
```

그리고 `~/.claude/settings.json`에서 `statusLine` 블록과 두 hook 항목을 지웁니다.
