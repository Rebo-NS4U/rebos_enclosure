#!/usr/bin/env python3
"""Minimal office format converter using only the Python stdlib.

Usage:
    office_convert.py docx  <in.html>  <out.docx>
    office_convert.py docx  <in.docx>  <out.html>
    office_convert.py odt   <in.html>  <out.odt>
    office_convert.py odt   <in.odt>   <out.html>
    office_convert.py xlsx  <in.csv>   <out.xlsx>
    office_convert.py pptx  <in.json>  <out.pptx>
"""

import csv
import html
import json
import re
import sys
import zipfile
from html.parser import HTMLParser
from pathlib import Path
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape as xml_escape

# ---------------------------------------------------------------------------
# XML namespaces
# ---------------------------------------------------------------------------

DOCX_CT = "application/vnd.openxmlformats-package.content-types+xml"
DOCX_RELS = "http://schemas.openxmlformats.org/package/2006/relationships"
DOCX_WORD_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

ODT_MIMETYPE = "application/vnd.oasis.opendocument.text"
ODT_NS = {
    "office": "urn:oasis:names:tc:opendocument:xmlns:office:1.0",
    "style": "urn:oasis:names:tc:opendocument:xmlns:style:1.0",
    "text": "urn:oasis:names:tc:opendocument:xmlns:text:1.0",
    "fo": "urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0",
    "xlink": "http://www.w3.org/1999/xlink",
    "dc": "http://purl.org/dc/elements/1.1/",
    "meta": "urn:oasis:names:tc:opendocument:xmlns:meta:1.0",
    "number": "urn:oasis:names:tc:opendocument:xmlns:datastyle:1.0",
    "svg": "urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0",
    "chart": "urn:oasis:names:tc:opendocument:xmlns:chart:1.0",
    "dr3d": "urn:oasis:names:tc:opendocument:xmlns:dr3d:1.0",
    "math": "http://www.w3.org/1998/Math/MathML",
    "form": "urn:oasis:names:tc:opendocument:xmlns:form:1.0",
    "script": "urn:oasis:names:tc:opendocument:xmlns:script:1.0",
}

PPTX_NS = {
    "a": "http://schemas.openxmlformats.org/drawingml/2006/main",
    "p": "http://schemas.openxmlformats.org/presentationml/2006/main",
    "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
}


# ---------------------------------------------------------------------------
# HTML parsing helpers
# ---------------------------------------------------------------------------

class _HtmlParser(HTMLParser):
    """Convert simple HTML into a list of paragraphs with inline formatting."""

    def __init__(self):
        super().__init__()
        self.paragraphs = []
        self._buf = []
        self._style = "Normal"
        self._bold = 0
        self._italic = 0
        self._underline = 0
        self._strike = 0

    def _fmt(self):
        return {
            "bold": self._bold > 0,
            "italic": self._italic > 0,
            "underline": self._underline > 0,
            "strike": self._strike > 0,
        }

    def _flush(self):
        if not self._buf:
            return
        runs = []
        for text, fmt in self._buf:
            runs.append({"text": text, **fmt})
        self.paragraphs.append({"style": self._style, "runs": runs})
        self._buf = []

    def _set_block(self, style):
        self._flush()
        self._style = style

    def handle_starttag(self, tag, attrs):
        if tag in ("p", "div", "blockquote"):
            self._set_block("Normal")
        elif tag in ("h1", "h2", "h3", "h4", "h5", "h6"):
            self._set_block(f"Heading{tag[1:]}")
        elif tag in ("b", "strong"):
            self._bold += 1
        elif tag in ("i", "em"):
            self._italic += 1
        elif tag == "u":
            self._underline += 1
        elif tag in ("s", "strike", "del"):
            self._strike += 1
        elif tag == "br":
            self._buf.append(("\n", self._fmt()))

    def handle_endtag(self, tag):
        if tag in ("p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"):
            self._flush()
            self._style = "Normal"
        elif tag in ("b", "strong"):
            self._bold = max(0, self._bold - 1)
        elif tag in ("i", "em"):
            self._italic = max(0, self._italic - 1)
        elif tag == "u":
            self._underline = max(0, self._underline - 1)
        elif tag in ("s", "strike", "del"):
            self._strike = max(0, self._strike - 1)

    def handle_data(self, data):
        if data:
            self._buf.append((data, self._fmt()))

    def close(self):
        super().close()
        self._flush()


def parse_html(html_text):
    parser = _HtmlParser()
    parser.feed(html_text)
    parser.close()
    return parser.paragraphs


def _run_html(run):
    text = html.escape(run["text"])
    if run.get("bold"):
        text = f"<b>{text}</b>"
    if run.get("italic"):
        text = f"<i>{text}</i>"
    if run.get("underline"):
        text = f"<u>{text}</u>"
    if run.get("strike"):
        text = f"<s>{text}</s>"
    return text


def paragraphs_to_html(paragraphs):
    parts = ["<html><body>"]
    for p in paragraphs:
        runs = "".join(_run_html(r) for r in p["runs"])
        style = p["style"]
        if style.startswith("Heading"):
            level = style[7:] or "1"
            parts.append(f"<h{level}>{runs}</h{level}>")
        else:
            parts.append(f"<p>{runs}</p>")
    parts.append("</body></html>")
    return "".join(parts)


# ---------------------------------------------------------------------------
# DOCX
# ---------------------------------------------------------------------------

def _docx_text_xml(text):
    out = []
    for ch in text:
        if ch == "\n":
            out.append("<w:br/>")
        elif ch == "\r":
            continue
        else:
            out.append(xml_escape(ch))
    return "".join(out)


def _docx_run_xml(run):
    props = []
    if run.get("bold"):
        props.append("<w:b/>")
    if run.get("italic"):
        props.append("<w:i/>")
    if run.get("underline"):
        props.append('<w:u w:val="single"/>')
    if run.get("strike"):
        props.append("<w:strike/>")
    inner = _docx_text_xml(run["text"])
    if not inner:
        return ""
    rpr = f"<w:rPr>{''.join(props)}</w:rPr>" if props else ""
    return f"<w:r>{rpr}<w:t xml:space=\"preserve\">{inner}</w:t></w:r>"


def _docx_paragraph_xml(p):
    runs = "".join(_docx_run_xml(r) for r in p["runs"])
    style = p["style"]
    ppr = ""
    if style.startswith("Heading"):
        ppr = f'<w:pPr><w:pStyle w:val="Heading{style[7:]}"/></w:pPr>'
    elif style != "Normal":
        ppr = f'<w:pPr><w:pStyle w:val="{xml_escape(style)}"/></w:pPr>'
    return f"<w:p>{ppr}{runs}</w:p>"


def _docx_styles_xml():
    return """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="heading 1"/>
    <w:basedOn w:val="Normal"/>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading2">
    <w:name w:val="heading 2"/>
    <w:basedOn w:val="Normal"/>
  </w:style>
</w:styles>"""


def _docx_rels_xml():
    return """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>"""


def write_docx(paragraphs, path):
    body = "".join(_docx_paragraph_xml(p) for p in paragraphs)
    document_xml = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    {body}
    <w:sectPr>
      <w:pgSz w:w="12240" w:h="15840"/>
      <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/>
    </w:sectPr>
  </w:body>
</w:document>"""

    content_types = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>"""

    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"""

    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", content_types)
        zf.writestr("_rels/.rels", rels)
        zf.writestr("word/document.xml", document_xml)
        zf.writestr("word/styles.xml", _docx_styles_xml())
        zf.writestr("word/_rels/document.xml.rels", _docx_rels_xml())


def _local_name(tag):
    return tag.split("}")[-1] if tag.startswith("{") else tag


def _docx_val_on(elem):
    val = elem.get(f"{{{DOCX_WORD_NS}}}val")
    return val is None or val not in ("0", "false")


def read_docx(path):
    with zipfile.ZipFile(path, "r") as zf:
        tree = ET.parse(zf.open("word/document.xml"))
    root = tree.getroot()
    ns = {"w": DOCX_WORD_NS}
    paragraphs = []
    body = root.find("w:body", ns)
    if body is None:
        return paragraphs
    for p in body.findall("w:p", ns):
        style = "Normal"
        pPr = p.find("w:pPr", ns)
        if pPr is not None:
            pStyle = pPr.find("w:pStyle", ns)
            if pStyle is not None:
                raw = pStyle.get(f"{{{DOCX_WORD_NS}}}val") or "Normal"
                if raw.startswith("Heading"):
                    style = raw
                elif raw in ("Title",):
                    style = "Heading1"
        runs = []
        for r in p.findall("w:r", ns):
            rpr = r.find("w:rPr", ns)
            fmt = {"bold": False, "italic": False, "underline": False, "strike": False}
            if rpr is not None:
                fmt["bold"] = rpr.find("w:b", ns) is not None and _docx_val_on(rpr.find("w:b", ns))
                fmt["italic"] = rpr.find("w:i", ns) is not None and _docx_val_on(rpr.find("w:i", ns))
                fmt["underline"] = rpr.find("w:u", ns) is not None
                fmt["strike"] = rpr.find("w:strike", ns) is not None
            texts = []
            for t in r.findall("w:t", ns):
                texts.append(t.text or "")
            if texts:
                runs.append({"text": "".join(texts), **fmt})
        paragraphs.append({"style": style, "runs": runs})
    return paragraphs


def docx_to_html(infile, outfile):
    paragraphs = read_docx(infile)
    Path(outfile).write_text(paragraphs_to_html(paragraphs), encoding="utf-8")


# ---------------------------------------------------------------------------
# ODT
# ---------------------------------------------------------------------------

def _odt_run_xml(run):
    text = xml_escape(run["text"])
    # Preserve line breaks inside a run.
    text = text.replace("\n", "<text:line-break/>")
    if run.get("strike"):
        text = f'<text:span text:style-name="T_Strike">{text}</text:span>'
    if run.get("underline"):
        text = f'<text:span text:style-name="T_Underline">{text}</text:span>'
    if run.get("italic"):
        text = f'<text:span text:style-name="T_Italic">{text}</text:span>'
    if run.get("bold"):
        text = f'<text:span text:style-name="T_Bold">{text}</text:span>'
    return text


def _odt_paragraph_xml(p):
    runs = "".join(_odt_run_xml(r) for r in p["runs"])
    style = p["style"]
    if style.startswith("Heading"):
        level = style[7:] or "1"
        return f'<text:h text:style-name="P_Heading{level}" text:outline-level="{level}">{runs}</text:h>'
    return f'<text:p text:style-name="P_Normal">{runs}</text:p>'


def _odt_content_xml(paragraphs):
    ns_decl = " ".join(f'xmlns:{k}="{v}"' for k, v in ODT_NS.items())
    styles = """<style:style style:name="Standard" style:family="paragraph"/>
<style:style style:name="Heading_20_1" style:family="paragraph"/>
<style:style style:name="Heading_20_2" style:family="paragraph"/>
<style:style style:name="P_Normal" style:family="paragraph" style:parent-style-name="Standard"/>
<style:style style:name="P_Heading1" style:family="paragraph" style:parent-style-name="Heading_20_1"/>
<style:style style:name="P_Heading2" style:family="paragraph" style:parent-style-name="Heading_20_2"/>
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid" style:text-underline-width="auto" style:text-underline-color="font-color"/></style:style>
<style:style style:name="T_Strike" style:family="text"><style:text-properties style:text-line-through-style="solid"/></style:style>"""

    body = "".join(_odt_paragraph_xml(p) for p in paragraphs)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<office:document-content {ns_decl} office:version="1.3">
  <office:scripts/>
  <office:font-face-decls>
    <style:font-face style:name="Liberation Serif" svg:font-family="'Liberation Serif'" style:font-family-generic="roman" style:font-pitch="variable"/>
  </office:font-face-decls>
  <office:automatic-styles>
    {styles}
  </office:automatic-styles>
  <office:body>
    <office:text>
      {body}
    </office:text>
  </office:body>
</office:document-content>"""


def _odt_styles_xml():
    ns_decl = " ".join(f'xmlns:{k}="{v}"' for k, v in ODT_NS.items())
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles {ns_decl} office:version="1.3">
  <office:styles>
    <style:style style:name="Standard" style:family="paragraph"/>
    <style:style style:name="Heading_20_1" style:family="paragraph"/>
    <style:style style:name="Heading_20_2" style:family="paragraph"/>
  </office:styles>
</office:document-styles>"""


def _odt_meta_xml():
    ns_decl = " ".join(f'xmlns:{k}="{v}"' for k, v in ODT_NS.items())
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<office:document-meta {ns_decl} office:version="1.3">
  <office:meta>
    <meta:generator>rebos_shell office_convert</meta:generator>
  </office:meta>
</office:document-meta>"""


def _odt_manifest_xml():
    return """<?xml version="1.0" encoding="UTF-8"?>
<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0">
  <manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/>
  <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
  <manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>
  <manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/>
</manifest:manifest>"""


def write_odt(paragraphs, path):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        # ODF requires the mimetype entry to be first and stored uncompressed.
        info = zipfile.ZipInfo("mimetype")
        info.compress_type = zipfile.ZIP_STORED
        zf.writestr(info, ODT_MIMETYPE)
        zf.writestr("content.xml", _odt_content_xml(paragraphs))
        zf.writestr("styles.xml", _odt_styles_xml())
        zf.writestr("meta.xml", _odt_meta_xml())
        zf.writestr("META-INF/manifest.xml", _odt_manifest_xml())


def _odt_node_text(elem):
    parts = []
    if elem.text:
        parts.append(elem.text)
    text_ns = ODT_NS["text"]
    for child in elem:
        tag = _local_name(child.tag)
        if tag == "s":
            parts.append(" " * int(child.get(f"{{{text_ns}}}c") or "1"))
        elif tag == "tab":
            parts.append("\t")
        elif tag == "line-break":
            parts.append("\n")
        else:
            parts.append(_odt_node_text(child))
        if child.tail:
            parts.append(child.tail)
    return "".join(parts)


def read_odt(path):
    with zipfile.ZipFile(path, "r") as zf:
        tree = ET.parse(zf.open("content.xml"))
    root = tree.getroot()
    ns = {"text": ODT_NS["text"], "office": ODT_NS["office"]}
    body = root.find("office:body", ns)
    if body is None:
        return paragraphs
    text_elem = body.find("office:text", ns)
    paragraphs = []
    if text_elem is None:
        return paragraphs
    for child in text_elem:
        tag = _local_name(child.tag)
        style_attr = child.get(f"{{{ODT_NS['text']}}}style-name") or ""
        runs = []
        text = _odt_node_text(child)
        fmt = {"bold": False, "italic": False, "underline": False, "strike": False}
        if "Bold" in style_attr:
            fmt["bold"] = True
        if "Italic" in style_attr:
            fmt["italic"] = True
        if "Underline" in style_attr:
            fmt["underline"] = True
        if "Strike" in style_attr:
            fmt["strike"] = True
        # Also inspect nested spans for mixed formatting.
        nested_runs = []
        for span in child.iter(f"{{{ODT_NS['text']}}}span"):
            sname = span.get(f"{{{ODT_NS['text']}}}style-name") or ""
            sfmt = {
                "bold": "Bold" in sname,
                "italic": "Italic" in sname,
                "underline": "Underline" in sname,
                "strike": "Strike" in sname,
            }
            stext = _odt_node_text(span)
            if stext:
                nested_runs.append({"text": stext, **sfmt})
        if not nested_runs:
            nested_runs = [{"text": text, **fmt}]
        if tag == "h":
            level = child.get(f"{{{ODT_NS['text']}}}outline-level") or "1"
            paragraphs.append({"style": f"Heading{level}", "runs": nested_runs})
        elif tag == "p":
            paragraphs.append({"style": "Normal", "runs": nested_runs})
    return paragraphs


def odt_to_html(infile, outfile):
    paragraphs = read_odt(infile)
    Path(outfile).write_text(paragraphs_to_html(paragraphs), encoding="utf-8")


# ---------------------------------------------------------------------------
# XLSX
# ---------------------------------------------------------------------------

def _col_name(idx):
    name = ""
    while idx >= 0:
        name = chr(ord("A") + (idx % 26)) + name
        idx = idx // 26 - 1
    return name


def _xlsx_content_types():
    return """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
</Types>"""


def csv_to_xlsx(infile, outfile):
    rows = []
    with open(infile, "r", newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        for row in reader:
            rows.append(row)
    if not rows:
        rows = [[]]

    shared = []
    shared_index = {}

    def cell_xml(row, col, value):
        if value.startswith("="):
            formula = xml_escape(value[1:])
            return f'<c r="{_col_name(col)}{row}"><f>{formula}</f><v/></c>'
        if value == "":
            return f'<c r="{_col_name(col)}{row}"/>'
        try:
            num = float(value)
            if "." not in value and "e" not in value.lower():
                num = int(value)
            return f'<c r="{_col_name(col)}{row}"><v>{num}</v></c>'
        except ValueError:
            pass
        if value not in shared_index:
            shared_index[value] = len(shared)
            shared.append(value)
        return f'<c r="{_col_name(col)}{row}" t="s"><v>{shared_index[value]}</v></c>'

    row_xmls = []
    for r_idx, row in enumerate(rows, start=1):
        cells = ""
        for c_idx, val in enumerate(row):
            cells += cell_xml(r_idx, c_idx, val)
        row_xmls.append(f'<row r="{r_idx}">{cells}</row>')

    max_col = max(len(r) for r in rows) if rows else 1
    max_row = len(rows)
    dim = f"A1:{_col_name(max_col - 1)}{max_row}"

    sheet_xml = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <dimension ref="{dim}"/>
  <sheetData>
    {''.join(row_xmls)}
  </sheetData>
</worksheet>"""

    ss_items = "".join(f"<si><t>{xml_escape(s)}</t></si>" for s in shared)
    shared_strings = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="{len(shared)}" uniqueCount="{len(shared)}">
  {ss_items}
</sst>"""

    workbook_xml = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Sheet1" sheetId="1" r:id="rId1"/>
  </sheets>
</workbook>"""

    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
</Relationships>"""

    root_rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>"""

    with zipfile.ZipFile(outfile, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", _xlsx_content_types())
        zf.writestr("_rels/.rels", root_rels)
        zf.writestr("xl/workbook.xml", workbook_xml)
        zf.writestr("xl/_rels/workbook.xml.rels", rels)
        zf.writestr("xl/worksheets/sheet1.xml", sheet_xml)
        zf.writestr("xl/sharedStrings.xml", shared_strings)


# ---------------------------------------------------------------------------
# PPTX
# ---------------------------------------------------------------------------

def _pptx_content_types(slide_count):
    overrides = [f'<Override PartName="/ppt/slides/slide{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>' for i in range(1, slide_count + 1)]
    return f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
  {''.join(overrides)}
</Types>"""


def _pptx_slide_xml(title, body, shape_id_start=2):
    ns_decl = " ".join(f'xmlns:{k}="{v}"' for k, v in PPTX_NS.items())
    title_text = xml_escape(title)
    body_paras = []
    for line in body.split("\n"):
        body_paras.append(f"<a:p><a:r><a:rPr lang=\"en-US\"/><a:t>{xml_escape(line)}</a:t></a:r></a:p>")
    if not body_paras:
        body_paras = ["<a:p/>"]

    sid_title = shape_id_start
    sid_body = shape_id_start + 1
    return f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sld {ns_decl}>
  <p:cSld>
    <p:bg>
      <p:bgRef idx="1001">
        <a:schemeClr val="bg1"/>
      </p:bgRef>
    </p:bg>
    <p:spTree>
      <p:nvGrpSpPr>
        <p:cNvPr id="1" name=""/>
        <p:cNvGrpSpPr/>
        <p:nvPr/>
      </p:nvGrpSpPr>
      <p:grpSpPr>
        <a:xfrm>
          <a:off x="0" y="0"/>
          <a:ext cx="0" cy="0"/>
          <a:chOff x="0" y="0"/>
          <a:chExt cx="0" cy="0"/>
        </a:xfrm>
      </p:grpSpPr>
      <p:sp>
        <p:nvSpPr>
          <p:cNvPr id="{sid_title}" name="Title 1"/>
          <p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr>
          <p:nvPr><p:ph type="title"/></p:nvPr>
        </p:nvSpPr>
        <p:spPr>
          <a:xfrm><a:off x="457200" y="274638"/><a:ext cx="8229600" cy="1143000"/></a:xfrm>
          <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
        </p:spPr>
        <p:txBody>
          <a:bodyPr/><a:lstStyle/>
          <a:p><a:r><a:rPr lang="en-US"/><a:t>{title_text}</a:t></a:r></a:p>
        </p:txBody>
      </p:sp>
      <p:sp>
        <p:nvSpPr>
          <p:cNvPr id="{sid_body}" name="Content Placeholder 2"/>
          <p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr>
          <p:nvPr><p:ph type="body" idx="1"/></p:nvPr>
        </p:nvSpPr>
        <p:spPr>
          <a:xfrm><a:off x="457200" y="1524000"/><a:ext cx="8229600" cy="4114800"/></a:xfrm>
          <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
        </p:spPr>
        <p:txBody>
          <a:bodyPr/><a:lstStyle/>
          {''.join(body_paras)}
        </p:txBody>
      </p:sp>
    </p:spTree>
  </p:cSld>
  <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
</p:sld>"""


def json_to_pptx(infile, outfile):
    data = json.loads(Path(infile).read_text(encoding="utf-8"))
    slides = data.get("slides", [])
    if not slides:
        slides = [{"title": "", "body": ""}]

    slide_rels = []
    sld_id_entries = []
    slide_xmls = []
    for i, slide in enumerate(slides, start=1):
        title = str(slide.get("title", ""))
        body = str(slide.get("body", ""))
        slide_xmls.append((f"ppt/slides/slide{i}.xml", _pptx_slide_xml(title, body)))
        slide_rels.append(f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide{i}.xml"/>')
        sld_id_entries.append(f'<p:sldId id="{255 + i}" r:id="rId{i}"/>')

    presentation_xml = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <p:sldIdLst>
    {''.join(sld_id_entries)}
  </p:sldIdLst>
  <p:sldSz cx="9144000" cy="5143500" type="screen16x9"/>
  <p:notesSz cx="6858000" cy="9144000"/>
</p:presentation>"""

    pres_rels = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  {''.join(slide_rels)}
</Relationships>"""

    root_rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
</Relationships>"""

    with zipfile.ZipFile(outfile, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", _pptx_content_types(len(slides)))
        zf.writestr("_rels/.rels", root_rels)
        zf.writestr("ppt/presentation.xml", presentation_xml)
        zf.writestr("ppt/_rels/presentation.xml.rels", pres_rels)
        for arcname, xml in slide_xmls:
            zf.writestr(arcname, xml)


# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------

def convert_docx(infile, outfile):
    if Path(outfile).suffix.lower() == ".html":
        docx_to_html(infile, outfile)
    else:
        html_text = Path(infile).read_text(encoding="utf-8")
        write_docx(parse_html(html_text), outfile)


def convert_odt(infile, outfile):
    if Path(outfile).suffix.lower() == ".html":
        odt_to_html(infile, outfile)
    else:
        html_text = Path(infile).read_text(encoding="utf-8")
        write_odt(parse_html(html_text), outfile)


def main():
    if len(sys.argv) != 4:
        print("usage: office_convert.py <docx|odt|xlsx|pptx> <in> <out>", file=sys.stderr)
        sys.exit(1)
    command, infile, outfile = sys.argv[1:]
    try:
        if command == "docx":
            convert_docx(infile, outfile)
        elif command == "odt":
            convert_odt(infile, outfile)
        elif command == "xlsx":
            csv_to_xlsx(infile, outfile)
        elif command == "pptx":
            json_to_pptx(infile, outfile)
        else:
            print(f"office_convert: unknown command {command}", file=sys.stderr)
            sys.exit(1)
    except Exception as exc:  # noqa: BLE001
        print(f"office_convert: {exc}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
