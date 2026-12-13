"""Converts the Treasury of Scripture Knowledge (tskxref.txt, public domain) to Resources/TSK/TSK.json.
Usage: python3 tsk.py tskxref.txt "Resources/Bible Books" Resources/TSK/TSK.json
References that don't exist in the KJV (typos in the source) are left out."""
import glob, json, os, re, sys
src, kjv_dir, out = sys.argv[1], sys.argv[2], sys.argv[3]
names = json.load(open(os.path.join(kjv_dir, 'Books.json')))
exists = set()
for f in glob.glob(os.path.join(kjv_dir, '*.json')):
    if f.endswith('Books.json'): continue
    d = json.load(open(f))
    for ch in d['chapters']:
        for vs in ch['verses']: exists.add((d['book'], int(ch['chapter']), int(vs['verse'])))
def valid(name, chapter, part):
    a, _, z = part.partition('-')
    return a.isdigit() and (z or a).isdigit() and int(a) <= int(z or a) \
        and (name, int(chapter), int(a)) in exists and (name, int(chapter), int(z or a)) in exists
abbr = "ge ex le nu de jos jud ru 1sa 2sa 1ki 2ki 1ch 2ch ezr ne es job ps pr ec so isa jer la eze da ho joe am ob jon mic na hab zep hag zec mal mt mr lu joh ac ro 1co 2co ga eph php col 1th 2th 1ti 2ti tit phm heb jas 1pe 2pe 1jo 2jo 3jo jude re".split()
assert len(abbr) == 66
book = dict(zip(abbr, names))
result, skipped, total = {}, 0, 0
for line in open(src, encoding='latin-1'):
    b, c, v, order, word, refs = line.rstrip('\r\n').split('\t')
    expanded = []
    for r in refs.split(';'):
        m = re.match(r'^(\d?[a-z]+)\s+(\d+):([\d,\-]+)$', r.strip())
        if not m or m.group(1) not in book: skipped += 1; continue
        name, chapter = book[m.group(1)], m.group(2)
        for part in m.group(3).split(','):
            if not part: continue
            if not valid(name, chapter, part): skipped += 1; continue
            expanded.append(f"{name} {chapter}:{part}"); total += 1
    if expanded:
        result.setdefault(f"{names[int(b) - 1]} {c}:{v}", []).append([int(order), word.strip(), expanded])
for key in result: result[key] = [[w, refs] for _, w, refs in sorted(result[key])]
json.dump(result, open(out, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
print('verses', len(result), 'references', total, 'skipped', skipped)
