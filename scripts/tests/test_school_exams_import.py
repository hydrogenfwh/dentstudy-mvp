"""Check the two 352 imports without shipping private text as fixtures."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1]
ROOT = SCRIPTS.parent
sys.path.insert(0, str(SCRIPTS))
import extract_wmu_exams as wmu
import extract_zju_exams as zju
from import_school_exams import protect

ARCHIVE = ROOT / 'backend/school_private/exams.json'
WMU = 'wenzhou-medical-university'
ZJU = 'zhejiang-university'


class SchoolExamsImportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        library = json.loads((ROOT / 'mobile/assets/school_library.json').read_text())
        cls.schools = {s['id']: s for s in library['schools']}

    def papers(self, school):
        return [d for d in self.schools[school]['documents'] if d['section'] == 'recalled']

    def report(self, school):
        name = self.schools[school]['name']
        return json.loads((ROOT / 'question-bank/考研' / name / '整理报告.json').read_text())

    def test_repacking_retains_private_bodies_and_rejects_year_changes(self):
        doc = dict(id='test-paper', section='recalled', text='测试正文',
                   recalledItems=[{'id': 'test-item'}], claimedYears=[2018])
        data = {'schools': [{'documents': [doc]}]}
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'archive.json'
            protect(data, path)
            self.assertNotIn('text', doc)
            self.assertNotIn('recalledItems', doc)
            self.assertTrue(doc['locked'])
            original = path.read_bytes()
            protect(data, path)
            self.assertEqual(path.read_bytes(), original)
            doc['claimedYears'] = [2026]
            with self.assertRaises(ValueError):
                protect(data, path)
            doc.update(section='materials', sourceLabel='真题')
            with self.assertRaises(ValueError):
                protect(data, path)
            self.assertEqual(path.read_bytes(), original)

    def test_import_reports_are_consistent_with_public_catalogues(self):
        for school, source, first, total, count in [
                (WMU, wmu.SHA256, 2007, 478, 29), (ZJU, zju.SHA256, 2003, 832, 24)]:
            with self.subTest(school=school):
                report = self.report(school)
                self.assertEqual(report['sourceSha256'], source)
                self.assertEqual(report['sourcePages'], 40)
                self.assertEqual(report['newScoredQuestions'], 0)
                self.assertEqual(report['recalledItems'], total)
                self.assertEqual(report['documents'], len(self.schools[school]['documents']))
                self.assertEqual(report['examDocuments'], count)
                self.assertFalse(report['publicExamBodies'] or report['publicOriginalPDF'])
                self.assertEqual(sum(report['perYear'].values()), total)
                self.assertCountEqual(report['years'], range(first, 2027))
                papers = self.papers(school)
                self.assertEqual(len(papers), count)
                self.assertEqual(len({d['id'] for d in papers}), count)
                years = [d['claimedYears'][0] for d in papers]
                self.assertEqual(years, sorted(years, reverse=True))
                self.assertEqual(set(years), set(report['years']))
                for doc in papers:
                    self.assertEqual(doc['questionIds'], [])
                    self.assertTrue(doc['continuousQuestions'] and doc['hasText'])
                    self.assertEqual(doc['sourceLabel'], '真题')
                    self.assertEqual(doc['sourceAnswersReviewed'], school == WMU)
        self.assertEqual(self.report(WMU)['distinctSourceItems'], 375)
        self.assertEqual(self.report(WMU)['answers'], 374)
        self.assertEqual(self.report(WMU)['originalTermUncertain'], ['023'])
        self.assertEqual(self.report(ZJU)['answers'], 0)
        self.assertEqual(self.schools[ZJU]['materialBundles'], [])
        self.assertEqual(len(self.schools[ZJU]['documents']), 24)
        self.assertEqual([d['id'] for d in self.papers(ZJU)],
                         [f'ZJU-Y-{year}' for year in range(2026, 2002, -1)])

    @unittest.skipUnless(ARCHIVE.exists(), 'Private exam archive is not distributed')
    def test_private_bodies_match_the_catalogue_and_each_source(self):
        archive = json.loads(ARCHIVE.read_text())
        expected = {Path(d['bodyAsset']).stem: d
                    for school in self.schools for d in self.papers(school) if d['hasText']}
        self.assertEqual(set(archive), set(expected))
        bodies = {}
        for key, row in archive.items():
            doc = expected[key]
            self.assertEqual(row['id'], doc['id'])
            self.assertEqual(row['claimedYears'], doc['claimedYears'])
            body = {'id': row['id'], 'text': row['text']}
            encoded = json.dumps(body, ensure_ascii=False, separators=(',', ':')).encode()
            self.assertEqual(sha256(encoded).hexdigest(), key)
            bodies[row['id']] = row['text'].split('\n\n')

        for school in (WMU, ZJU):
            totals = Counter()
            for doc in self.papers(school):
                blocks = bodies[doc['id']]
                self.assertTrue(all(b.strip() for b in blocks), doc['id'])
                self.assertFalse(any(re.search(r'[\ud800-\uf8ff\ufffd]|微信|小红书|/Users/|https?://', b)
                                     for b in blocks), doc['id'])
                totals[str(doc['claimedYears'][0])] += len(blocks)
            self.assertEqual(dict(totals), self.report(school)['perYear'])

        # WMU repeats a single source entry in each of its stated exam years.
        unique = {}
        for doc in self.papers(WMU):
            for block in bodies[doc['id']]:
                match = re.match(r'^第(\d{3})题\s*【([^】]+) · (名词解释|问答)】\n', block)
                self.assertIsNotNone(match, doc['id'])
                number = int(match[1])
                self.assertTrue(unique.setdefault(number, block) == block, number)
                if number == 23:
                    self.assertIn('存疑', block)
                    self.assertEqual(len(block.splitlines()), 3)
                else:
                    self.assertGreaterEqual(len(block.splitlines()), 3, number)
                    if match[3] == '名词解释':
                        self.assertRegex(block.splitlines()[1], r'  .*?[A-Za-z]')
        self.assertEqual(set(unique), set(range(1, 376)))
        self.assertEqual(sum(' · 名词解释】' in b for b in unique.values()), 151)
        self.assertIn('globular process', unique[1])
        self.assertIn('口腔正畸学', unique[375])
        self.assertIn('可复性牙髓炎', bodies['ZJU-Y-2003'][0])
        for year, counts in zju.COUNTS.items():
            blocks = bodies[f'ZJU-Y-{year}']
            self.assertEqual(len(blocks), sum(counts), year)
            if year in (2023, 2024):
                for block in blocks[:counts[0]]:
                    self.assertEqual(re.findall(r'\n([A-D])[.,、]', block), list('ABCD'))


if __name__ == '__main__':
    unittest.main()
