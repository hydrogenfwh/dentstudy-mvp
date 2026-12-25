"""Replace the WMU 352 papers and add ZJU. Use local PDFs and pypdf 6.21.4.

The private archive is required on subsequent builds to retain older schools.
Only the public reading catalogue, lecture packs and aggregate reports ship.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import tempfile

from build_dalian_school_assets import ROOT, merge_materials
from build_wenzhou_school_assets import SCHOOL_ID, assert_private
import extract_wmu_exams as wmu
import extract_zju_exams as zju
from package_school_library import package

ZJU = 'zhejiang-university'


def write_json(path, data, private=False):
    path.parent.mkdir(exist_ok=True, parents=True, mode=0o700 if private else 0o755)
    with tempfile.NamedTemporaryFile('w', dir=path.parent, delete=False, encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=None if private else 2)
        f.write('\n')
    os.chmod(f.name, 0o600 if private else 0o644)
    os.replace(f.name, path)


def protect(payload, target):
    """Split on the server side before writing any client assets."""
    previous = json.loads(target.read_text()) if target.exists() else {}
    archive = {}
    for school in payload['schools']:
        for d in school['documents']:
            if d['section'] != 'recalled':
                if d.get('recalledItems') or d.get('sourceLabel') == '真题':
                    raise ValueError('Papers cannot be packaged as public materials')
                continue
            old = d.pop('bodyAsset', None)
            if old:
                source = previous[Path(old).stem]
                if source['id'] != d['id'] or source['claimedYears'] != d['claimedYears']:
                    raise ValueError('Private archive does not match the school catalogue')
                text = source['text']
            else:
                text = d.pop('text', '')
            d.pop('recalledItems', None)
            d['hasText'] = bool(text.strip())
            d['locked'] = True
            if d['hasText']:
                body = dict(id=d['id'], text=text)
                key = hashlib.sha256(json.dumps(body, ensure_ascii=False,
                                               separators=(',', ':')).encode()).hexdigest()
                if key in archive or (old and key != Path(old).stem):
                    raise ValueError('Duplicate or mismatched school paper')
                archive[key] = dict(**body, claimedYears=d['claimedYears'])
                d['bodyAsset'] = f'/v1/school-exams/body/{key}.json'
    write_json(target, archive, private=True)


def papers(groups, wenzhou):
    documents = []
    for (year, retest), blocks in sorted(groups.items(), key=lambda kv: (-kv[0][0], kv[0][1])):
        suffix = '复试' if retest else ''
        identifier = f'WZ-Y-{year}-{"retest" if retest else "recalled"}' if wenzhou else f'ZJU-Y-{year}'
        documents.append(dict(id=identifier, title=f'{year}年{suffix} · 352 口腔综合',
                              subject='口腔综合', section='recalled', state='verified_paper',
                              text='\n\n'.join(blocks), claimedYears=[year], sourceFiles=['真题'],
                              sourceLabel='真题', sourceAnswersReviewed=wenzhou,
                              sourceVerification='provided_compilation', yearVerified=False,
                              continuousQuestions=True, questionIds=[]))
    assert_private(documents, set())
    return documents


def build(wenzhou, zhejiang):
    public = ROOT / 'mobile/assets/school_library.json'
    payload = json.loads(public.read_text())
    schools = {s['id']: s for s in payload['schools']}
    wm = schools[SCHOOL_ID]
    lectures = [d for d in wm['documents'] if d['section'] == 'materials'
                and not d['id'].startswith('WZ-U-')]
    if len(lectures) != 22 or any(d['sourceLabel'] != '人卫讲义' for d in lectures):
        raise ValueError('Unexpected WMU lecture inventory')
    lectures, wm['materialBundles'] = merge_materials(lectures, prefix='WZ-PACK-')
    groups = defaultdict(list)
    items = wmu.extract(wenzhou)
    for q in items:
        for year in q['yearEvidence'].split('、'):
            groups[int(year[:4]), year.endswith('复试')].append(wmu.paragraph(q))
    wm['note'] = ('2007—2026 年，初试与复试分列。按原题号保留双语名词解释和分点参考答案。'
                  '同一题出现于多个年份时，各年均收录。各科资料包保留人卫讲义。')
    wm['documents'] = papers(groups, True) + lectures
    zj = schools.setdefault(ZJU, dict(id=ZJU, name='浙江大学', shortName='浙大', mode='考研',
                                      recalledTitle='历年真题', materialBundles=[]))
    zj['note'] = ('2003—2026 年口腔综合真题，按年份和题型整理。部分年份仅有回忆要点，'
                  '缺少的题号、题干或选项按原资料保留。未附参考答案。')
    sections = defaultdict(list)
    previous = None
    for q in zju.extract(zhejiang):
        section = (q['year'], q['section'])
        heading = q['section'] + '\n' if section != previous else ''
        sections[q['year'], False].append(heading + q['text'])
        previous = section
    zj['documents'] = papers(sections, False)
    payload['schools'] = list(schools.values())
    protect(payload, ROOT / 'backend/school_private/exams.json')
    write_json(public, payload)
    stats = package(public)
    # Flutter includes every asset under school_documents, even obsolete hashes.
    index = json.loads(public.with_name('school_library_index.json').read_text())
    live = {Path(d['bodyAsset']).name for s in index['schools'] for d in s['documents']
            if d['section'] == 'materials' and d.get('bodyAsset')}
    for f in public.with_name('school_documents').glob('*.json'):
        if f.name not in live and hashlib.sha256(f.read_bytes()).hexdigest() == f.stem:
            f.unlink()
    for school, sha, entries in [(wm, wmu.SHA256, groups), (zj, zju.SHA256, sections)]:
        counts = Counter()
        for (year, _), blocks in entries.items():
            counts[year] += len(blocks)
        report = dict(schemaVersion=2, sourceSha256=sha, sourcePages=40,
                      years=sorted(counts), perYear=dict(sorted(counts.items())),
                      recalledItems=sum(counts.values()), documents=len(school['documents']),
                      examDocuments=len(entries), subjectBundles=len(school['materialBundles']),
                      newScoredQuestions=0, publicExamBodies=False, publicOriginalPDF=False)
        if school is wm:
            report.update(distinctSourceItems=len(items), answers=sum(bool(q['answer']) for q in items),
                          originalTermUncertain=['023'], yearPolicy='按原题号所列各年分发，单列复试')
        else:
            report.update(excludedFrontMatterPages=[1], answers=0,
                          counting='按原资料实际列出的题号或无编号条目统计，保留缺题及回忆要点')
        write_json(ROOT / 'question-bank/考研' / school['name'] / '整理报告.json', report)
    return stats


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('wenzhou', type=Path)
    parser.add_argument('zhejiang', type=Path)
    print(build(**vars(parser.parse_args())))
