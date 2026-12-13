"""Builds Resources/Strongs/KJV Strongs.json from eBible.org's KJV with Strong's numbers (eng-kjv_usfm.zip,
public domain), aligned word by word to the app's KJV.
Usage: python3 strongs.py <unzipped usfm folder> "Resources/Bible Books" "Resources/Strongs/KJV Strongs.json""""
import json, os, re, sys, difflib, glob
usfm_dir, kjv_dir, out_file = sys.argv[1], sys.argv[2], sys.argv[3]
CODES = "GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST JOB PSA PRO ECC SNG ISA JER LAM EZK DAN HOS JOL AMO OBA JON MIC NAM HAB ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV".split()
names = json.load(open(os.path.join(kjv_dir, 'Books.json')))
assert len(CODES) == len(names) == 66
WORD = re.compile(r"[^\W\d_]+(?:['’][^\W\d_]+)*|\d+(?:[.,]\d+)?")
def keys(t): return [w.lower().replace('’', "'") for w in WORD.findall(t)]
# Words that don't carry a tagged phrase's meaning ("he gave", "the world", "an house").
STOP = set("a an the he she it they we ye i you thou him her them us me thee his its their our your my thy thine of to in on at by for with from unto upon and or but that this these those which who whom be is was were shall will should would may might must not no have hath had do did doth there then so as".split())
TAG = re.compile(r'\\\+?w\s+([^|\\]*?)\|strong="([^"]+)"\s*\\\+?w\*')
def parse(path):
    text = open(path, encoding='utf-8').read()
    text = re.sub(r'\\f\s.*?\\f\*', ' ', text, flags=re.S)
    text = re.sub(r'\\x\s.*?\\x\*', ' ', text, flags=re.S)
    verses, chapter, current, buf = {}, 0, None, []
    def flush():
        if current is not None: verses[(chapter, current)] = ' '.join(buf)
    for line in text.split('\n'):
        m = re.match(r'\\c\s+(\d+)', line)
        if m: flush(); chapter, current, buf = int(m.group(1)), None, []; continue
        for part in re.split(r'(?=\\v\s+\d+)', line):
            mv = re.match(r'\\v\s+(\d+)\s*(.*)', part, flags=re.S)
            if mv: flush(); current, buf = int(mv.group(1)), [mv.group(2)]
            elif current is not None: buf.append(part)
    flush()
    return verses
def tagged_tokens(raw):
    """(key, strong or None) for each word of a USFM verse, in order."""
    out, pos = [], 0
    for m in TAG.finditer(raw):
        out += [(k, None) for k in keys(re.sub(r'\\[a-z0-9+]+\*?', ' ', raw[pos:m.start()]))]
        words = keys(m.group(1)); tag = '+'.join(sorted(set(re.sub(r'^([GH])0*', r'\1', s) for s in m.group(2).split())))
        content = [i for i, w in enumerate(words) if w not in STOP] or list(range(len(words)))
        out += [(w, tag if i in content else None) for i, w in enumerate(words)]
        pos = m.end()
    out += [(k, None) for k in keys(re.sub(r'\\[a-z0-9+]+\*?', ' ', raw[pos:]))]
    return out
result, stats = {}, [0, 0, 0]
for code, name in zip(CODES, names):
    path = glob.glob(os.path.join(usfm_dir, f'*-{code}eng-kjv.usfm'))[0]
    usfm = parse(path)
    book = json.load(open(os.path.join(kjv_dir, name.replace(' ', '') + '.json')))
    for c in book['chapters']:
        for v in c['verses']:
            ref = f"{book['book']} {c['chapter']}:{v['verse']}"
            ours = keys(v['text'])
            theirs = tagged_tokens(usfm.get((int(c['chapter']), int(v['verse'])), ''))
            tags = [None] * len(ours)
            sm = difflib.SequenceMatcher(None, ours, [k for k, _ in theirs], autojunk=False)
            for a, b, n in sm.get_matching_blocks():
                for i in range(n): tags[a + i] = theirs[b + i][1]
            stats[0] += len(ours); stats[1] += sum(t is not None for t in tags); stats[2] += sm.ratio() < 0.9
            result[ref] = ' '.join(t or '-' for t in tags)
json.dump(result, open(out_file, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
print('verses', len(result), 'words', stats[0], 'tagged', stats[1], f'({stats[1]/stats[0]:.1%})', 'poorly aligned verses', stats[2])
