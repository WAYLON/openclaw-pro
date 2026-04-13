#!/usr/bin/env bash

set -euo pipefail

STATE_DIR="${HOME}/.openclaw"
CONFIG_PATH="${STATE_DIR}/openclaw.json"
EXT_DIR="${STATE_DIR}/extensions"
PLUGIN_SOURCE_ROOT="${STATE_DIR}/plugin-sources"
LARK_PLUS_DIR="${EXT_DIR}/openclaw-lark-plus"
LARK_PLUS_REPO_DIR="${PLUGIN_SOURCE_ROOT}/openclaw-lark-plus"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"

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
  [[ -f "${EXT_DIR}/${plugin_id}/openclaw.plugin.json" ]]
}

ensure_clawstore_installed() {
  if plugin_exists "clawstore"; then
    say "检测到 clawstore 已安装，先删除旧目录再重装"
    rm -rf "${EXT_DIR}/clawstore"
  fi
  openclaw plugins install @clawstore/clawstore
}

install_openclaw_app() {
  local dmg_url="https://github.com/openclaw/openclaw/releases/download/v2026.4.11/OpenClaw-2026.4.11.dmg"
  local dmg_path="/tmp/OpenClaw-2026.4.11.dmg"
  local mount_point="/Volumes/OpenClaw"

  say "下载 OpenClaw.app 安装包"
  curl -L "$dmg_url" -o "$dmg_path"

  say "挂载 dmg"
  hdiutil attach "$dmg_path" -nobrowse >/dev/null

  say "安装 OpenClaw.app 到 /Applications"
  rm -rf /Applications/OpenClaw.app
  cp -R "${mount_point}/OpenClaw.app" /Applications/

  say "卸载 dmg"
  hdiutil detach "$mount_point" >/dev/null || true
}

ensure_memory_core_installed() {
  say "安装 memory-core 插件"
  openclaw plugins install memory-core --force
}

ensure_memory_lancedb_pro_installed() {
  say "安装 memory-lancedb-pro 插件"
  openclaw plugins install memory-lancedb-pro@beta --force --dangerously-force-unsafe-install
}

ensure_lossless_claw_installed() {
  say "安装 lossless-claw skill"
  openclaw skills install lossless-claw --force
}

ensure_recommended_skills_installed() {
  local installs=(
    "opencli-skill|opencli"
    "web-access|web-access"
    "document-pro|document-pro"
    "excel-xlsx|excel-xlsx"
    "openclaw-agent-browser|agent-browser"
    "skill-vetter|skill-vetter"
    "self-improving-agent|self-improving-agent"
  )
  local pair
  local install_id
  local runtime_id
  for pair in "${installs[@]}"; do
    install_id="${pair%%|*}"
    runtime_id="${pair##*|}"
    if openclaw skills info "$runtime_id" >/dev/null 2>&1; then
      say "skill 已可用，跳过安装: ${runtime_id}"
      continue
    fi
    say "安装 skill: ${install_id}"
    openclaw skills install "$install_id" --force
  done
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

  if plugin_exists "openclaw-lark-plus"; then
    openclaw plugins install "$runtime_dir" --link --dangerously-force-unsafe-install
  else
    openclaw plugins install "$runtime_dir" --link --dangerously-force-unsafe-install
  fi
}

update_plugin_slots() {
  local enable_lossless="$1"
  local enable_memory_lancedb_pro="$2"
  local embedding_base_url="$3"
  local embedding_model="$4"
  local embedding_dimensions="$5"
  local embedding_api_key="$6"

  mkdir -p "$STATE_DIR"
  if [[ ! -f "$CONFIG_PATH" ]]; then
    printf '{}\n' > "$CONFIG_PATH"
  fi

  python3 - "$CONFIG_PATH" "$enable_lossless" "$enable_memory_lancedb_pro" "$embedding_base_url" "$embedding_model" "$embedding_dimensions" "$embedding_api_key" <<'INNERPY'
import json
import pathlib
import sys

config_path = pathlib.Path(sys.argv[1])
enable_lossless = sys.argv[2] == "1"
enable_memory_lancedb_pro = sys.argv[3] == "1"
embedding_base_url = sys.argv[4]
embedding_model = sys.argv[5]
embedding_dimensions = int(sys.argv[6]) if sys.argv[6] else 0
embedding_api_key = sys.argv[7]

obj = json.loads(config_path.read_text() or "{}")
agents = obj.setdefault("agents", {})
defaults = agents.setdefault("defaults", {})
compaction = defaults.setdefault("compaction", {})
compaction["reserveTokensFloor"] = 4000

plugins = obj.setdefault("plugins", {})
allow = plugins.setdefault("allow", [])
entries = plugins.setdefault("entries", {})
slots = plugins.setdefault("slots", {})

def add_allow(name):
    if name not in allow:
        allow.append(name)

if enable_lossless:
    # OpenClaw 2026.4.11 treats lossless-claw as a workspace skill, not a plugin slot.
    pass

if enable_memory_lancedb_pro:
    add_allow("memory-lancedb-pro")
    allow[:] = [x for x in allow if x not in ("memory-core", "memory-lancedb")]
    entries.pop("memory-core", None)
    entries.pop("memory-lancedb", None)
    entries["memory-lancedb-pro"] = {
        "enabled": True,
        "config": {
            "embedding": {
                "provider": "openai-compatible",
                "baseURL": embedding_base_url,
                "model": embedding_model,
                "dimensions": embedding_dimensions,
                "apiKey": embedding_api_key
            },
            "sessionStrategy": "none",
            "autoCapture": True,
            "autoRecall": True
        }
    }
    installs = plugins.setdefault("installs", {})
    installs.setdefault("memory-lancedb-pro", {
        "source": "npm",
        "spec": "memory-lancedb-pro@beta",
        "installPath": str(pathlib.Path(config_path).parent / "extensions" / "memory-lancedb-pro"),
        "version": "1.1.0-beta.9",
        "resolvedName": "memory-lancedb-pro",
        "resolvedVersion": "1.1.0-beta.9",
        "resolvedSpec": "memory-lancedb-pro@1.1.0-beta.9"
    })
    slots["memory"] = "memory-lancedb-pro"

config_path.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n")
INNERPY
}

update_runtime_config() {
  local local_base_url="$1"
  local local_api_key="$2"
  local local_model="$3"
  local enable_lark_plus="$4"
  local disable_old_lark="$5"

  mkdir -p "$STATE_DIR"
  if [[ ! -f "$CONFIG_PATH" ]]; then
    printf '{}\n' > "$CONFIG_PATH"
  fi

  python3 - "$CONFIG_PATH" "$local_base_url" "$local_api_key" "$local_model" "$enable_lark_plus" "$disable_old_lark" <<'INNERPY'
import json
import pathlib
import sys

config_path = pathlib.Path(sys.argv[1])
local_base_url = sys.argv[2]
local_api_key = sys.argv[3]
local_model = sys.argv[4]
enable_lark_plus = sys.argv[5] == "1"
disable_old_lark = sys.argv[6] == "1"

obj = json.loads(config_path.read_text() or "{}")
models = obj.setdefault("models", {})
models["mode"] = models.get("mode", "merge")
providers = models.setdefault("providers", {})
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
        "contextWindow": 272000,
        "maxTokens": 128000
    }]
}

agents = obj.setdefault("agents", {})
defaults = agents.setdefault("defaults", {})
defaults["model"] = {"primary": f"local-proxy/{local_model}"}
compaction = defaults.setdefault("compaction", {})
compaction["reserveTokensFloor"] = 4000

plugins = obj.setdefault("plugins", {})
allow = plugins.setdefault("allow", [])
entries = plugins.setdefault("entries", {})

def add_allow(name):
    if name not in allow:
        allow.append(name)

if enable_lark_plus:
    add_allow("openclaw-lark-plus")
    entries["openclaw-lark-plus"] = {"enabled": True, "config": {}}
    entries.pop("feishu", None)
    entries.pop("openclaw-lark", None)
    allow[:] = [x for x in allow if x not in ("openclaw-lark", "feishu")]

if disable_old_lark:
    entries.pop("openclaw-lark", None)
    entries.pop("feishu", None)
    allow[:] = [x for x in allow if x not in ("openclaw-lark", "feishu")]

channels = obj.setdefault("channels", {})
feishu = channels.setdefault("feishu", {})
feishu["streaming"] = True
footer = feishu.setdefault("footer", {})
footer["elapsed"] = True
footer["status"] = True
feishu["threadSession"] = True
feishu["requireMention"] = True

session = obj.setdefault("session", {})
if session.get("dmScope") in (None, "", "per-channel-peer"):
    session["dmScope"] = "per-account-channel-peer"

gateway = obj.setdefault("gateway", {})
gateway["mode"] = gateway.get("mode", "local")

config_path.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n")
INNERPY
}

say "从 0 开始安装 OpenClaw"

CLI_INSTALL_DEFAULT="y"
if command -v openclaw >/dev/null 2>&1; then
  say "当前已检测到 openclaw: $(openclaw --version)"
  CLI_INSTALL_DEFAULT="n"
else
  warn "当前未安装 openclaw CLI"
fi

if ask_yes_no "是否现在安装 OpenClaw CLI" "$CLI_INSTALL_DEFAULT"; then
  INSTALL_METHOD="$(ask 'CLI 安装方式：npm / installer' 'npm')"
  if [[ "$INSTALL_METHOD" == "installer" ]]; then
    curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install-cli.sh | bash
  else
    npm install -g openclaw@latest
  fi
  say "CLI 安装完成"
  openclaw --version || true
fi

APP_ACTION_DEFAULT="y"
if [[ -d "/Applications/OpenClaw.app" ]]; then
  APP_ACTION_DEFAULT="n"
fi

if ask_yes_no "是否安装或打开 OpenClaw macOS App" "$APP_ACTION_DEFAULT"; then
  if [[ -d "/Applications/OpenClaw.app" ]]; then
    say "检测到 /Applications/OpenClaw.app 已存在"
    if ask_yes_no "是否重启 OpenClaw.app" "n"; then
      osascript -e 'tell application "OpenClaw" to quit' >/dev/null 2>&1 || true
      sleep 2
      open -a OpenClaw
    fi
  else
    install_openclaw_app
    if ask_yes_no "是否现在打开 OpenClaw.app" "y"; then
      open -a OpenClaw
    fi
  fi
fi

if command -v openclaw >/dev/null 2>&1; then
  ONBOARD_DEFAULT="y"
  if [[ -f "$CONFIG_PATH" ]]; then
    ONBOARD_DEFAULT="n"
  fi
  if ask_yes_no "是否现在执行 openclaw onboard --install-daemon 初始化 gateway" "$ONBOARD_DEFAULT"; then
    openclaw onboard --install-daemon
  fi

  ENABLE_LOSSLESS=0
  LOSSLESS_DEFAULT="y"
  if [[ -e "${STATE_DIR}/workspace/skills/lossless-claw/SKILL.md" || -d "${STATE_DIR}/workspace/skills/lossless-claw" ]]; then
    LOSSLESS_DEFAULT="n"
    say "检测到 lossless-claw 已安装"
  fi
  if ask_yes_no "是否启用 lossless-claw 作为 context engine" "$LOSSLESS_DEFAULT"; then
    ensure_lossless_claw_installed
    warn "当前 OpenClaw 2026.4.11 中，lossless-claw 以 skill 形式安装，不会像 memory-core 那样写入 plugins.slots.contextEngine。"
  fi

  ENABLE_MEMORY_LANCEDB_PRO=0
  EMBEDDING_BASE_URL=""
  EMBEDDING_MODEL=""
  EMBEDDING_DIMENSIONS=""
  EMBEDDING_API_KEY=""
  MEMORY_LANCEDB_PRO_DEFAULT="y"
  if plugin_exists "memory-lancedb-pro"; then
    MEMORY_LANCEDB_PRO_DEFAULT="n"
    say "检测到 memory-lancedb-pro 已安装"
  fi
  if ask_yes_no "是否启用 memory-lancedb-pro 作为 memory plugin" "$MEMORY_LANCEDB_PRO_DEFAULT"; then
    ENABLE_MEMORY_LANCEDB_PRO=1
    EMBEDDING_BASE_URL="$(ask 'MEMORY_EMBEDDING_BASE_URL' 'https://api.siliconflow.cn/v1')"
    EMBEDDING_MODEL="$(ask 'MEMORY_EMBEDDING_MODEL' 'Qwen/Qwen3-Embedding-8B')"
    EMBEDDING_DIMENSIONS="$(ask 'MEMORY_EMBEDDING_DIMENSIONS' '4096')"
    EMBEDDING_API_KEY="$(ask 'MEMORY_EMBEDDING_API_KEY')"
  fi

  if [[ "$ENABLE_MEMORY_LANCEDB_PRO" == "1" ]]; then
    ensure_memory_lancedb_pro_installed
  fi

  update_plugin_slots "$ENABLE_LOSSLESS" "$ENABLE_MEMORY_LANCEDB_PRO" "$EMBEDDING_BASE_URL" "$EMBEDDING_MODEL" "$EMBEDDING_DIMENSIONS" "$EMBEDDING_API_KEY"

  if ask_yes_no "是否现在检查 gateway 状态" "y"; then
    openclaw gateway status || true
  fi

  LOCAL_BASE_URL="$(ask '本地 OpenAI 兼容接口 baseUrl' 'http://127.0.0.1:8080/v1')"
  LOCAL_MODEL="$(ask '本地模型名称' 'gpt-5.4')"
  LOCAL_API_KEY="$(ask '本地模型密钥' 'pwd')"

  ENABLE_LARK_PLUS=0
  if ask_yes_no "是否接入 openclaw-lark-plus" "y"; then
    ENABLE_LARK_PLUS=1
    prepare_lark_plus_plugin
  fi

  DISABLE_OLD_LARK=0
  if ask_yes_no "是否禁用旧的 openclaw-lark/feishu 插件以避免通道冲突" "y"; then
    DISABLE_OLD_LARK=1
  fi

  update_runtime_config \
    "$LOCAL_BASE_URL" \
    "$LOCAL_API_KEY" \
    "$LOCAL_MODEL" \
    "$ENABLE_LARK_PLUS" \
    "$DISABLE_OLD_LARK"

  say "已写入本地模型配置、Feishu 默认配置和压缩预留"

  CLAWSTORE_DEFAULT="y"
  if plugin_exists "clawstore"; then
    CLAWSTORE_DEFAULT="n"
    say "检测到 clawstore 已安装"
  fi
  if ask_yes_no "是否现在安装或修复 ClawStore" "$CLAWSTORE_DEFAULT"; then
    ensure_clawstore_installed
    openclaw clawstore doctor || true
  fi

  if ask_yes_no "是否安装推荐默认 skills（含 self-improving-agent、skill-vetter 和常用无 key 能力）" "y"; then
    ensure_recommended_skills_installed
  fi

  if ask_yes_no "是否现在运行 openclaw lark-plus-install（admin 扫码）" "n"; then
    openclaw lark-plus-install
  fi
fi

cat <<EOF

下一步请运行第二支脚本：

  ${PROJECT_DIR}/setup_openclaw_existing.sh

它会继续完成：
- bank-product-matcher-agent@0.1.3 安装
- pandas / openpyxl 安装
- 可选重启 gateway

另外，第一支脚本已默认写入：
- agents.defaults.compaction.reserveTokensFloor = 4000
- 本地模型: ${LOCAL_MODEL:-gpt-5.4}
- Feishu 默认项: streaming / footer.elapsed / footer.status / threadSession / requireMention

EOF
