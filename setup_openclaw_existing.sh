#!/usr/bin/env bash

set -euo pipefail

STATE_DIR="${HOME}/.openclaw"
CONFIG_PATH="${STATE_DIR}/openclaw.json"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEFAULT_ZIP_REL="bank-product-matcher-agent-v0.1.4.zip"
DEFAULT_ZIP_PATH="${PROJECT_DIR}/${DEFAULT_ZIP_REL}"

say() {
  printf '\n[%s] %s\n' "openclaw-pro" "$1"
}

warn() {
  printf '\n[warn] %s\n' "$1"
}

ask() {
  local prompt="$1"
  local default="${2:-}"
  local answer
  if [[ -n "$default" ]]; then
    read -r -p "$prompt [$default]: " answer
    printf '%s' "${answer:-$default}"
  else
    read -r -p "$prompt: " answer
    printf '%s' "$answer"
  fi
}

ask_yes_no() {
  local prompt="$1"
  local default="${2:-y}"
  local suffix="[Y/n]"
  local fallback="y"
  if [[ "$default" == "n" ]]; then
    suffix="[y/N]"
    fallback="n"
  fi

  while true; do
    local answer
    read -r -p "$prompt $suffix " answer
    answer="${answer:-$fallback}"
    case "${answer,,}" in
      y|yes) return 0 ;;
      n|no) return 1 ;;
      *) warn "请输入 y 或 n" ;;
    esac
  done
}

plugin_exists() {
  local plugin_id="$1"
  [[ -f "${STATE_DIR}/extensions/${plugin_id}/openclaw.plugin.json" ]]
}

normalize_agent_id() {
  local raw="$1"
  raw="${raw#${raw%%[![:space:]]*}}"
  raw="${raw%${raw##*[![:space:]]}}"
  raw="${raw// /-}"
  printf '%s' "$raw"
}

ensure_agent_exists() {
  local agent_id="$1"
  if [[ -z "$agent_id" || "$agent_id" == "main" ]]; then
    return 0
  fi

  if python3 - "$CONFIG_PATH" "$agent_id" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
agent_id = sys.argv[2]
if not path.exists():
    raise SystemExit(1)
obj = json.loads(path.read_text() or "{}")
agents = obj.get("agents", {}).get("list", [])
for item in agents:
    if isinstance(item, dict) and item.get("id") == agent_id:
        raise SystemExit(0)
raise SystemExit(1)
PY
  then
    return 0
  fi

  local workspace_path="${STATE_DIR}/workspaces/${agent_id}"
  say "目标 agent 不存在，自动创建: ${agent_id}"
  openclaw agents add "$agent_id" --workspace "$workspace_path"
}

lookup_agent_workspace() {
  local agent_id="$1"
  python3 - "$CONFIG_PATH" "$agent_id" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
agent_id = sys.argv[2]
if not path.exists():
    raise SystemExit(1)
obj = json.loads(path.read_text() or "{}")
if agent_id in ("", "main"):
    print(str(path.parent / "workspace"))
    raise SystemExit(0)
agents = obj.get("agents", {}).get("list", [])
for item in agents:
    if isinstance(item, dict) and item.get("id") == agent_id:
        workspace = item.get("workspace")
        if workspace:
            print(workspace)
            raise SystemExit(0)
raise SystemExit(1)
PY
}

resolve_feishu_bound_agent() {
  local input_id="$1"
  python3 - "$CONFIG_PATH" "$input_id" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
input_id = sys.argv[2]
if not path.exists():
    raise SystemExit(1)
obj = json.loads(path.read_text() or "{}")
for item in obj.get("bindings", []):
    if not isinstance(item, dict):
        continue
    match = item.get("match") or {}
    peer = match.get("peer") or {}
    if (
        match.get("channel") == "feishu"
        and peer.get("kind") == "direct"
        and peer.get("id") == input_id
        and item.get("agentId")
    ):
        print(item["agentId"])
        raise SystemExit(0)
raise SystemExit(1)
PY
}

describe_feishu_binding() {
  local input_id="$1"
  python3 - "$CONFIG_PATH" "$input_id" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
input_id = sys.argv[2]
if not path.exists():
    raise SystemExit(1)
obj = json.loads(path.read_text() or "{}")
for item in obj.get("bindings", []):
    if not isinstance(item, dict):
        continue
    match = item.get("match") or {}
    peer = match.get("peer") or {}
    if (
        match.get("channel") == "feishu"
        and peer.get("kind") == "direct"
        and peer.get("id") == input_id
    ):
        print(f"agentId={item.get('agentId','')}")
        print(f"accountId={match.get('accountId','')}")
        raise SystemExit(0)
raise SystemExit(1)
PY
}

install_bank_matcher_python_deps() {
  local agent_id="$1"
  local workspace_path
  workspace_path="$(lookup_agent_workspace "$agent_id")" || {
    warn "未找到 agent 工作区，跳过 pandas/openpyxl 安装"
    return 1
  }
  local installer="${workspace_path}/skills/bank-matching-from-workbook/scripts/install_python_deps.sh"
  if [[ ! -f "$installer" ]]; then
    warn "未找到依赖安装脚本：$installer"
    return 1
  fi
  bash "$installer"
}

if ! command -v openclaw >/dev/null 2>&1; then
  warn "未检测到 openclaw CLI。请先运行: ${PROJECT_DIR}/setup_openclaw_from_scratch.sh"
  exit 1
fi

say "继续配置已安装的 OpenClaw"
say "当前 OpenClaw 版本: $(openclaw --version)"
say "第一支脚本已负责模型、memory、lark-plus、Feishu 默认项和 ClawStore；这里继续安装业务 Agent"

if ask_yes_no "是否现在安装 bank-product-matcher-agent-v0.1.4.zip" "y"; then
  ZIP_PATH="$(ask '请输入 zip 路径（默认使用项目相对路径）' "$DEFAULT_ZIP_PATH")"
  TARGET_AGENT_RAW="$(ask '请输入目标 agent id（例如 bank-matcher 或飞书用户 openId）' 'bank-matcher')"
  TARGET_AGENT="$(normalize_agent_id "$TARGET_AGENT_RAW")"
  if [[ "$TARGET_AGENT_RAW" != "$TARGET_AGENT" ]]; then
    warn "agent id 已规范化: ${TARGET_AGENT_RAW} -> ${TARGET_AGENT}"
  fi
  if [[ ! "$TARGET_AGENT" =~ ^[A-Za-z0-9._-]+$ ]]; then
    warn "agent id 只允许字母、数字、下划线、点和中划线：${TARGET_AGENT}"
    exit 1
  fi
  if BINDING_INFO="$(describe_feishu_binding "$TARGET_AGENT" 2>/dev/null)"; then
    say "检测到该飞书 openId 的当前绑定："
    printf '%s\n' "$BINDING_INFO"
  fi
  if BOUND_AGENT="$(resolve_feishu_bound_agent "$TARGET_AGENT" 2>/dev/null)"; then
    if [[ -n "$BOUND_AGENT" && "$BOUND_AGENT" != "$TARGET_AGENT" ]]; then
      say "检测到该飞书 openId 已绑定到 agent: ${BOUND_AGENT}，将安装到现有绑定 agent"
      TARGET_AGENT="$BOUND_AGENT"
    fi
  fi
  ensure_agent_exists "$TARGET_AGENT"
  RESOLVED_WORKSPACE="$(lookup_agent_workspace "$TARGET_AGENT" 2>/dev/null || true)"
  say "将安装到 agent: ${TARGET_AGENT}${RESOLVED_WORKSPACE:+ (workspace: ${RESOLVED_WORKSPACE})}"
  openclaw clawstore install "$ZIP_PATH" --agent "$TARGET_AGENT"
  if ask_yes_no "是否安装银行匹配所需的 pandas/openpyxl（推荐）" "y"; then
    install_bank_matcher_python_deps "$TARGET_AGENT" || true
  fi
fi

if ask_yes_no "是否现在重启 gateway" "y"; then
  openclaw gateway restart
fi

cat <<'OUTRO'

这支脚本只负责业务 Agent：

1. 安装 bank-product-matcher-agent@0.1.4
2. 安装 pandas / openpyxl
3. 可选重启 gateway

OUTRO
