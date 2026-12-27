#!/usr/bin/env python3
"""Check the relative links of the Markdown files in this repository.

A link to another file must name a file that exists.  A link with a
fragment must name a heading, or an <a id="..."> anchor, of the file it
points to.  Headings are turned into fragments as GitHub does it.
Links to other sites are not followed.

Usage: tools/check_links.py [DIRECTORY]      exit status 1 if a link is broken
"""
import pathlib
import re
import sys
import unicodedata
from urllib.parse import unquote

FENCE = re.compile(r"^\s*(```|~~~)")
HEADING = re.compile(r"^#{1,6}\s+(.*?)\s*#*\s*$")
LINK = re.compile(r"\]\(([^)\s]+)\)|(?:src|href)=\"([^\"]+)\"")
ANCHOR = re.compile(r"<a\s+id=\"([^\"]+)\"")
ELSEWHERE = re.compile(r"^[a-z][a-z0-9+.-]*:", re.IGNORECASE)


def lines_outside_code(path):
    fenced = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if FENCE.match(line):
            fenced = not fenced
        elif not fenced:
            yield line


def fragment_of(heading):
    """The fragment GitHub gives a heading: lower case, letters, digits,
    '_' and '-' kept, spaces become '-', everything else is dropped."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)   # link -> its text
    text = re.sub(r"<[^>]+>", "", text)                       # HTML tags
    text = re.sub(r"[`*]", "", text)                          # code and emphasis marks
    kept = []
    for c in text.lower():
        category = unicodedata.category(c)
        if c in "- " or category[0] in "LM" or category in ("Nd", "Pc"):
            kept.append(c)
    return "".join(kept).replace(" ", "-")


def fragments_in(path):
    found, seen = set(), {}
    for line in lines_outside_code(path):
        found.update(ANCHOR.findall(line))
        heading = HEADING.match(line)
        if heading:
            fragment = fragment_of(heading.group(1))
            count = seen.get(fragment, 0)
            seen[fragment] = count + 1
            found.add(fragment if count == 0 else f"{fragment}-{count}")
    return found


def main(root):
    files = sorted(p for p in root.rglob("*.md") if ".git" not in p.parts)
    fragments = {p.resolve(): fragments_in(p) for p in files}
    checked, broken = 0, []
    for path in files:
        for line in lines_outside_code(path):
            for inline, attribute in LINK.findall(line):
                link = inline or attribute
                if ELSEWHERE.match(link):
                    continue
                checked += 1
                target, _, fragment = link.partition("#")
                goal = (path.parent / unquote(target)).resolve() if target else path.resolve()
                if not goal.exists():
                    broken.append(f"{path.relative_to(root)}: {link}: no such file")
                elif fragment and goal in fragments and unquote(fragment) not in fragments[goal]:
                    broken.append(f"{path.relative_to(root)}: {link}: no such heading or anchor")
    for message in broken:
        print(message)
    print(f"{checked} relative links in {len(files)} files, {len(broken)} broken")
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main(pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")))
