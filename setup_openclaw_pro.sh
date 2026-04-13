#!/usr/bin/env bash

set -euo pipefail

STATE_DIR="${HOME}/.openclaw"
CONFIG_PATH="${STATE_DIR}/openclaw.json"
EXT_DIR="${STATE_DIR}/extensions"
PLUGIN_SOURCE_ROOT="${STATE_DIR}/plugin-sources"
LARK_PLUS_DIR="${EXT_DIR}/openclaw-lark-plus"
LARK_PLUS_REPO_DIR="${PLUGIN_SOURCE_ROOT}/openclaw-lark-plus"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEFAULT_ZIP_REL="bank-product-matcher-agent-v0.1.3.zip"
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

update_openclaw_config() {
  local local_base_url="$1"
  local local_api_key="$2"
  local local_model="$3"
  local enable_lossless="$4"
  local enable_memory="$5"
  local enable_lark_plus="$6"
  local disable_old_lark="$7"

  mkdir -p "$STATE_DIR"
  if [[ ! -f "$CONFIG_PATH" ]]; then
    printf '{}\n' > "$CONFIG_PATH"
  fi

  python3 - "$CONFIG_PATH" "$local_base_url" "$local_api_key" "$local_model" "$enable_lossless" "$enable_memory" "$enable_lark_plus" "$disable_old_lark" <<'INNERPY'
import json
import pathlib
import sys

config_path = pathlib.Path(sys.argv[1])
local_base_url = sys.argv[2]
local_api_key = sys.argv[3]
local_model = sys.argv[4]
enable_lossless = sys.argv[5] == "1"
enable_memory = sys.argv[6] == "1"
enable_lark_plus = sys.argv[7] == "1"
disable_old_lark = sys.argv[8] == "1"

obj = json.loads(config_path.read_text() or "{}")
obj.setdefault("models", {})
obj["models"]["mode"] = obj["models"].get("mode", "merge")
providers = obj["models"].setdefault("providers", {})
providers["local-proxy"] = {
    "baseUrl": local_base_url,
    "apiKey": local_api_key,
    "api": "openai-completions",
    "models": [{
        "id": local_model,
        "name": f"Local {local_model}",
        "reasoning": False,
        "input": ["text"],
        "cost": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0},
        "contextWindow": 128000,
        "maxTokens": 16384
    }]
}

agents = obj.setdefault("agents", {})
defaults = agents.setdefault("defaults", {})
defaults["model"] = {"primary": f"local-proxy/{local_model}"}

plugins = obj.setdefault("plugins", {})
allow = plugins.setdefault("allow", [])
entries = plugins.setdefault("entries", {})
installs = plugins.setdefault("installs", {})
slots = plugins.setdefault("slots", {})

def add_allow(name):
    if name not in allow:
        allow.append(name)

if enable_lossless:
    add_allow("lossless-claw")
    entries.setdefault("lossless-claw", {"enabled": True, "config": {}})
    slots["contextEngine"] = "lossless-claw"

if enable_memory:
    add_allow("memory-core")
    entries.setdefault("memory-core", {"enabled": True})
    slots["memory"] = "memory-core"

if enable_lark_plus:
    add_allow("openclaw-lark-plus")
    entries["openclaw-lark-plus"] = {"enabled": True, "config": {}}

if disable_old_lark:
    entries["openclaw-lark"] = {"enabled": False, "config": {}}
    entries["feishu"] = {"enabled": False}
    allow[:] = [x for x in allow if x not in ("openclaw-lark", "feishu")]

channels = obj.setdefault("channels", {})
feishu = channels.setdefault("feishu", {})
feishu["streaming"] = True
footer = feishu.setdefault("footer", {})
footer["elapsed"] = True
footer["status"] = True
feishu["threadSession"] = True
feishu["requireMention"] = True

config_path.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n")
INNERPY
}

prepare_lark_plus_plugin() {
  mkdir -p "$EXT_DIR" "$PLUGIN_SOURCE_ROOT"

  if [[ -d "$LARK_PLUS_DIR/.git" && ! -e "$LARK_PLUS_REPO_DIR" ]]; then
    mv "$LARK_PLUS_DIR" "$LARK_PLUS_REPO_DIR"
  fi

  if [[ -d "$LARK_PLUS_REPO_DIR/.git" ]]; then
    if ask_yes_no "检测到已存在 openclaw-lark-plus，是否 git pull 更新" "y"; then
      git -C "$LARK_PLUS_REPO_DIR" pull --ff-only
    fi
  else
    git clone https://github.com/WAYLON/openclaw-lark-plus.git "$LARK_PLUS_REPO_DIR"
  fi

  (cd "$LARK_PLUS_REPO_DIR" && npm install)

  local runtime_dir="${LARK_PLUS_REPO_DIR}/src/plugin"
  if [[ ! -f "$runtime_dir/package.json" ]]; then
    cat > "$runtime_dir/package.json" <<'EOF'
{
  "name": "openclaw-lark-plus",
  "version": "1.0.0",
  "private": true,
  "main": "index.js",
  "openclaw": {
    "extensions": [
      "./index.js"
    ]
  }
}
EOF
  fi

  openclaw plugins install "$runtime_dir" --link --force --dangerously-force-unsafe-install
}

plugin_exists() {
  local plugin_id="$1"
  [[ -f "${EXT_DIR}/${plugin_id}/openclaw.plugin.json" ]]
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
agents = obj.get("agents", {}).get("list", {})
raise SystemExit(0 if agent_id in agents else 1)
PY
  then
    return 0
  fi

  local workspace_path="${STATE_DIR}/workspace-${agent_id}"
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

say "开始交互式配置 OpenClaw Pro"

if command -v openclaw >/dev/null 2>&1; then
  say "当前 OpenClaw 版本: $(openclaw --version)"
else
  warn "当前未安装 openclaw CLI"
fi

if ask_yes_no "是否现在安装 OpenClaw CLI 本体" "y"; then
  INSTALL_METHOD="$(ask 'CLI 安装方式：npm / installer' 'npm')"
  if [[ "$INSTALL_METHOD" == "installer" ]]; then
    curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install-cli.sh | bash
  else
    npm install -g openclaw@latest
  fi
  say "CLI 安装完成"
  openclaw --version || true
fi

if ask_yes_no "是否打开 OpenClaw macOS App 官方页面" "y"; then
  open 'https://docs.openclaw.ai/macos' || true
  warn '请按官方页面安装 OpenClaw.app；官方当前口径是 App 依赖外部 openclaw CLI。'
fi

if command -v openclaw >/dev/null 2>&1; then
  if ask_yes_no "是否现在执行 openclaw onboard --install-daemon 初始化 gateway" "y"; then
    openclaw onboard --install-daemon
  fi
fi

LOCAL_BASE_URL="$(ask '本地 OpenAI 兼容接口 baseUrl' 'http://127.0.0.1:8080/v1')"
LOCAL_MODEL="$(ask '本地模型名称' 'gpt-5.4')"
LOCAL_API_KEY="$(ask '本地模型密钥' 'pwd')"

ENABLE_LOSSLESS=0
if ask_yes_no "是否启用 lossless-claw 作为 context engine" "y"; then
  if plugin_exists "lossless-claw"; then
    ENABLE_LOSSLESS=1
  else
    warn "lossless-claw 当前未安装，已跳过写入配置"
  fi
fi

ENABLE_MEMORY=0
if ask_yes_no "是否启用 memory-core 作为 memory plugin" "y"; then
  if plugin_exists "memory-core"; then
    ENABLE_MEMORY=1
  else
    warn "memory-core 当前未安装，已跳过写入配置"
  fi
fi

ENABLE_LARK_PLUS=0
if ask_yes_no "是否接入 openclaw-lark-plus" "y"; then
  ENABLE_LARK_PLUS=1
  prepare_lark_plus_plugin
fi

TEMPLATE_PATH=""
if ask_yes_no "是否为新扫码用户配置默认 workspace 模板" "y"; then
  TEMPLATE_PATH="$(ask '请输入模板 workspace 路径' "${HOME}/.openclaw/workspace-bank-matcher")"
fi

DISABLE_OLD_LARK=0
if ask_yes_no "是否禁用旧的 openclaw-lark/feishu 插件以避免通道冲突" "y"; then
  DISABLE_OLD_LARK=1
fi

update_openclaw_config \
  "$LOCAL_BASE_URL" \
  "$LOCAL_API_KEY" \
  "$LOCAL_MODEL" \
  "$ENABLE_LOSSLESS" \
  "$ENABLE_MEMORY" \
  "$ENABLE_LARK_PLUS" \
  "$DISABLE_OLD_LARK"

say "openclaw.json 已更新: $CONFIG_PATH"
if [[ -n "$TEMPLATE_PATH" ]]; then
  warn "当前 OpenClaw 2026.4.11 不接受 channels.feishu.plus.*；模板路径未自动写入配置，请在后续接入 lark-plus 时手动使用: $TEMPLATE_PATH"
fi

if command -v openclaw >/dev/null 2>&1; then
if ask_yes_no "是否现在检查 gateway 状态" "y"; then
  openclaw gateway status || true
fi

say "已默认启用 Feishu 配置：streaming / footer.elapsed / footer.status / threadSession / requireMention"
fi

if ask_yes_no "是否现在安装或修复 ClawStore" "y"; then
  openclaw plugins install @clawstore/clawstore
  openclaw clawstore doctor || true
fi

if ask_yes_no "是否现在安装 bank-product-matcher-agent-v0.1.3.zip" "y"; then
  ZIP_PATH="$(ask '请输入 zip 路径（默认使用项目相对路径）' "$DEFAULT_ZIP_PATH")"
  TARGET_AGENT="$(ask '请输入目标 agent id（例如 bank-matcher 或飞书用户 openId）')"
  ensure_agent_exists "$TARGET_AGENT"
  openclaw clawstore install "$ZIP_PATH" --agent "$TARGET_AGENT"
  if ask_yes_no "是否安装银行匹配所需的 pandas/openpyxl（推荐）" "y"; then
    install_bank_matcher_python_deps "$TARGET_AGENT" || true
  fi
fi

cat <<'OUTRO'

后续建议顺序：

1. openclaw onboard --install-daemon
2. openclaw lark-plus-install
3. admin 在飞书里发 /feishu register
4. admin 发 /feishu approve reg-xxxxx
5. openclaw gateway restart
6. openclaw clawstore install ./bank-product-matcher-agent-v0.1.3.zip --agent <target-agent>

OUTRO
