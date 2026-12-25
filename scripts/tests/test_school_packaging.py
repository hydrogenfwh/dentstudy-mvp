import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
from package_school_library import package


class SchoolPackagingTests(unittest.TestCase):
    def test_index_keeps_exams_private_and_roundtrips_public_materials(self):
        canonical = SCRIPTS.parent / 'mobile/assets/school_library.json'
        original = json.loads(canonical.read_text())
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / 'school_library.json'
            target.write_bytes(canonical.read_bytes())
            stats = package(target)
            self.assertLess(stats['indexBytes'], 250_000)
            self.assertLess(stats['indexBytes'], stats['canonicalBytes'] / 40)
            index = json.loads(target.with_name('school_library_index.json').read_text())
            self.assertEqual(len(index['schools']), len(original['schools']))
            self.assertEqual(index, json.loads(canonical.with_name('school_library_index.json').read_text()))
            public_bodies = set()
            for before, after in zip(original['schools'], index['schools']):
                self.assertEqual(before['id'], after['id'])
                self.assertEqual(before['materialBundles'], after['materialBundles'])
                self.assertEqual(len(before['documents']), len(after['documents']))
                for full, metadata in zip(before['documents'], after['documents']):
                    self.assertEqual(full['id'], metadata['id'])
                    self.assertNotIn('text', metadata)
                    self.assertNotIn('recalledItems', metadata)
                    if full['section'] == 'recalled':
                        self.assertNotIn('text', full)
                        self.assertNotIn('recalledItems', full)
                        self.assertEqual(metadata['hasText'], full['hasText'])
                        if full['hasText']:
                            self.assertTrue(full['locked'])
                            self.assertTrue(metadata['locked'])
                            self.assertEqual(full['bodyAsset'], metadata['bodyAsset'])
                            self.assertRegex(full['bodyAsset'], r'^/v1/school-exams/body/[0-9a-f]{64}\.json$')
                        else:
                            self.assertNotIn('bodyAsset', full)
                            self.assertNotIn('bodyAsset', metadata)
                        continue
                    self.assertEqual(metadata['hasText'], bool(full['text'].strip()))
                    if not metadata['hasText']:
                        self.assertNotIn('bodyAsset', metadata)
                        continue
                    body = target.parent / metadata['bodyAsset'].removeprefix('assets/')
                    content = body.read_bytes()
                    self.assertEqual(body.stem, hashlib.sha256(content).hexdigest())
                    self.assertEqual(json.loads(content), {'id': full['id'], 'text': full['text']})
                    public_bodies.add(body.name)
            # Flutter bundles the whole folder, including unreferenced older revisions.
            for base in (target.parent, canonical.parent):
                self.assertEqual({f.name for f in (base / 'school_documents').glob('*.json')},
                                 public_bodies)
            # Content-addressed references are deterministic on repeated builds.
            previous = target.with_name('school_library_index.json').read_bytes()
            package(target)
            self.assertEqual(previous, target.with_name('school_library_index.json').read_bytes())


if __name__ == '__main__':
    unittest.main()
