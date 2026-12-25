"""Extract the 2003–2026 Zhejiang University 352 compilation for reading.

Requires pypdf (tested with 6.21.4). Page numbers refer to the supplied PDF.
No cover, PDF metadata, inferred answers or reconstructed missing questions.
"""
import hashlib
import re
from collections import defaultdict
from itertools import groupby
from pathlib import Path


SHA256 = 'e919c0d9983ee65f10df7b3ee9b07bc7dadd7827d1da0b346699d424c0f2fbcf'
YEAR = re.compile(r'^(20\d\d)(?:\s*年攻读硕士学位研究生入学考试试题)?$')
SECTION = re.compile(r'^[一二三四][、.．]\s*([\u4e00-\u9fff]+)')
NUMBER = re.compile(r'^(\d+)[.、]')
# Counts of *printed* items per section. Some headings claim more.
COUNTS = {
    2003: [15, 9, 1], 2004: [10, 10, 7], 2005: [10, 5, 6], 2006: [9, 6, 6],
    2007: [15, 8, 8], 2008: [21, 15, 8], 2009: [12, 10, 7], 2010: [16, 12, 10, 1],
    2011: [15, 10, 8], 2012: [18, 12, 4], 2013: [9, 8, 4, 1], 2014: [12, 15, 6],
    2015: [12, 11, 6], 2016: [12, 11, 6], 2017: [12, 12, 6], 2018: [12, 12, 6],
    2019: [18, 12, 6], 2020: [18, 12, 8, 5], 2021: [18, 11, 4, 7],
    2022: [29, 10, 11, 9], 2023: [10, 12, 11, 9], 2024: [20, 10, 11, 9],
    2025: [1, 10, 11, 9], 2026: [24, 9, 11, 10],
}


def _page_lines(page, text):
    # The PDF's ToUnicode map stores only the high surrogate of 𬌗.
    text = text.replace('\ud870', '𬌗')
    if page == 2:
        # These three headings are images. The numerals are separate text.
        text = text.replace('2003\n3\n 45\n', '2003\n一、名词解释（每题 3 分，共 45 分）\n')
        text = text.replace('(\n 10\n 90\n )\n', '二、问答（每题 10 分，共 90 分）\n')
        text = text.replace('一女性患者', '三、病例分析\n一女性患者')
    elif page == 7:
        # Five horizontal vector lines under the upper-arch tooth numbers.
        for before, after in [('│1 ', '└1 '), ('1│ ', '1┘ '), ('1│2', '1┴2'),
                              ('│2 ', '└2 '), ('│45', '└45')]:
            text = text.replace(before, after)
    elif page == 16:
        # PDF stream order differs from the page. The final punctuation
        # belongs to the fourth section on the last printed line.
        first, last = text.split('四、拓展题')
        fourth, third = last.split('三、问答')
        text = (first + '三、问答' + third.rstrip().removesuffix('。').rstrip() +
                '\n四、拓展题' + fourth.strip() + '。')
    elif page == 33:
        # Number 3 has no separator in print. It starts its own option set.
        text = text.replace('\n3氧化锆', '\n3.氧化锆')
    return [line.strip() for line in text.splitlines() if line.strip()]


def _validate(items):
    counts = defaultdict(list)
    for (year, section), group in groupby(items, lambda q: (q['year'], q['section'])):
        rows = list(group)
        counts[year].append(len(rows))
        if len(rows) == 1 and not rows[0]['number']:
            continue
        expected = list(range(1, len(rows) + 1))
        if year == 2022 and section.startswith('一、选择'):
            # The source jumps from 17 to 19.
            expected = [i for i in range(1, 31) if i != 18]
        if [int(q['number']) for q in rows] != expected:
            raise ValueError(f'请复核 {year} {section} 题号')
        if year in (2023, 2024) and section.startswith('一、选择'):
            for row in rows:
                if re.findall(r'\n([A-D])[.,、]', row['text']) != list('ABCD'):
                    raise ValueError(f"请复核 {year} 选择题第 {row['number']} 题选项")
    if counts != COUNTS or {p for q in items for p in q['pages']} != set(range(2, 41)):
        raise ValueError('浙大分年题量或正文页码不符')
    body = '\n'.join(q['text'] for q in items)
    if body.count('𬌗') != 54 or '1┴2' not in body or re.search(
            r'[\ud800-\uf8ff\ufffd]|微信|小红书|/Users/|https?://', body):
        raise ValueError('请复核浙大特殊字符和封面过滤')


def extract(path):
    """Return source-ordered items. Display section once at each heading."""
    from pypdf import PdfReader

    path = Path(path)
    if hashlib.sha256(path.read_bytes()).hexdigest() != SHA256:
        raise ValueError('浙大资料已变更，须重新核对页码与特殊字符')
    pdf = PdfReader(path)
    items = []
    year = section = kind = current = None
    for page, source in enumerate(pdf.pages[1:], 2):
        for line in _page_lines(page, source.extract_text()):
            if line.replace(' ', '') == '浙江大学':
                continue
            if match := YEAR.fullmatch(line):
                year = int(match[1])
                section = current = None
                continue
            if match := SECTION.match(line):
                section, kind = line, match[1]
                current = None
                continue
            if not year or not section:
                raise ValueError(f'第 {page} 页缺少年份或题型')
            number = NUMBER.match(line)
            if number or current is None:
                subject = '口腔综合'
                if year == 2021 and kind == '病例分析':
                    # The compilation explicitly names these seven disciplines.
                    subject = {'1': '口腔黏膜病学', '2': '口腔黏膜病学', '3': '牙体牙髓病学',
                               '4': '口腔正畸学', '5': '口腔颌面外科学', '6': '口腔颌面外科学',
                               '7': '口腔修复学'}[number[1]]
                current = dict(year=year, subject=subject, kind=kind, section=section,
                               number=number[1] if number else '', text=line, pages=[page])
                items.append(current)
            else:
                if page not in current['pages']:
                    current['pages'].append(page)
                # Preserve subquestions, but reflow wrapped text on mobile.
                br = '\n' if re.match(r'[①②③]|\(\d+\)', line) else ''
                if kind == '选择题' and year in (2023, 2024) and re.match(r'[A-D][.,、]', line):
                    br = '\n'
                    line = re.sub(r'\s*([B-D][.、])', r'\n\1', line).strip()
                current['text'] += br + line
    _validate(items)
    return items
