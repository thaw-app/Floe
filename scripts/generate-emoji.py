#!/usr/bin/env python3
"""Writes the emoji table the search reads: every emoji in order, with its name and the words that find it.

    ./scripts/generate-emoji.py

Two sources, each read at the version pinned below:
    Google's emoji-metadata (Apache-2.0)  which emoji there are, in what order, in the form to paste,
                                          with their shortcodes (:joy:) and emoticons (:'D)
    Unicode CLDR annotations (Unicode-3.0)  each emoji's name and search words, and those of the symbols
                                          that are not emoji, such as arrows and currency signs

Every path is fixed and relative to the repository. The only things it reads from elsewhere are those files,
from GitHub at the pinned versions. To move to a newer release, change a pin and run it again.
"""

import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "Sources" / "Floe" / "Resources" / "Emoji.tsv"

EMOJI_METADATA_COMMIT = "173b9b26e8fcbcbe64e1ecbf073a21a96b95c6b1"
EMOJI_VERSION = "18_0"
CLDR_VERSION = "49.0.0"
LANGUAGE = "en"

ORDERING = (f"https://raw.githubusercontent.com/googlefonts/emoji-metadata/{EMOJI_METADATA_COMMIT}/"
            f"emoji_{EMOJI_VERSION}_ordering.json")
CLDR = "https://raw.githubusercontent.com/unicode-org/cldr-json/{version}/cldr-json/{package}/{folder}/{language}/annotations.json"

VARIATION_SELECTOR = "\ufe0f"
SKIN_TONES = {chr(value) for value in range(0x1F3FB, 0x1F400)}
# Skin tones and hair styles: parts that other emoji are built from, not emoji to pick on their own.
COMPONENTS = SKIN_TONES | {chr(value) for value in range(0x1F9B0, 0x1F9B4)}

HEADER = f"""\
# Written by scripts/generate-emoji.py. Do not edit: change the script and run it again.
# Emoji from Google's emoji-metadata, emoji_{EMOJI_VERSION}_ordering.json at {EMOJI_METADATA_COMMIT[:12]}, Apache-2.0.
# Names and search words from the Unicode CLDR {CLDR_VERSION} annotations ({LANGUAGE}), Unicode-3.0.
# The license texts are in LICENSES. One emoji or symbol per line: the character, its name, then each word
# that finds it, separated by tabs. Emoji come first, in the order an emoji picker shows them.
"""


def fetch(url: str):
    with urllib.request.urlopen(url, timeout=30) as response:
        return json.load(response)


def annotations(package: str, folder: str, key: str) -> dict:
    url = CLDR.format(version=CLDR_VERSION, package=package, folder=folder, language=LANGUAGE)
    return fetch(url)[key]["annotations"]


def words(*groups) -> list:
    """The words in order, each once, whatever its case."""
    seen = set()
    out = []
    for group in groups:
        for word in group:
            word = word.strip()
            if word and word.lower() not in seen:
                seen.add(word.lower())
                out.append(word)
    return out


def row(character: str, name: str, keywords: list) -> str:
    fields = [character, name, *keywords]
    if any("\t" in field or "\n" in field for field in fields):
        sys.exit(f"error: a tab or a line break in the entry for {character!r}")
    return "\t".join(fields)


def picker_emoji(ordering: list):
    """Each emoji the picker shows, in its order, with its shortcodes and emoticons."""
    for group in ordering:
        for emoji in group["emoji"]:
            shortcodes = [code.strip(":").replace("_", " ") for code in emoji["shortcodes"]]
            yield "".join(map(chr, emoji["base"])), shortcodes + emoji["emoticons"]
            # The picker hides 👩‍💻 and 👨‍💻 among the skin tones of 🧑‍💻. The search lists each; Floe adds tones itself.
            for alternate in emoji["alternates"]:
                character = "".join(map(chr, alternate))
                if not SKIN_TONES & set(character):
                    yield character, []


def named_symbols(annotated: dict):
    """Each character CLDR names that can be picked on its own."""
    for key in annotated:
        if key not in COMPONENTS and not SKIN_TONES & set(key):
            yield key, []


def main() -> int:
    ordering = fetch(ORDERING)
    # CLDR writes its keys without the variation selector. The derived file has the sequences: flags, keycaps,
    # people in a job, families, and every form in a skin tone.
    plain = annotations("cldr-annotations-full", "annotations", "annotations")
    derived = annotations("cldr-annotations-derived-full", "annotationsDerived", "annotationsDerived")
    rows = []
    seen = set()

    def add(entries) -> None:
        for character, extra in entries:
            key = character.replace(VARIATION_SELECTOR, "")
            # The picker shows a few in two groups, 🔥 among the faces and with the weather; the first place is kept.
            if key in seen:
                continue
            annotation = plain.get(key) or derived.get(key)
            if annotation is None:
                sys.exit(f"error: CLDR {CLDR_VERSION} has no name for {character!r}")
            rows.append(row(character, annotation["tts"][0], words(annotation.get("default", []), extra)))
            seen.add(key)

    add(picker_emoji(ordering))
    emoji_count = len(rows)
    # Then the symbols CLDR names, and last what only its derived file has: gendered families, currencies by country.
    add(named_symbols(plain))
    add(named_symbols(derived))
    TABLE.write_text(HEADER + "\n".join(rows) + "\n", encoding="utf-8")
    print(f"wrote {TABLE.relative_to(ROOT)}: {emoji_count} emoji from the picker and {len(rows) - emoji_count} more")
    return 0


if __name__ == "__main__":
    sys.exit(main())
