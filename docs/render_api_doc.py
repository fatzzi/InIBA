"""Render docs/api-doc.md to docs/api-doc.pdf (SCRUM-58).

The Markdown file is the source; the PDF is what gets submitted. Run after editing the Markdown:

    python docs/render_api_doc.py

Needs the `markdown` package and Google Chrome or Microsoft Edge (headless print to PDF).
"""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import markdown

DOCS = Path(__file__).resolve().parent
SRC, OUT = DOCS / "api-doc.md", DOCS / "api-doc.pdf"

CSS = """
@page { size: A4; margin: 18mm 16mm; }
body { font-family: "Segoe UI", Arial, sans-serif; font-size: 10pt; line-height: 1.45; color: #1d1d1f; }
h1 { font-size: 22pt; margin: 0 0 4pt; color: #6b1d2a; }
h2 { font-size: 15pt; margin-top: 20pt; border-bottom: 2px solid #6b1d2a; padding-bottom: 3pt; color: #6b1d2a;
     break-after: avoid; }
h2:not(:first-of-type) { break-before: page; }
h3 { font-size: 12pt; margin-top: 14pt; break-after: avoid; }
table { border-collapse: collapse; width: 100%; margin: 6pt 0 10pt; break-inside: auto; }
th, td { border: 1px solid #c9c9cf; padding: 3pt 6pt; text-align: left; vertical-align: top; }
th { background: #f3eef0; }
tr { break-inside: avoid; }
code { font-family: Consolas, monospace; font-size: 9pt; background: #f4f4f6; padding: 0 2pt; border-radius: 2pt; }
pre { background: #f4f4f6; padding: 6pt 8pt; border-radius: 3pt; break-inside: avoid; white-space: pre-wrap; }
pre code { background: none; padding: 0; }
"""


def browser() -> str:
    # Chrome first: headless Edge can exit without writing the file while another Edge window is open.
    candidates = [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    ]
    for name in ("google-chrome", "chromium", "chrome", "msedge"):
        if found := shutil.which(name):
            candidates.insert(0, found)
    for c in candidates:
        if Path(c).exists():
            return c
    sys.exit("Edge or Chrome not found")


def main() -> None:
    body = markdown.markdown(SRC.read_text(encoding="utf-8"), extensions=["tables", "fenced_code", "sane_lists"])
    html = f'<!DOCTYPE html><html><head><meta charset="utf-8"><title>InIBA API Document</title>' \
           f"<style>{CSS}</style></head><body>{body}</body></html>"
    with tempfile.TemporaryDirectory() as tmp:
        page = Path(tmp) / "api-doc.html"
        page.write_text(html, encoding="utf-8")
        subprocess.run(
            [browser(), "--headless=new", "--disable-gpu", "--no-pdf-header-footer", f"--user-data-dir={tmp}/profile",
             f"--print-to-pdf={OUT}", page.as_uri()],
            check=True, capture_output=True, timeout=120,
        )
    if not OUT.exists() or OUT.stat().st_mtime < SRC.stat().st_mtime:
        sys.exit("the browser did not write the PDF")
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
