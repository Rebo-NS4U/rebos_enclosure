"""Tests for the minimal office format converter."""

import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "system/apps/shell/scripts/office_convert.py"


class OfficeConvertTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="office-convert-")
        self.base = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def run_cmd(self, *args):
        result = subprocess.run(
            [sys.executable, str(SCRIPT), *args],
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result

    def test_html_docx_round_trip(self):
        html_in = self.base / "in.html"
        docx = self.base / "out.docx"
        html_out = self.base / "out.html"
        html_in.write_text(
            "<h1>Report</h1><p>This is <b>bold</b> and <i>italic</i>.</p>\n",
            encoding="utf-8",
        )

        self.run_cmd("docx", str(html_in), str(docx))
        self.assertTrue(zipfile.is_zipfile(docx))
        with zipfile.ZipFile(docx, "r") as zf:
            names = set(zf.namelist())
            self.assertIn("[Content_Types].xml", names)
            self.assertIn("word/document.xml", names)

        self.run_cmd("docx", str(docx), str(html_out))
        text = html_out.read_text(encoding="utf-8")
        self.assertIn("Report", text)
        self.assertIn("bold", text)
        self.assertIn("italic", text)
        self.assertIn("<h1>", text)
        self.assertIn("<b>", text)
        self.assertIn("<i>", text)

    def test_csv_xlsx(self):
        csv_in = self.base / "in.csv"
        xlsx = self.base / "out.xlsx"
        csv_in.write_text("Name,Value\nAlpha,1\nBeta,2.5\n", encoding="utf-8")

        self.run_cmd("xlsx", str(csv_in), str(xlsx))
        self.assertTrue(zipfile.is_zipfile(xlsx))
        with zipfile.ZipFile(xlsx, "r") as zf:
            names = set(zf.namelist())
            self.assertIn("[Content_Types].xml", names)
            self.assertIn("xl/worksheets/sheet1.xml", names)
            sheet = ET.fromstring(zf.read("xl/worksheets/sheet1.xml"))
            cells = [c.get("r") for c in sheet.iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}c")]
            self.assertIn("A1", cells)

    def test_json_pptx(self):
        json_in = self.base / "in.json"
        pptx = self.base / "out.pptx"
        json_in.write_text(
            '{"slides":[{"title":"Hello","body":"First slide body"},{"title":"Two","body":"Second"}]}',
            encoding="utf-8",
        )

        self.run_cmd("pptx", str(json_in), str(pptx))
        self.assertTrue(zipfile.is_zipfile(pptx))
        with zipfile.ZipFile(pptx, "r") as zf:
            names = set(zf.namelist())
            self.assertIn("[Content_Types].xml", names)
            self.assertIn("ppt/slides/slide1.xml", names)
            slide = ET.fromstring(zf.read("ppt/slides/slide1.xml"))
            ns = {"a": "http://schemas.openxmlformats.org/drawingml/2006/main"}
            texts = [t.text for t in slide.findall(".//a:t", ns) if t.text]
            self.assertIn("Hello", texts)
            self.assertIn("First slide body", texts)

    def test_odt_forward_and_reverse(self):
        html_in = self.base / "in.html"
        odt = self.base / "out.odt"
        html_out = self.base / "out.html"
        html_in.write_text(
            "<h1>Notes</h1><p>Mix <b>bold</b> and <i>italic</i>.</p>\n",
            encoding="utf-8",
        )

        self.run_cmd("odt", str(html_in), str(odt))
        self.assertTrue(zipfile.is_zipfile(odt))
        with zipfile.ZipFile(odt, "r") as zf:
            names = zf.namelist()
            self.assertEqual(names[0], "mimetype")
            info = zf.getinfo("mimetype")
            self.assertEqual(info.compress_type, zipfile.ZIP_STORED)
            self.assertIn("META-INF/manifest.xml", names)
            self.assertIn("content.xml", names)

        self.run_cmd("odt", str(odt), str(html_out))
        text = html_out.read_text(encoding="utf-8")
        self.assertIn("Notes", text)
        self.assertIn("bold", text)
        self.assertIn("italic", text)
        self.assertIn("<h1>", text)
        self.assertIn("<b>", text)
        self.assertIn("<i>", text)

    def test_invalid_command(self):
        result = subprocess.run(
            [sys.executable, str(SCRIPT), "foo", "a", "b"],
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
