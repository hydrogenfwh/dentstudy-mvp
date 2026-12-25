"""Read the 40-page WMU 352 compilation. Requires pypdf 6.21.4.

Use the printed font roles to retain bilingual headings, uncertainty notes,
cross-references and numbered answers separately, including wrapped lines.
"""
from collections import Counter
from hashlib import sha256
from pathlib import Path
import re

SHA256 = 'fbc94fbdc9312ba0c8bdff4dcfd926627acc791a1ec6e50e064b8e8265b9251c'


def runs(page):
    spans = []

    def visit(text, cm, tm, font, size):
        if not text.strip():
            return
        # The source draws a narrow 牙 and 合 in one square for this character.
        if tm[4] == tm[5] == 0 and text.strip() == '牙合':
            text = '𬌗'
        if spans and spans[-1][0:2] == [size, tm[5]]:
            spans[-1][2] += text.rstrip('\n')
        else:
            spans.append([size, tm[5], text.rstrip('\n')])

    page.extract_text(visitor_text=visit)
    for size, y, text in spans:
        if size in (8.9, 10.15, 12.2) or (size == 8.3 and y > 800):
            continue  # page number, running title and first page contents
        yield size, text.strip()


def extract(path):
    from pypdf import PdfReader

    path = Path(path)
    if sha256(path.read_bytes()).hexdigest() != SHA256:
        raise ValueError('温医大资料已变更，需要重新核对题号与排版')
    items = []
    for page, pdf_page in enumerate(PdfReader(path).pages, 1):
        subject = None
        for size, value in runs(pdf_page):
            if size in (11, 10.4):
                subject = value
            elif size == 9.15:
                if not subject or not re.fullmatch(r'20\d\d(?:复试)?(?:、20\d\d(?:复试)?)*', value):
                    raise ValueError((page, subject, value))
                q = dict(subject=subject, yearEvidence=value, sourcePage=page,
                         stem='', english='', notes=[], answer='', reference='')
                items.append(q)
            elif size == 10.25:
                if value != f'{len(items):03}.':
                    raise ValueError(f'第 {page} 页题号不连续')
                q['number'] = value[:-1]
            elif size == 8.5:
                q['kind'] = {'名解': '名词解释', '问答': '问答'}[value]
            elif size == 10.55:
                q['stem'] += value
            elif size == 10.05:
                q['english'] = (q['english'] + ' ' + value).strip()
            elif size in (8.75, 8.3):
                q['notes'].append(value)
            elif size == 9.1:
                q['answer'] += ('\n' if q['answer'] else '') + value + ' '
            elif size == 9.6:
                q['answer'] += value
            elif size == 9.95:
                if previous == 9.6:
                    q['answer'] += '　'
                q['answer'] += value
            elif size == 8:
                q['reference'] = value
            else:
                raise ValueError((page, size))
            previous = size
    if (len(items) != 375 or len(set(q['subject'] for q in items)) != 10 or
            Counter(q['kind'] for q in items) != {'名词解释': 151, '问答': 224} or
            [q['number'] for q in items if not q['answer']] != ['023'] or
            any(not q['english'] for q in items if q['kind'] == '名词解释') or
            sum(len(q['yearEvidence'].split('、')) for q in items) != 478):
        raise ValueError('请检查温医大题号、英文名解和答案对应关系')
    return items


def paragraph(q):
    title = f"第{q['number']}题　【{q['subject']} · {q['kind']}】"
    stem = '  '.join(filter(None, [q['stem'], q['english']]))
    lines = [title, stem, *q['notes'], q['answer'], q['reference']]
    return '\n'.join(filter(None, lines))
