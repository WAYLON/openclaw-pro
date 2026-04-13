# 银行产品库匹配技能

## 数据来源

- 安装后优先使用：
  - `skills/bank-matching-from-workbook/data/产品中心产品库1.xlsx`
  - `skills/bank-matching-from-workbook/scripts/match_bank_products.py`
  - `skills/bank-matching-from-workbook/requirements.txt`
  - `skills/bank-matching-from-workbook/scripts/install_python_deps.sh`
- 开发态兼容回退：
  - `data/产品中心产品库1.xlsx`
  - `scripts/match_bank_products.py`
- 可用工作表：
  - `银行抵押零售`
  - `抵押（担保+兜底）`
  - `线上企业贷`
  - `房屋产权类型`
  - `产品分类`

## 强约束

- 所有推荐都必须能在表里找到依据
- 不能把 `产品分类` 的摘要当成完整准入条件
- 如果总表与分类表有冲突，以具体产品页为准
- 如果表里没写，不得自行补规则

## 运行约定

- 优先使用 `pandas + openpyxl`
- 若未安装依赖，可运行：
  - `bash skills/bank-matching-from-workbook/scripts/install_python_deps.sh`
- 若依赖安装失败，允许降级到无依赖 Excel 解析
