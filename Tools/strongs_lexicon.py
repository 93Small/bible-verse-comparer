#!/usr/bin/env python3
"""Builds Resources/Strongs/Strongs Lexicon.json from Open Scriptures' Strong's dictionaries
(https://github.com/openscriptures/strongs, CC-BY-SA), keeping for each number its original word,
transliteration and short definition.

    python3 -I Tools/strongs_lexicon.py strongs-greek-dictionary.js strongs-hebrew-dictionary.js out.json

The output is an adaptation of Open Scriptures' work, so it is licensed CC-BY-SA 4.0 as well.
"""
import json
import re
import sys


def load(path):
    text = open(path, encoding="utf-8").read()
    start = text.index("{", text.index("var "))
    end = text.rindex("}") + 1
    return json.loads(text[start:end])


def clean(text):
    text = (text or "").strip().strip("{}").strip()
    text = re.sub(r"\s+", " ", text)
    return text.lstrip("-").rstrip(";,:").strip()


def definition(entry):
    """Strong's definition. In the Greek data its first part sometimes sits at the end of "derivation",
    after the semicolon ("of uncertain affinity; a deity, ..." for G2316), so that's put back."""
    meaning = clean(entry.get("strongs_def"))
    derivation = (entry.get("derivation") or "").strip().rstrip(";").strip()
    if "; " in derivation:
        start = clean(derivation.split("; ", 1)[1])
        if start:
            meaning = f"{start}; {meaning}" if meaning else start
    return meaning or clean(entry.get("kjv_def"))


def main(greek, hebrew, out):
    lexicon = {}
    for path in (greek, hebrew):
        for number, entry in load(path).items():
            number = re.sub(r"^([GH])0*", r"\1", number)
            lemma = clean(entry.get("lemma"))
            translit = clean(entry.get("translit") or entry.get("xlit"))
            if lemma:
                lexicon[number] = [lemma, translit, definition(entry)]
    with open(out, "w", encoding="utf-8") as file:
        json.dump(lexicon, file, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    print(f"{len(lexicon)} entries")


if __name__ == "__main__":
    main(*sys.argv[1:4])
