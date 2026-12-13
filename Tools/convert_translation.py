"""Converts a scrollmapper/bible_databases JSON translation (formats/json/<ABBR>.json) to the app's book files.
Usage: python3 convert_translation.py ASV.json ASV Resources/Translations"""
import json, os, re, sys
src, abbr, out_root = sys.argv[1], sys.argv[2], sys.argv[3]
kjv_names = json.load(open(os.path.join(out_root, '..', 'Bible Books', 'Books.json')))
data = json.load(open(src))
assert len(data['books']) == 66
out = os.path.join(out_root, abbr); os.makedirs(out, exist_ok=True)
def clean(t):
    t = t.replace('[Selah', 'Selah').replace('[', '').replace(']', '')
    if abbr == 'YLT':
        t = t.replace('`', '‘').replace("'", '’').replace('--', '—')
    return re.sub(r'\s+', ' ', t).strip()
dropped = []
for name, book in zip(kjv_names, data['books']):
    chapters = []
    for c in book['chapters']:
        verses = []
        for v in c['verses']:
            text = clean(v['text'])
            if not text: dropped.append(f"{name} {c['chapter']}:{v['verse']}"); continue
            verses.append({'verse': str(v['verse']), 'text': text})
        chapters.append({'chapter': str(c['chapter']), 'verses': verses})
    fn = name.replace(' ', '') + '.json'
    with open(os.path.join(out, fn), 'w', encoding='utf-8') as f:
        json.dump({'book': name, 'chapters': chapters}, f, ensure_ascii=False)
print(abbr, 'dropped', len(dropped), dropped)
