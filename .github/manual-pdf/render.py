"""Build the PIVlab manual PDF from docs/manual.

Renders all manual pages into one HTML file (combine.py) and prints it with Chrome, twice:
the first pass finds the page where each chapter starts, the second fills in the page
numbers of the contents page. Then a cover page is added in front.

usage: python3 render.py <manual_dir> <out.pdf>
       e.g. python3 .github/manual-pdf/render.py docs/manual PIVlab_Manual.pdf
needs: pip install playwright beautifulsoup4 pypdf  (+ Google Chrome, or: playwright install chromium)
"""
import datetime, json, os, shutil, subprocess, sys, tempfile
from playwright.sync_api import sync_playwright
from pypdf import PdfReader, PdfWriter

MAN, OUT = map(os.path.abspath, sys.argv[1:3])
WD = tempfile.mkdtemp(prefix="manual-pdf-")
CHROME = shutil.which("google-chrome") or shutil.which("google-chrome-stable")
TODAY = datetime.date.today().strftime("%-d %B %Y")
try:
    COMMIT = "commit " + subprocess.run(["git", "-C", MAN, "rev-parse", "--short", "HEAD"],
                                        capture_output=True, text=True, check=True).stdout.strip()
except Exception:
    COMMIT = "the current source"
HERE = os.path.dirname(os.path.abspath(__file__))
LOGO = os.path.normpath(os.path.join(MAN, "../assets/images/pivlab_logo.png"))
html = os.path.join(WD, "manual.html")
FOOT = ('<div style="width:100%;font-family:Roboto,Arial,sans-serif;font-size:7.5pt;color:#8a877a;'
        'padding:0 16mm;display:flex;justify-content:space-between">'
        '<span>PIVlab Manual</span><span class="pageNumber"></span></div>')

def combine(pagemap=None):
    args = [sys.executable, "-I", os.path.join(HERE, "combine.py"), MAN, html]
    if pagemap:
        pm = os.path.join(WD, "pagemap.json"); json.dump(pagemap, open(pm, "w")); args.append(pm)
    subprocess.run(args, check=True)

def pdf(page, src, dst, footer=True):
    page.goto("file://" + src, wait_until="load")
    page.wait_for_timeout(500)
    page.pdf(path=dst, format="A4", print_background=True, prefer_css_page_size=True,
             display_header_footer=footer, header_template="<span></span>",
             footer_template=FOOT if footer else "<span></span>", outline=True, tagged=True)

def chapter_pages(path):
    r = PdfReader(path)
    tops = [o for o in r.outline if not isinstance(o, list)]
    return [r.get_destination_page_number(o) + 1 for o in tops]

cover = os.path.join(WD, "cover.html")
open(cover, "w").write(f"""<!doctype html><html><head><meta charset="utf-8"><style>
@page {{ size: A4; margin: 0; }}
body {{ margin:0; font-family: Roboto, Arial, sans-serif; color:#2b2b2b; }}
.c {{ height: 297mm; display:flex; flex-direction:column; align-items:center; padding-top: 38mm; box-sizing:border-box; }}
img {{ width: 150mm; }}
h1 {{ font-size: 34pt; margin: 6mm 0 2mm; letter-spacing:-.02em; }}
.sub {{ font-size: 13pt; color:#67635a; margin:0; }}
.bar {{ width: 60mm; height: 3px; background:#c3d400; margin: 10mm 0; }}
.meta {{ font-size: 9.5pt; color:#67635a; text-align:center; line-height:1.7; margin-top:auto; padding-bottom: 22mm; }}
a {{ color:#8a6d0a; text-decoration:none; }}
</style></head><body><div class="c">
<img src="file://{LOGO}">
<h1>PIVlab Manual</h1>
<p class="sub">Particle image velocimetry with PIVlab, one task at a time</p>
<div class="bar"></div>
<div class="meta">PDF edition of the online manual at <a href="https://www.pivlab.de/manual/">www.pivlab.de/manual</a><br>
Generated on {TODAY} from the PIVlab repository ({COMMIT})<br>
The online version is always the most recent one.</div>
</div></body></html>""")

with sync_playwright() as p:
    b = p.chromium.launch(executable_path=CHROME) if CHROME else p.chromium.launch()
    pg = b.new_page()
    combine()
    pdf(pg, html, os.path.join(WD, "pass1.pdf"))
    chaps = json.load(open(html + ".chapters.json"))
    starts = chapter_pages(os.path.join(WD, "pass1.pdf"))
    assert len(starts) == len(chaps) + 1, (len(starts), len(chaps))  # +1 for "Contents"
    pagemap = {s: n for (g, l, s), n in zip(chaps, starts[1:])}
    combine(pagemap)
    pdf(pg, html, os.path.join(WD, "body.pdf"))
    assert chapter_pages(os.path.join(WD, "body.pdf")) == starts, "page numbers shifted"
    pdf(pg, cover, os.path.join(WD, "cover.pdf"), footer=False)
    b.close()

w = PdfWriter()
w.append(os.path.join(WD, "cover.pdf"), import_outline=False)
w.append(os.path.join(WD, "body.pdf"))
w.set_page_label(0, 0, prefix="Cover")
w.set_page_label(1, len(w.pages) - 1, style="/D", start=1)
w.add_metadata({"/Title": "PIVlab Manual", "/Author": "William Thielicke",
                "/Subject": "PDF edition of the PIVlab online manual (www.pivlab.de/manual)"})
w.page_mode = "/UseOutlines"
w.compress_identical_objects()
os.makedirs(os.path.dirname(OUT), exist_ok=True)
w.write(OUT)
shutil.rmtree(WD, ignore_errors=True)
print(f"{OUT}: {len(w.pages)} pages, {len(chaps)} chapters")
