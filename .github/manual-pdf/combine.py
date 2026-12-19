"""Combine the PIVlab manual pages (in the order of assets/js/nav.js) into one print-ready HTML file.

usage: python3 combine.py <manual_dir> <out.html> [pagemap.json]   (called by render.py)
"""
import json, re, sys, os
from bs4 import BeautifulSoup

MAN = os.path.abspath(sys.argv[1])
OUT = sys.argv[2]
PAGEMAP = json.load(open(sys.argv[3])) if len(sys.argv) > 3 else {}

# ---- navigation order from nav.js (single source of truth)
navjs = open(os.path.join(MAN, "assets/js/nav.js"), encoding="utf-8").read()
sections = []
for sec in re.finditer(r'title:\s*"([^"]+)",\s*items:\s*\[(.*?)\]\s*\}', navjs, re.S):
    items = re.findall(r'label:\s*"([^"]+)",\s*href:\s*"([^"]+)",\s*status:\s*"(\w+)"', sec.group(2))
    items = [(l, h) for l, h, s in items if s == "live"]
    if items:
        sections.append((sec.group(1), items))

def slug_of(href):
    return "intro" if href == "index.html" else os.path.basename(href)[:-5]

known = {slug_of(h) for _, its in sections for _, h in its}

def fix_link(href, cur):
    if href.startswith(("http://", "https://", "mailto:")):
        return href
    if href.startswith("../wiki"):
        return "https://www.pivlab.de/wiki/" + href[len("../wiki/"):]
    if href.startswith("#"):
        return f"#{cur}--{href[1:]}" if href[1:] != "top" else f"#{cur}"
    path, _, frag = href.partition("#")
    s = slug_of(path.replace("pages/", "")) if path else cur
    if s not in known:
        return "https://www.pivlab.de/manual/" + href
    if not frag or frag == "top":
        return f"#{s}"
    return f"#{s}--{frag}"

chapters = []
for group, items in sections:
    for i, (label, href) in enumerate(items):
        s = slug_of(href)
        fpath = os.path.join(MAN, href)
        soup = BeautifulSoup(open(fpath, encoding="utf-8").read(), "html.parser")
        art = soup.find("article", id="doc")
        base = os.path.dirname(fpath)
        for tag in art.find_all(id=True):
            if tag.name == "h1":
                continue
            tag["id"] = f"{s}--{tag['id']}"
        h1 = art.find("h1")
        h1["id"] = s
        for a in art.find_all("a", href=True):
            a["href"] = fix_link(a["href"], s)
            a.attrs.pop("target", None)
        for img in art.find_all("img", src=True):
            img.attrs.pop("loading", None)
            if not img["src"].startswith("http"):
                img["src"] = "file://" + os.path.normpath(os.path.join(base, img["src"]))
        for d in art.find_all("details"):
            d["open"] = ""
        # anything marked data-web-only (e.g. the "download as PDF" link) is left out of the PDF
        for el in art.select("[data-web-only]"):
            el.decompose()
        if s == "intro":
            h1.string = "Introduction"
            # drop the web-only parts: sidebar hint, "Start here" cards
            for p in art.find_all("p"):
                if "sidebar" in p.get_text():
                    p.decompose()
            sh = art.find(id="intro--start-here-cards")
            if sh:
                prev = sh.find_previous_sibling("h2")
                sh.decompose()
                if prev:
                    prev.decompose()
        kicker = soup.new_tag("div", attrs={"class": "kicker"})
        kicker.string = group
        h1.insert_before(kicker)
        art.name = "section"
        art["class"] = "chapter"
        del art["id"]
        chapters.append((group, label, s, str(art)))

# ---- table of contents
toc = ['<section class="toc-page"><h1 class="toc-h">Contents</h1>']
last = None
for group, label, s, _ in chapters:
    if group != last:
        toc.append(f'<div class="toc-group">{group}</div>')
        last = group
    pg = PAGEMAP.get(s, "")
    title = "Introduction" if s == "intro" else label
    toc.append(f'<a class="toc-row" href="#{s}"><span class="t">{title}</span>'
               f'<span class="dots"></span><span class="p">{pg}</span></a>')
toc.append("</section>")

css = open(os.path.join(MAN, "assets/css/style.css"), encoding="utf-8").read()
css = re.sub(r"url\([^)]*header\.jpg\)", "none", css)
print_css = open(os.path.join(os.path.dirname(__file__), "print.css"), encoding="utf-8").read()

html = f"""<!doctype html><html lang="en" data-theme="light"><head><meta charset="utf-8">
<title>PIVlab Manual</title><style>{css}</style><style>{print_css}</style></head>
<body><main id="doc">{''.join(toc)}{''.join(c[3] for c in chapters)}</main></body></html>"""
open(OUT, "w", encoding="utf-8").write(html)
json.dump([[g, l, s] for g, l, s, _ in chapters], open(OUT + ".chapters.json", "w"))
print(len(chapters), "chapters")
