# OpenClaw Pro Flow

这个仓库包含两部分内容：

- OpenClaw 安装与接入脚本
- `bank-product-matcher-agent` 的源码与发布包

推荐维护方式：

- 日常改 Agent：修改 `bank-product-matcher-agent/`
- 对外安装：使用根目录 `bank-product-matcher-agent-v0.1.4.zip`

## 脚本拆分

现在分成两支可执行脚本：

1. 从 0 开始安装 OpenClaw 本体  
   `/Users/waylon/Desktop/openclaw-pro/setup_openclaw_from_scratch.sh`
2. 已经装好 OpenClaw 后，继续安装剩余部分  
   `/Users/waylon/Desktop/openclaw-pro/setup_openclaw_existing.sh`

## 脚本 1：从 0 开始

第一支脚本负责：

- 安装 `openclaw CLI`
- 自动下载并安装 `OpenClaw.app`
- 执行 `openclaw onboard --install-daemon`
- 配本地模型 `http://127.0.0.1:8080/v1`
- 默认模型 `gpt-5.4`
- 默认密钥 `pwd`
- 默认按接近 Codex 的口径写入 `contextWindow = 272000`
- 默认写入 `agents.defaults.compaction.reserveTokensFloor = 4000`
- 可选安装 `lossless-claw`（当前以 skill 形式安装）
- 可选安装并启用 `memory-lancedb-pro`
- 安装或更新 `openclaw-lark-plus`
- 默认写入 Feishu 配置：
  - `streaming = true`
  - `footer.elapsed = true`
  - `footer.status = true`
  - `threadSession = true`
  - `requireMention = true`
- 安装或修复 `ClawStore`
- 默认询问是否安装推荐 skills：
  - `opencli-skill`
  - `web-access`
  - `document-pro`
  - `excel-xlsx`
  - `openclaw-agent-browser`
  - `skill-vetter`
  - `self-improving-agent`
- 已内置可用、不需要额外安装：
  - `summarize`
  - `nano-pdf`
  - `mcporter`
  - `skill-creator`
- 可选执行 `openclaw lark-plus-install`
- 检查 gateway 状态

运行：

```bash
/Users/waylon/Desktop/openclaw-pro/setup_openclaw_from_scratch.sh
```

## 脚本 2：已装好 OpenClaw 后继续

第二支脚本负责：

- 安装 `bank-product-matcher-agent-v0.1.4.zip`
- 为目标 agent 安装 `pandas/openpyxl`
- 可选重启 gateway

运行：

```bash
/Users/waylon/Desktop/openclaw-pro/setup_openclaw_existing.sh
```

## 推荐顺序

### 路径 A：全新机器

1. 运行 `setup_openclaw_from_scratch.sh`
2. 运行 `setup_openclaw_existing.sh`

### 路径 B：机器上已经有 OpenClaw

1. 直接运行 `setup_openclaw_existing.sh`

## 飞书优先流程

如果你采用“先建立飞书机器人，再安装 Agent”的顺序，推荐是：

1. 运行第一支脚本，完成 `lark-plus-install`
2. admin 在飞书里发 `/feishu register`
3. admin 发 `/feishu approve reg-xxxxx`
4. 运行第二支脚本，把 `bank-product-matcher-agent-v0.1.4.zip` 装到 `<新agent-id>`
5. `bash ~/.openclaw/workspaces/<新agent-id>/skills/bank-matching-from-workbook/scripts/install_python_deps.sh`
6. `openclaw gateway restart`

## 关键坑位

- `openclaw-lark` 和 `openclaw-lark-plus` 不要同时启用
- `clawstore install xxx.zip` 默认会覆盖主 agent，岗位型 Agent 要尽量用 `--agent`
- `bank-product-matcher-agent@0.1.4` 现在要求优先从 `skills/bank-matching-from-workbook/` 读取产品库和脚本

## 额外规则

- 表格中的 `X` 视为不能做
- 表格中的 `✅` 视为可以做
- 项目中的 zip 默认放在当前项目目录，安装时优先使用相对路径 `./bank-product-matcher-agent-v0.1.4.zip`
- `memory-lancedb-pro` 需要在脚本里交互输入 embedding 配置：
  - `provider = openai-compatible`
  - `baseURL` 默认 `https://api.siliconflow.cn/v1`
  - `model` 默认 `Qwen/Qwen3-Embedding-8B`
  - `dimensions` 默认 `4096`
  - `apiKey`
