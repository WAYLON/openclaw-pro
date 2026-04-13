# ClawStore 包结构标准总结

这份文档根据以下两类来源整理：

- `clawstore` 插件源码中的真实打包 / 安装逻辑
- 一个标准样例包 `ku0k7q8aln.zip`

目标不是总结“理想格式”，而是总结 **ClawStore 当前版本实际认什么**。

## 1. 安装器真正要求的根目录文件

### 必需

- `SOUL.md`
- `IDENTITY.md`
- `AGENTS.md`

这 3 个缺一个，`clawstore install` 的校验就会失败。

### 可选

- `USER.md`
- `BOOTSTRAP.md`
- `HEARTBEAT.md`
- `MEMORY.md`
- `TOOLS.md`
- `BOOT.md`

这些不是强制，但如果存在，安装器会一起复制到工作区。

## 2. Manifest 最低要求

根目录必须有：

- `agent.json`

当前 `clawstore` 源码里，manifest 最低强校验字段只有：

- `id`
- `name`
- `version`
- `category`

也就是说，**只从“能安装”角度看，manifest 要求其实很宽松**。

## 3. 更接近标准商品包的 manifest 写法

虽然安装器最低只强校验 4 个字段，但标准样例包采用的是更完整写法，建议对齐：

- `id`
- `slug`
- `name`
- `subtitle`
- `description`
- `version`
- `author`
- `author_id`
- `license`
- `price`
- `currency`
- `category`
- `tags`
- `icon`
- `screenshots`
- `openclaw_version`
- `entry_files`
- `skills`
- `skill_registry`
- `packed_at`
- `packaged_by`

其中：

- `entry_files` 用于声明根目录入口文件
- `skills` 建议只写 `id / version / required`
- `skill_registry` 用于补 `local_path` 和可选的 `clawhub` 信息

## 4. skills 目录规则

安装器会特别处理根目录下的：

- `skills/`

规则是：

- `skills/*.md` 会直接复制到工作区 `skills/`
- `skills/<skill-id>/...` 目录会递归复制

这意味着：

- skill 的说明文件可以是 `skills/bank-matching-from-workbook.md`
- skill 运行依赖也可以放在 `skills/bank-matching-from-workbook/` 里

例如：

```text
skills/
  bank-matching-from-workbook.md
  bank-matching-from-workbook/
    data/
      产品中心产品库1.xlsx
    scripts/
      match_bank_products.py
      install_python_deps.sh
    requirements.txt
```

这种结构是 **符合 ClawStore 当前安装器行为的**。

## 5. 根目录里哪些内容不建议放

虽然 zip 里可以有别的文件，但安装器当前只保证复制：

- 必需入口文件
- 可选入口文件
- `skills/` 目录

所以根目录下这些内容 **不建议依赖**：

- `data/`
- `scripts/`
- `sample-*.json`
- `sample-*.txt`

原因不是不能打包，而是：

- 安装器不会主动把它们复制到工作区
- 你运行时再引用这些路径，很容易出现“包里有，但工作区没有”

## 6. 推荐的包结构

推荐按下面这个结构组织：

```text
agent.json
SOUL.md
IDENTITY.md
AGENTS.md
USER.md
BOOTSTRAP.md
HEARTBEAT.md
MEMORY.md
README.md
skills/
  bank-matching-from-workbook.md
  bank-matching-from-workbook/
    data/
      产品中心产品库1.xlsx
    scripts/
      match_bank_products.py
      install_python_deps.sh
    requirements.txt
```

## 7. 对银行匹配 Agent 的具体结论

`bank-product-matcher-agent` 要想既满足“可安装”又满足“接近标准商品包”，关键点是：

- 根目录只保留标准入口文件和 `README.md`
- Excel 与脚本都放进 `skills/bank-matching-from-workbook/`
- `agent.json` 改成标准商品包字段体系
- 不再依赖根目录 `data/` / `scripts/`

## 8. 一句话原则

**ClawStore 当前安装器真正可靠复制的，只有“根目录标准入口文件 + skills 目录”。**

所以任何运行必需文件，都应尽量收进 `skills/<skill-id>/` 下面。

## 9. 写法风格总结

除了结构，标准包还有一套比较稳定的写法风格。

### 总体风格

- 用“岗位说明书”口吻写，不用聊天口吻
- 句子短，结论先行，避免长段解释
- 每个文件只负责一类信息，不混写
- 多用规则、步骤、边界，少写宣传话术
- 技能文件偏“操作手册”，人格文件偏“岗位规则”

### `SOUL.md` 怎么写

`SOUL.md` 适合写：

- 核心原则
- 判断边界
- 禁止事项
- 不可突破的红线

写法上建议：

- 一上来就列原则
- 每条原则尽量能直接转成行为约束
- 少写背景，多写“必须 / 不得 / 只能”

不建议在 `SOUL.md` 里写：

- 具体执行步骤
- 大段输入模板
- 安装说明

### `IDENTITY.md` 怎么写

`IDENTITY.md` 适合写：

- 你是谁
- 你的唯一职责是什么
- 你的产出是什么

写法上建议：

- 用 3 到 6 行写清身份
- 不要把 workflow 写进身份定义
- 不要写太多“能力列表”

目标是让模型先知道自己是什么岗位，而不是先知道怎么干活。

### `AGENTS.md` 怎么写

`AGENTS.md` 适合写：

- 主流程
- 决策顺序
- 输出结构
- 信息不足时的处理顺序

写法上建议：

- 用编号步骤写
- 每一步只写一件事
- 先写判断，再写排序，再写输出

这是最像 SOP 的文件。

### `BOOTSTRAP.md` 怎么写

`BOOTSTRAP.md` 适合写：

- 首次对话怎么开场
- 信息不全时先问什么
- 第一次如何引导用户使用

写法上建议：

- 偏“首次上岗引导”
- 先写引导动作，再写缺失信息处理
- 可以给模板，但不要写得像 README

### `USER.md` 怎么写

`USER.md` 适合写：

- 用户输入模板
- 特殊问法的固定响应口径
- 自检命令或版本查询约定

写法上建议：

- 直接给模板
- 对关键问法给固定返回字段
- 保持格式稳定，方便复制

### `README.md` 怎么写

`README.md` 适合写：

- 包用途
- 依赖说明
- 安装后关键路径
- 包结构说明

写法上建议：

- 面向“包维护者 / 安装者”
- 不要把 README 当人格文件
- 不要把运行依赖写在根目录假路径上

### `skills/*.md` 怎么写

skill 文件适合写：

- 数据来源
- 调用前提
- 强约束
- 运行约定
- 输出边界

写法上建议：

- 像专业操作手册
- 明确“以什么为准”
- 明确“冲突时怎么判”
- 明确“表里没写就不能补”

### 推荐的语气

推荐语气：

- 冷静
- 规则化
- 可执行
- 不煽情
- 不营销

推荐词：

- `必须`
- `不得`
- `优先`
- `若信息不足`
- `仅依据`
- `不能`

少用：

- `我会尽力`
- `当然`
- `没问题`
- `我来帮你搞定`

### 对银行匹配 Agent 的具体建议

这类 Agent 最适合的写法是：

- `SOUL.md`：只写“只能按表格、不得补规则、先问再推”
- `IDENTITY.md`：只写“你是银行产品匹配顾问”
- `AGENTS.md`：写“分类 -> 抽取画像 -> 找硬卡点 -> 排序 -> 输出”
- `BOOTSTRAP.md`：写“首次先引导，信息不足先补字段”
- `USER.md`：放客户画像模板和自检命令
- `skills/bank-matching-from-workbook.md`：写“数据来源、冲突处理、运行约定”

一句话说：

**标准包的写法，不是“会聊天的提示词”，而是“岗位规则 + 流程规则 + 技能手册”的分层写法。**
