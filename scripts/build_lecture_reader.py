"""Build a private page database from the author's paginated HTML, without publishing sources."""
import argparse
import base64
from collections import defaultdict
import hashlib
import html
import json
import os
from pathlib import Path
import re
import sqlite3
from urllib.parse import urlsplit

from lxml import html as tree

BOOKS = {'anatomy': 'anatomy', 'path': 'pathology', 'endo': 'endo',
         'perio': 'perio', 'mucosa': 'mucosa', 'oms': 'surgery',
         'prostho': 'prostho', 'ortho': 'ortho'}
PREFIX = '/api/v1/teeth/lectures/'
TAGS = set('a div h1 h2 p details summary h3 span em b small strong table thead tr th tbody td figure img figcaption i br sup sub ol ul li'.split())
ATTR = set('id lang class aria-label tabindex role width height alt rowspan colspan'.split())


def serialize(el):
    return tree.tostring(el, encoding='unicode', with_tail=False)


def chapter_pages(layout, leaders):
    """Keep source page boundaries and start every new chapter on its own page."""
    rows = []
    for origin_page, row in enumerate(layout['layout'], 3):
        assert row['n'] == origin_page and row['orig']
        for i, key in enumerate(row['orig']):
            if not i or str(key) in leaders:
                rows.append({'n': len(rows) + 3, 'source': origin_page, 'orig': []})
            rows[-1]['orig'].append(key)
    return rows


def build(db, root, catalog, source_dir, out):
    k = catalog['k']
    slug = BOOKS[k]
    name = catalog['name']
    layout = json.loads((root / k / 'layout.json').read_text())
    source = (source_dir / Path(catalog['html']).name).read_bytes()
    expected = catalog.get('sha256') or hashlib.sha256((root / k / 'index.html').read_bytes()).hexdigest()
    if hashlib.sha256(source).hexdigest() != expected:
        raise ValueError(f'{name} does not match the pagination source')
    doc = tree.fromstring(source.decode('utf-8'))
    main = doc.xpath('//main')[0]
    intro = main.get_element_by_id('intro')
    for elem in intro.xpath('.//div[@class="quick"]'):
        elem.drop_tree()
    blocks = {e.get('data-orig'): e for e in main.xpath('.//*[@data-orig]')}
    pages = layout['blockPage']
    assert pages.keys() == blocks.keys()
    assert sorted(int(k) for k in pages) == sorted(i for row in layout['layout'] for i in row['orig'])
    assert layout['no'] == catalog['pages'] == len(layout['layout']) + 2
    leaders = {art.xpath('.//*[@data-orig]')[0].get('data-orig') for art in main.xpath('./article')}
    rows = chapter_pages(layout, leaders)
    pages = {str(i): r['n'] for r in rows for i in r['orig']}
    chunks = defaultdict(list)
    targets = {'top': 1, 'intro': 1}
    ids = defaultdict(list)
    toc = []
    meta = {'id': slug, 'name': name, 'ed': catalog['ed'], 'pages': len(rows) + 2, 'toc': toc, 'splits': [],
            'terms': len(layout['indexPage']), 'figures': len(main.xpath('.//img')),
            'exams': len(main.xpath('.//*[@data-year]'))}
    for art in main.xpath('./article'):
        lead = art.xpath('.//*[@data-orig]')[0].get('data-orig')
        pg = pages[lead]
        aid = art.get('id')
        toc.append([art.get('data-cn'), art.get('data-title'), pg, aid])
        for elem in art.xpath('self::* | .//section[@id]'):
            first = elem.xpath('.//*[@data-orig]')[0].get('data-orig')
            ids[first].append(elem.get('id'))
            targets[elem.get('id')] = pages[first]
        for node in art.xpath('./div[@class="mini" or @class="letters"]'):
            chunks[lead].append(node)
    for origin, block in blocks.items():
        for el in block.iter():
            if el.get('id'):
                targets[el.get('id')] = pages[origin]
    links, count = 0, 0

    def clean(elem, page):
        nonlocal links, count
        for node in elem.iter():
            if node.tag not in TAGS:
                raise ValueError(f'Unexpected tag {node.tag}')
            attributes = dict(node.attrib)
            node.attrib.clear()
            for key, value in attributes.items():
                if key in ATTR:
                    node.set(key, value)
            if node.tag == 'a':
                uri = attributes['href']
                if uri.startswith('#'):
                    target = uri[1:]
                    if not re.fullmatch(r'[A-Za-z0-9_-]+', target):
                        raise ValueError(target)
                    node.set('href', f'#/{slug}/{targets[target]}/{target}')
                    links += 1
                elif urlsplit(uri).scheme == 'https':
                    node.set('href', uri)
                    node.set('target', '_blank')
                    node.set('rel', 'noopener noreferrer')
                else:
                    raise ValueError('unsupported reference')
            if node.tag == 'img':
                kind, content = attributes['src'].split(',', 1)
                assert kind == 'data:image/jpeg;base64'
                binary = base64.b64decode(content, validate=True)
                assert binary.startswith(b'\xff\xd8')
                count += 1
                db.execute('INSERT INTO images VALUES (?,?,?,?)', (slug, page, count, binary))
                node.set('src', f'{PREFIX}{slug}/image/{page}/{count}')
                node.set('loading', 'lazy')
                node.set('decoding', 'async')
                node.set('draggable', 'false')
        return serialize(elem)

    def link(page, anchor, title):
        return f'<a href="#/{slug}/{page}/{anchor}">{html.escape(title)}</a>'

    first = clean(intro, 1)
    first += '<div class="mini">' + link(2, 'contents', '章节目录') + link(toc[0][2], toc[0][3], '开始阅读 →') + link(toc[-1][2], toc[-1][3], '英汉术语索引') + '</div>'
    second = '<h1 id="contents">章节目录</h1><div class="contents">' + ''.join(
        link(p, anchor, f'{label}　{title}　·　{p}') for label, title, p, anchor in toc) + '</div>'
    pages_html = {1: first, 2: second}
    source_offset = 0
    for row in rows:
        page = row['n']
        body = []
        for number in row['orig']:
            origin = str(number)
            el = blocks[origin]
            assert pages[origin] == page
            for id_ in ids[origin]:
                body.append(f'<span id="{html.escape(id_)}" class="anchor"></span>')
            desc = ' '.join(' '.join(el.itertext()).split())
            kind = 'exam' if el.get('data-year') else 'term' if 'termrow' in el.get('class') else 'text'
            school = el.get('data-school', '')
            year = el.get('data-year', '')
            anchor = 'b' + origin
            db.execute('INSERT INTO hits VALUES (?,?,?,?,?,?,?)', (slug, page, anchor, kind, school, year, desc))
            body.append(f'<div id="{anchor}" class="unit">{clean(el, page)}</div>')
            body.extend(clean(node, page) for node in chunks[origin])
        pages_html[page] = ''.join(body)
        # v1 ranges use browser text offsets (UTF-16), scoped to each old page.
        # Save only cut locations and IDs for compatibility with existing deep links.
        if page == 3 or rows[page - 4]['source'] != row['source']:
            source_offset = 0
        fragment = tree.fragment_fromstring(pages_html[page], create_parent=True)
        if source_offset:
            meta['splits'].append([row['source'], source_offset, fragment.xpath('.//*[@id]/@id')])
        source_offset += len(fragment.text_content().encode('utf-16-le')) // 2
    assert len(pages_html) == meta['pages'] == catalog['pages'] + len(meta['splits'])
    assert count == meta['figures']
    assert all(pages_html[pg].startswith(f'<span id="{aid}" class="anchor">')
               for _, _, pg, aid in toc)
    for p, content in pages_html.items():
        if 'data:image/' in content or '<script' in content or 'file://' in content:
            raise ValueError('unexpected embedded asset')
        db.execute('INSERT INTO pages VALUES (?,?,?)', (slug, p, content))
    meta['years'] = sorted({r[0] for r in db.execute('SELECT DISTINCT year FROM hits WHERE book=? AND kind="exam"', (slug,))}, reverse=True)
    meta['schools'] = sorted({r[0] for r in db.execute('SELECT DISTINCT school FROM hits WHERE book=? AND kind="exam"', (slug,))})
    print(slug, len(pages_html), count, links, len(blocks), flush=True)
    return meta


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('layout_root', type=Path)
    ap.add_argument('sources', type=Path)
    ap.add_argument('out', type=Path)
    args = ap.parse_args()
    root, source, out = args.layout_root, args.sources, args.out
    if 'web' in out.resolve().parts or 'assets' in out.resolve().parts:
        raise ValueError('Use a private output directory')
    os.umask(0o077)
    out.mkdir(mode=0o700, exist_ok=True, parents=True)
    tmp = out / ('build-' + str(os.getpid()) + '.sqlite3')
    db = sqlite3.connect(tmp)
    try:
        db.executescript("""
        CREATE TABLE pages(book TEXT,p INTEGER,html TEXT,PRIMARY KEY(book,p));
        CREATE TABLE images(book TEXT,p INTEGER,i INTEGER,data BLOB,PRIMARY KEY(book,p,i));
        CREATE TABLE hits(book TEXT,p INTEGER,anchor TEXT,kind TEXT,school TEXT,year TEXT,txt TEXT);
        CREATE INDEX lookup ON hits(book,p);
        CREATE TABLE catalog(body TEXT);
        """)
        catalog = json.loads((root / 'package-data.json').read_text())
        assert set(BOOKS) == {b['k'] for b in catalog} and len(catalog) == 8
        meta = [build(db, root, entry, source, out) for entry in catalog]
        db.execute('INSERT INTO catalog VALUES (?)', (json.dumps(meta, ensure_ascii=False),))
        db.commit()
        assert db.execute('PRAGMA integrity_check').fetchone()[0] == 'ok'
    finally:
        db.close()
    os.replace(tmp, out / 'books.sqlite3')


if __name__ == '__main__':
    main()
