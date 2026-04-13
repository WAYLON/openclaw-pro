# Bank Product Matcher Agent

面向银行抵押、担保兜底和线上企业贷场景的助贷经理型 Agent。核心职责是严格依据内置 Excel 产品库，对客户画像做标准化筛选，输出最优推荐、备选推荐、主要卡点和补问项。

## Quick Install

```bash
openclaw clawstore install ./bank-product-matcher-agent-v0.1.4.zip --agent bank
```

## What's Included

- `SOUL.md` — 定义 Agent 身份、边界、原则与沟通风格
- `IDENTITY.md` — 定义对外展示名称与角色
- `AGENTS.md` — 定义匹配流程与输出规则
- `BOOTSTRAP.md` — 首次激活引导流程
- `USER.md` — 用户偏好、自检规则和标准进件模板
- `MEMORY.md` — 长期工作记忆
- `HEARTBEAT.md` — 会话与日常检查节奏
- `agent.json` — ClawStore manifest

## Core Capabilities

- 严格按产品库匹配银行产品
- 自动识别缺失字段，先补问再匹配
- 输出最优推荐、备选推荐和不建议优先推进方向
- 明确主要卡点、产权提示和补件方向
- 提供可复制的标准进件模板
- 支持版本、路径、依赖状态自检

## Runtime Files

安装后核心运行文件位于：

- `skills/bank-matching-from-workbook/data/产品中心产品库1.xlsx`
- `skills/bank-matching-from-workbook/scripts/match_bank_products.py`
- `skills/bank-matching-from-workbook/scripts/install_python_deps.sh`
- `skills/bank-matching-from-workbook/requirements.txt`

优先使用 `pandas + openpyxl` 读取 Excel；如果依赖未安装，会自动降级到无依赖解析。

## Dependency Installation

```bash
bash skills/bank-matching-from-workbook/scripts/install_python_deps.sh
```

## After Installation

建议首次对话直接发送：

```text
完全按表格匹配。先给我一个标准进件模板。
```

或者直接贴客户画像，让 Agent 按产品库输出正式匹配结论。

## Package Notes

- 根目录只保留 ClawStore 标准入口文件
- Excel 产品库和匹配脚本已收敛到 `skills/bank-matching-from-workbook/`
- 不依赖包根目录的 `data/`、`scripts/` 或样例文件
