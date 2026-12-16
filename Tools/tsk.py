"""Converts the Treasury of Scripture Knowledge (tskxref.txt, public domain) to Resources/TSK/TSK.bin.
Usage: python3 -I tsk.py tskxref.txt "Resources/Bible Books" Resources/TSK/TSK.bin
   or: python3 -I tsk.py --from-json TSK.json "Resources/Bible Books" Resources/TSK/TSK.bin
       (from the JSON that earlier versions of this script wrote)
References that don't exist in the KJV (typos in the source) are left out.

TSK.bin is little-endian. Every verse is packed in a UInt32 as book << 24 | chapter << 16 | first << 8 | last
(book 0 = Genesis, in Books.json's order; a single verse has first == last). After the magic "TSK2":
  UInt32 counts: verses V, entries E, references R, bytes of words W, bytes of book names N
  V  x UInt32  the verses that have entries, ascending
  V+1 x UInt32 where each verse's entries start (an entry is a word or phrase of the verse)
  E  x UInt32  each entry's word, as a line number in the words
  E+1 x UInt32 where each entry's references start
  R  x UInt32  the references, packed like the verses
  W  bytes     the distinct words and phrases, UTF-8, one per line
  N  bytes     the 66 book names, UTF-8, one per line"""
import glob, json, os, re, struct, sys

def pack(book, chapter, first, last):
    assert 0 <= book < 66 and 0 < chapter < 256 and 0 < first <= last < 256
    return book << 24 | chapter << 16 | first << 8 | last

def write_binary(result, names, out):
    """result: {"Genesis 1:1": [[word, ["Proverbs 8:22-24", ...]], ...]} for KJV book names."""
    position = {name: i for i, name in enumerate(names)}
    def parse(ref):
        m = re.match(r'^(.+) (\d+):(\d+)(?:-(\d+))?$', ref)
        return pack(position[m.group(1)], int(m.group(2)), int(m.group(3)), int(m.group(4) or m.group(3)))
    verses = sorted((parse(key), entries) for key, entries in result.items())
    words, word_ids = [], {}
    entry_starts, entry_words, ref_starts, refs = [0], [], [0], []
    for _, entries in verses:
        for word, references in entries:
            if word not in word_ids: word_ids[word] = len(words); words.append(word)
            entry_words.append(word_ids[word])
            refs += [parse(r) for r in references]
            ref_starts.append(len(refs))
        entry_starts.append(len(entry_words))
    assert all('\n' not in w for w in words)
    word_bytes, name_bytes = '\n'.join(words).encode('utf-8'), '\n'.join(names).encode('utf-8')
    with open(out, 'wb') as f:
        f.write(b'TSK2')
        f.write(struct.pack('<5I', len(verses), len(entry_words), len(refs), len(word_bytes), len(name_bytes)))
        for array in ([code for code, _ in verses], entry_starts, entry_words, ref_starts, refs):
            f.write(struct.pack(f'<{len(array)}I', *array))
        f.write(word_bytes); f.write(name_bytes)
    print('verses', len(verses), 'entries', len(entry_words), 'references', len(refs), 'words', len(words), 'bytes', os.path.getsize(out))

if sys.argv[1] == '--from-json':
    src, kjv_dir, out = sys.argv[2], sys.argv[3], sys.argv[4]
    write_binary(json.load(open(src, encoding='utf-8')), json.load(open(os.path.join(kjv_dir, 'Books.json'))), out)
    sys.exit()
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
print('references', total, 'skipped', skipped)
write_binary(result, names, out)
