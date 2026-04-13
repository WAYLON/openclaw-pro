#!/usr/bin/env python3
import argparse
import json
import re
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

try:
    import pandas as pd
except Exception:  # pragma: no cover - optional dependency
    pd = None

NS = {
    "main": "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
    "rel": "http://schemas.openxmlformats.org/package/2006/relationships",
}

SHEET_TYPE_MAP = {
    "银行抵押零售": "银行抵押零售",
    "抵押": "抵押（担保+兜底）",
    "抵押（担保+兜底）": "抵押（担保+兜底）",
    "线上企业贷": "线上企业贷",
    "企业贷": "线上企业贷",
}

PROPERTY_COLUMN_MAP = {
    "住宅": "规划用途:住宅",
    "70年公寓": "规划用途:70年公寓",
    "公寓": "规划用途:70年公寓",
    "叠拼": "规划用途:叠拼、联排别墅",
    "联排": "规划用途:叠拼、联排别墅",
    "联排别墅": "规划用途:叠拼、联排别墅",
    "独栋": "规划用途:独栋别墅",
    "独栋别墅": "规划用途:独栋别墅",
    "商业": "规划用途:商业等其他",
    "办公": "规划用途:商业等其他",
    "商办": "规划用途:商业等其他",
    "商住": "规划用途:商住两用",
    "商住两用": "规划用途:商住两用",
    "经适房": "特殊立项:经适房08年4月之前（一类）",
    "按经适房管理": "特殊立项:按经适房管理（二类）",
    "成本价房": "特殊立项:成本价房（央产房、房改房）",
    "央产房": "特殊立项:成本价房（央产房、房改房）",
    "房改房": "特殊立项:成本价房（央产房、房改房）",
}

NEGATIVE_PATTERNS = ['X', '不做', '否', '不接受', '不可以', '不支持', '不可做', '不能做']
POSITIVE_PATTERNS = ['✅', '可做', '可以做', '直接做', '都可以做', '可行', '支持', '接受', '无要求', '无特别要求']


def load_shared_strings(zf):
    if 'xl/sharedStrings.xml' not in zf.namelist():
        return []
    root = ET.fromstring(zf.read('xl/sharedStrings.xml'))
    values = []
    for si in root.findall('main:si', NS):
        texts = [t.text or '' for t in si.findall('.//main:t', NS)]
        values.append(''.join(texts))
    return values


def col_to_index(ref):
    col = ''.join(ch for ch in ref if ch.isalpha())
    idx = 0
    for ch in col:
        idx = idx * 26 + ord(ch.upper()) - ord('A') + 1
    return idx - 1


def parse_sheet(zf, target, shared_strings):
    root = ET.fromstring(zf.read(target))
    rows = []
    for row in root.findall('.//main:sheetData/main:row', NS):
        values = {}
        for cell in row.findall('main:c', NS):
            ref = cell.attrib.get('r', '')
            idx = col_to_index(ref)
            cell_type = cell.attrib.get('t')
            value_el = cell.find('main:v', NS)
            value = '' if value_el is None or value_el.text is None else value_el.text
            if cell_type == 's' and value:
                value = shared_strings[int(value)]
            values[idx] = value
        if values:
            max_idx = max(values.keys())
            rows.append([values.get(i, '') for i in range(max_idx + 1)])
    return rows


def load_workbook(path):
    if pd is not None:
        try:
            sheets = {}
            data = pd.read_excel(path, sheet_name=None, header=None, engine='openpyxl')
            for name, frame in data.items():
                frame = frame.fillna('')
                sheets[name] = frame.astype(str).values.tolist()
            return sheets
        except Exception:
            pass

    sheets = {}
    with zipfile.ZipFile(path) as zf:
        shared_strings = load_shared_strings(zf)
        workbook = ET.fromstring(zf.read('xl/workbook.xml'))
        rels = ET.fromstring(zf.read('xl/_rels/workbook.xml.rels'))
        rel_map = {rel.attrib['Id']: rel.attrib['Target'] for rel in rels.findall('rel:Relationship', NS)}
        for sheet in workbook.findall('main:sheets/main:sheet', NS):
            name = sheet.attrib['name']
            rid = sheet.attrib['{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id']
            target = rel_map[rid]
            if not target.startswith('xl/'):
                target = f'xl/{target}'
            sheets[name] = parse_sheet(zf, target, shared_strings)
    return sheets


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument('--workbook', required=True)
    src = parser.add_mutually_exclusive_group(required=True)
    src.add_argument('--profile')
    src.add_argument('--profile-json')
    src.add_argument('--profile-text')
    parser.add_argument('--pretty', action='store_true')
    return parser.parse_args()


def normalize_text(value):
    return str(value or '').replace('\u3000', ' ').strip()


def to_int(value):
    if value in (None, ''):
        return None
    if isinstance(value, int):
        return value
    match = re.search(r'-?\d+', str(value))
    return int(match.group()) if match else None


def contains_any(text, patterns):
    text = normalize_text(text)
    return any(pattern in text for pattern in patterns)


def has_negative(text):
    return contains_any(text, NEGATIVE_PATTERNS)


def has_positive(text):
    text = normalize_text(text)
    if contains_any(text, POSITIVE_PATTERNS):
        return True
    return text.startswith('做') or text.startswith('√')


def parse_text_profile(text):
    profile = {}
    text = normalize_text(text)
    if '抵押零售' in text:
        profile['product_type'] = '银行抵押零售'
    elif '担保' in text or '兜底' in text:
        profile['product_type'] = '抵押（担保+兜底）'
    elif '企业贷' in text:
        profile['product_type'] = '线上企业贷'

    field_patterns = {
        'amount_wan': r'金额\s*(\d+)\s*万',
        'property_age_years': r'房龄\s*(\d+)\s*年',
        'area_sqm': r'面积\s*(\d+)\s*平',
        'query_count_6m': r'查询(?:次数)?(?:半年|近半年|6个月|近3个月)?\s*(\d+)\s*次',
        'borrower_age': r'借款人(?:年龄)?\s*(\d+)\s*岁',
        'mortgagor_age': r'抵押人(?:年龄)?\s*(\d+)\s*岁',
        'shareholding_percent': r'持股(?:比例)?\s*(\d+)\s*%',
        'company_age_months': r'公司(?:注册|成立).*?(\d+)\s*(个月|月|年)',
        'annual_flow_wan': r'流水(?:情况)?\s*(\d+)\s*万',
        'current_liability_wan': r'当前负债\s*(\d+)\s*万',
    }
    for key, pattern in field_patterns.items():
        match = re.search(pattern, text)
        if not match:
            continue
        if key == 'company_age_months':
            value = int(match.group(1))
            if match.group(2) == '年':
                value *= 12
            profile[key] = value
        else:
            profile[key] = int(match.group(1))

    for region in ['东城', '西城', '朝阳', '海淀', '丰台', '石景山', '顺义', '通州', '昌平', '大兴', '房山', '门头沟', '延庆', '平谷', '怀柔', '密云']:
        if region in text:
            profile['region'] = region
            break

    for prop in ['70年公寓', '住宅', '公寓', '商住两用', '商住', '商业', '办公', '独栋别墅', '联排别墅', '叠拼', '别墅', '经适房', '按经适房管理', '成本价房', '央产房', '房改房']:
        if prop in text:
            profile['property_type'] = prop
            break

    bool_keywords = {
        'is_second_mortgage': ['二抵', '二押'],
        'is_new_change': ['新变更'],
        'current_overdue': ['当前逾期'],
        'has_online_loans': ['网贷', '小贷'],
        'company_owned_property': ['公司名下房', '公司名下'],
        'new_deed': ['新房本'],
        'different_borrower_owner': ['抵贷不一'],
        'video_notary': ['视频公证'],
        'upstream_mortgage': ['上家按揭', '上家经营贷'],
        'foreign_related': ['外籍', '港澳台'],
        'new_divorce': ['新离婚'],
    }
    for key, patterns in bool_keywords.items():
        if contains_any(text, patterns):
            profile[key] = True

    if '无真实经营' in text:
        profile['has_real_business'] = False
    elif '真实经营' in text:
        profile['has_real_business'] = True
    if '不是外籍' in text or '非外籍' in text:
        profile['foreign_related'] = False
    if '不是新变更' in text or '无新变更' in text:
        profile['is_new_change'] = False
    if '无逾期' in text:
        profile['current_overdue'] = False
    if '无网贷' in text or '无小贷' in text:
        profile['has_online_loans'] = False
    if '一抵' in text:
        profile['is_second_mortgage'] = False
    return profile


def load_profile(args):
    if args.profile:
        return json.loads(Path(args.profile).read_text())
    if args.profile_json:
        return json.loads(args.profile_json)
    return parse_text_profile(args.profile_text)


def build_products(rows):
    if len(rows) < 4:
        return []
    headers_1 = rows[1]
    headers_2 = rows[2]
    products = []
    last_h1 = ''
    last_h2 = ''
    normalized_h1 = []
    normalized_h2 = []
    max_len = max(len(headers_1), len(headers_2))
    for i in range(max_len):
        h1 = normalize_text(headers_1[i] if i < len(headers_1) else '')
        h2 = normalize_text(headers_2[i] if i < len(headers_2) else '')
        if h1:
            last_h1 = h1
        if h2:
            last_h2 = h2
        normalized_h1.append(last_h1)
        normalized_h2.append(h2 or '')
    for row in rows[3:]:
        bank = normalize_text(row[0] if len(row) > 0 else '')
        if not bank:
            continue
        record = {'银行': bank}
        for i in range(1, len(row)):
            value = normalize_text(row[i])
            if not value:
                continue
            h1 = normalized_h1[i] if i < len(normalized_h1) else ''
            h2 = normalized_h2[i] if i < len(normalized_h2) else ''
            if not h1 and not h2:
                continue
            key = h1 if not h2 else f'{h1}:{h2}'
            record[key] = value
        products.append(record)
    return products


def build_ownership_notes(rows):
    notes = {}
    if not rows:
        return notes
    headers = [normalize_text(x) for x in rows[0]]
    current_type = None
    for row in rows[1:]:
        vals = [normalize_text(x) for x in row]
        if not any(vals):
            continue
        if vals[0]:
            current_type = vals[0]
        if current_type:
            notes.setdefault(current_type, []).append({headers[i]: vals[i] for i in range(min(len(headers), len(vals))) if headers[i] and vals[i]})
    return notes


def extract_max_wan(text):
    values = [int(n) for n in re.findall(r'(\d+)\s*万', normalize_text(text))]
    return max(values) if values else None


def extract_month_limit(text):
    text = normalize_text(text)
    values = []
    for num, unit in re.findall(r'(\d+)\s*(个月|月|年)', text):
        value = int(num)
        if unit == '年':
            value *= 12
        values.append(value)
    return min(values) if values else None


def extract_percent_floor(text):
    values = [int(n) for n in re.findall(r'(\d+)\s*%', normalize_text(text))]
    return min(values) if values else None


def extract_age_ceiling(text):
    values = [int(n) for n in re.findall(r'(\d+)\s*岁', normalize_text(text))]
    return max(values) if values else None


def add_pass(reasons, message):
    reasons.append({'type': 'pass', 'message': message})


def add_warn(reasons, message):
    reasons.append({'type': 'warn', 'message': message})


def add_block(blockers, message):
    blockers.append(message)


def get_prop_text(product, property_type):
    key = PROPERTY_COLUMN_MAP.get(normalize_text(property_type), '')
    return product.get(key, '') if key else ''


def evaluate_product(product, profile):
    reasons = []
    blockers = []

    amount = to_int(profile.get('amount_wan'))
    if amount is not None:
        ceiling = extract_max_wan(product.get('金额', ''))
        if ceiling is not None and ceiling < amount:
            add_block(blockers, f'金额上限不足：{ceiling}万')
        elif ceiling is not None:
            add_pass(reasons, f'金额可覆盖：上限约{ceiling}万')

    if profile.get('is_second_mortgage') is True:
        text = product.get('是否做二抵', '')
        if has_negative(text) and not has_positive(text):
            add_block(blockers, '二抵不支持')
        elif text:
            add_warn(reasons, f'二抵口径：{text}')

    company_age = to_int(profile.get('company_age_months'))
    if company_age is not None:
        text = product.get('新注册', '')
        minimum = extract_month_limit(text)
        if minimum is not None and company_age < minimum and not contains_any(text, ['可做', '沟通', '例外']):
            add_block(blockers, f'公司成立时间不足：要求约{minimum}个月')
        elif minimum is not None:
            add_pass(reasons, f'公司成立时间满足：要求约{minimum}个月')

    if profile.get('is_new_change') is True:
        text = product.get('新变更', '')
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'新变更不支持：{text}')
        elif text:
            add_warn(reasons, f'新变更口径：{text}')

    shareholding = to_int(profile.get('shareholding_percent'))
    if shareholding is not None:
        text = product.get('占股比例', '')
        minimum = extract_percent_floor(text)
        if minimum is not None and shareholding < minimum:
            add_block(blockers, f'持股比例不足：要求至少{minimum}%')
        elif minimum is not None:
            add_pass(reasons, f'持股比例满足：要求至少{minimum}%')

    if profile.get('has_real_business') is False:
        text = product.get('真实经营', '')
        if contains_any(text, ['无需', '无要求', '闭眼批']):
            add_pass(reasons, f'真实经营要求宽松：{text}')
        elif text:
            add_warn(reasons, f'真实经营可能受限：{text}')

    borrower_age = to_int(profile.get('borrower_age'))
    if borrower_age is not None:
        text = product.get('借款人年龄', '')
        ceiling = extract_age_ceiling(text)
        if ceiling is not None and borrower_age > ceiling:
            add_block(blockers, f'借款人年龄超限：上限约{ceiling}岁')
        elif ceiling is not None:
            add_pass(reasons, f'借款人年龄可做：上限约{ceiling}岁')

    mortgagor_age = to_int(profile.get('mortgagor_age'))
    if mortgagor_age is not None:
        text = product.get('抵押人年龄', '')
        ceiling = extract_age_ceiling(text)
        if ceiling is not None and mortgagor_age > ceiling:
            add_block(blockers, f'抵押人年龄超限：上限约{ceiling}岁')
        elif ceiling is not None:
            add_pass(reasons, f'抵押人年龄可做：上限约{ceiling}岁')

    query_count = to_int(profile.get('query_count_6m'))
    if query_count is not None:
        text = product.get('征信:查询', '')
        limits = [int(n) for n in re.findall(r'(\d+)\s*次', text)]
        if limits and query_count > max(limits) and not contains_any(text, ['沟通', '不看', '没有特别要求', '无要求']):
            add_block(blockers, f'查询次数偏多：要求不超{max(limits)}次')
        elif text:
            add_warn(reasons, f'查询口径：{text}')

    if profile.get('current_overdue') is True:
        text = ' | '.join(filter(None, [product.get('征信:连累要求', ''), product.get('征信:其他', ''), product.get(':连累要求', ''), product.get(':其他', '')]))
        if text:
            add_block(blockers, f'当前逾期受限：{text}')

    if profile.get('foreign_related') is True:
        text = product.get('外籍', '')
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'外籍条件受限：{text}')
        elif text:
            add_warn(reasons, f'外籍口径：{text}')

    region = normalize_text(profile.get('region'))
    if region:
        text = product.get('区域', '')
        if region in ['延庆', '平谷', '怀柔', '密云', '门头沟', '房山'] and contains_any(text, ['不做四大远郊', '除四大远郊', '除延庆', '不做']) and not contains_any(text, ['全北京']):
            add_block(blockers, f'区域受限：{text}')
        elif text:
            add_warn(reasons, f'区域口径：{text}')

    property_type = normalize_text(profile.get('property_type'))
    if property_type:
        text = get_prop_text(product, property_type)
        if not text:
            add_warn(reasons, f'未找到 {property_type} 的明确准入列')
        elif has_negative(text) and not has_positive(text) and not contains_any(text, ['成']):
            add_block(blockers, f'{property_type} 不支持：{text}')
        else:
            add_pass(reasons, f'{property_type} 准入：{text}')

    property_age = to_int(profile.get('property_age_years'))
    if property_age is not None:
        text = product.get('房龄', '')
        limits = [int(n) for n in re.findall(r'(\d+)年', text)]
        if limits and property_age > max(limits) and not contains_any(text, ['无要求', '可沟通']):
            add_block(blockers, f'房龄偏老：表内上限约{max(limits)}年')
        elif text:
            add_warn(reasons, f'房龄口径：{text}')

    area = to_int(profile.get('area_sqm'))
    if area is not None:
        text = product.get('面积', '')
        mins = [int(n) for n in re.findall(r'(\d+)平', text)]
        if mins and area < min(mins):
            add_block(blockers, f'面积不足：最小约{min(mins)}平')
        elif text:
            add_pass(reasons, f'面积口径：{text}')

    if profile.get('company_owned_property') is True:
        text = product.get('公司名下', '')
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'公司名下受限：{text}')
        elif text:
            add_warn(reasons, f'公司名下口径：{text}')

    if profile.get('new_deed') is True:
        text = ' | '.join(filter(None, [product.get('新房本', ''), product.get('公司名下', '')]))
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'新房本受限：{text}')
        elif text:
            add_warn(reasons, f'新房本口径：{text}')

    if profile.get('different_borrower_owner') is True:
        text = ' | '.join(filter(None, [product.get('抵贷不一', ''), product.get('抵贷不一:股东', ''), product.get('抵贷不一:非直系', ''), product.get('抵贷不一:兄弟姐妹', '')]))
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'抵贷不一受限：{text}')
        elif text:
            add_warn(reasons, f'抵贷不一口径：{text}')

    if profile.get('upstream_mortgage') is True:
        text = ' | '.join(filter(None, [product.get('上家机构或个人', ''), product.get('上家按揭', '')]))
        if has_negative(text) and not contains_any(text, ['无要求', '可做', '满一年以上可做']):
            add_block(blockers, f'上家贷款受限：{text}')
        elif text:
            add_warn(reasons, f'上家贷款口径：{text}')

    if profile.get('video_notary') is True:
        text = product.get('视频公证', '')
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'视频公证不支持：{text}')
        elif text:
            add_warn(reasons, f'视频公证口径：{text}')

    if profile.get('new_divorce') is True:
        text = product.get('新离婚', '')
        if has_negative(text) and not has_positive(text):
            add_block(blockers, f'新离婚受限：{text}')
        elif text:
            add_warn(reasons, f'新离婚口径：{text}')

    pass_count = len([r for r in reasons if r['type'] == 'pass'])
    warn_count = len([r for r in reasons if r['type'] == 'warn'])
    score = pass_count * 2 + warn_count - len(blockers) * 2
    return {
        'bank': product['银行'],
        'score': score,
        'blockers': blockers,
        'reasons': reasons,
        'raw': product,
    }


def ownership_summary(notes, property_type):
    key_map = {
        '经适房': '经济适用房\n（一类）',
        '按经适房管理': '按经适房管理\n（二类）',
        '成本价房': '成本价\n（包含房改房）',
        '央产房': '成本价\n（包含房改房）',
        '房改房': '成本价\n（包含房改房）',
    }
    note_key = key_map.get(normalize_text(property_type), '')
    if not note_key:
        return []
    result = []
    for entry in notes.get(note_key, []):
        parts = []
        for field in ['分类', '如何转商', '土地出让金', '上市交易条件', '备注']:
            if entry.get(field):
                parts.append(f'{field}：{entry[field]}')
        if parts:
            result.append('；'.join(parts))
    return result


def main():
    args = parse_args()
    workbook = load_workbook(args.workbook)
    profile = load_profile(args)
    sheet_name = SHEET_TYPE_MAP.get(profile.get('product_type'), '银行抵押零售')
    products = build_products(workbook.get(sheet_name, []))
    ownership_notes = build_ownership_notes(workbook.get('房屋产权类型', []))
    evaluated = [evaluate_product(product, profile) for product in products]
    matches = [item for item in evaluated if not item['blockers']]
    rejected = [item for item in evaluated if item['blockers']]
    matches.sort(key=lambda item: (-item['score'], item['bank']))
    rejected.sort(key=lambda item: (len(item['blockers']), -item['score'], item['bank']))
    result = {
        'profile': profile,
        'sheet': sheet_name,
        'matches': matches[:5],
        'rejected': rejected[:8],
        'ownership_notes': ownership_summary(ownership_notes, profile.get('property_type', '')),
    }
    if args.pretty:
        print(json.dumps(result, ensure_ascii=False, indent=2))
    else:
        print(json.dumps(result, ensure_ascii=False))


if __name__ == '__main__':
    main()
