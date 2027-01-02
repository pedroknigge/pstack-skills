#!/usr/bin/env python3
"""Static checks for the pstack-skills GitHub Pages site."""

from __future__ import annotations

import json
import re
import struct
import unittest
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "site"
CANONICAL = "https://pedroknigge.github.io/pstack-skills/"
INSTALL = "npx skills add pedroknigge/pstack-skills -g -y"
VERSION = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
VERSION_DATE = "2026-12-19"


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError(f"{path} is not a PNG")
    width, height = struct.unpack(">II", data[16:24])
    return width, height


class PageParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.ids: list[str] = []
        self.links: list[tuple[str, str]] = []
        self.metas: list[dict[str, str]] = []
        self.link_tags: list[dict[str, str]] = []
        self.json_ld: list[str] = []
        self.h1 = 0
        self.headings: list[str] = []
        self.tags: set[str] = set()
        self.images: list[dict[str, str]] = []
        self._in_script_ld = False
        self._script_chunks: list[str] = []
        self._in_title = False
        self.title = ""
        self.faq: list[tuple[str, str]] = []
        self._in_faq = False
        self._in_summary = False
        self._in_answer = False
        self._summary = ""
        self._answer = ""
        self._details_depth = 0
        self.html_lang = ""
        self.scripts: list[dict[str, str]] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        ad = {k: (v or "") for k, v in attrs}
        self.tags.add(tag)
        if tag == "html":
            self.html_lang = ad.get("lang", "")
        if tag == "title":
            self._in_title = True
        if tag == "h1":
            self.h1 += 1
        if tag in {"h1", "h2", "h3", "h4", "h5", "h6"}:
            self.headings.append(tag)
        if "id" in ad:
            self.ids.append(ad["id"])
        if tag == "meta":
            self.metas.append(ad)
        if tag == "link":
            self.link_tags.append(ad)
        if tag == "img":
            self.images.append(ad)
        if tag == "script":
            self.scripts.append(ad)
            if ad.get("type") == "application/ld+json":
                self._in_script_ld = True
                self._script_chunks = []
        if tag == "section" and ad.get("id") == "faq":
            self._in_faq = True
        if self._in_faq and tag == "details":
            self._details_depth += 1
            self._summary = ""
            self._answer = ""
        if self._in_faq and tag == "summary":
            self._in_summary = True
        if self._in_faq and tag == "p" and self._details_depth:
            self._in_answer = True
        for key in ("href", "src"):
            if key in ad:
                self.links.append((tag, ad[key]))

    def handle_endtag(self, tag: str) -> None:
        if tag == "script" and self._in_script_ld:
            self.json_ld.append("".join(self._script_chunks))
            self._in_script_ld = False
        if tag == "summary":
            self._in_summary = False
        if tag == "p":
            self._in_answer = False
        if tag == "details" and self._details_depth:
            self.faq.append((self._summary.strip(), self._answer.strip()))
            self._details_depth -= 1
        if tag == "section" and self._in_faq:
            self._in_faq = False
        if tag == "title":
            self._in_title = False

    def handle_data(self, data: str) -> None:
        if self._in_script_ld:
            self._script_chunks.append(data)
        if self._in_title:
            self.title += data
        if self._in_summary:
            self._summary += data
        if self._in_answer:
            self._answer += data

    def handle_startendtag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self.handle_starttag(tag, attrs)
        self.handle_endtag(tag)


def meta_content(parser: PageParser, *, name: str | None = None, prop: str | None = None) -> str:
    for meta in parser.metas:
        if name and meta.get("name") == name:
            return meta.get("content", "")
        if prop and meta.get("property") == prop:
            return meta.get("content", "")
    return ""


class SiteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.html = (SITE / "index.html").read_text(encoding="utf-8")
        cls.parser = PageParser()
        cls.parser.feed(cls.html)
        cls.llms = (SITE / "llms.txt").read_text(encoding="utf-8")
        cls.llms_full = (SITE / "llms-full.txt").read_text(encoding="utf-8")
        cls.readme = (ROOT / "README.md").read_text(encoding="utf-8")

    def test_required_files_exist(self) -> None:
        for rel in (
            "index.html",
            "assets/styles.css",
            "assets/favicon.svg",
            "assets/og.png",
            "assets/main.js",
            "sitemap.xml",
            "robots.txt",
            "llms.txt",
            "llms-full.txt",
        ):
            self.assertTrue((SITE / rel).is_file(), rel)

    def test_head_metadata(self) -> None:
        self.assertEqual(self.parser.html_lang, "en")
        self.assertIn('<meta charset="utf-8">', self.html)
        self.assertEqual(meta_content(self.parser, name="viewport"), "width=device-width, initial-scale=1")
        self.assertEqual(
            self.parser.title.strip(),
            "pstack-skills — Installable port of Cursor pstack Agent Skills",
        )
        desc = meta_content(self.parser, name="description")
        self.assertGreaterEqual(len(desc), 120)
        self.assertLessEqual(len(desc), 160)
        self.assertEqual(meta_content(self.parser, name="robots"), "index, follow, max-image-preview:large")
        canonical = [tag.get("href") for tag in self.parser.link_tags if tag.get("rel") == "canonical"]
        self.assertEqual(canonical, [CANONICAL])
        icons = [tag for tag in self.parser.link_tags if tag.get("rel") == "icon"]
        self.assertTrue(icons)
        self.assertEqual(icons[0].get("href"), "assets/favicon.svg")
        alts = [tag for tag in self.parser.link_tags if tag.get("rel") == "alternate"]
        self.assertTrue(any(tag.get("href") == "llms.txt" for tag in alts))
        self.assertEqual(meta_content(self.parser, prop="og:type"), "website")
        self.assertEqual(meta_content(self.parser, prop="og:url"), CANONICAL)
        self.assertEqual(
            meta_content(self.parser, prop="og:image"),
            CANONICAL + "assets/og.png",
        )
        self.assertEqual(meta_content(self.parser, prop="og:image:width"), "1200")
        self.assertEqual(meta_content(self.parser, prop="og:image:height"), "630")
        self.assertTrue(meta_content(self.parser, prop="og:image:alt"))
        self.assertEqual(meta_content(self.parser, name="twitter:card"), "summary_large_image")
        self.assertEqual(meta_content(self.parser, name="twitter:image"), CANONICAL + "assets/og.png")
        self.assertTrue(meta_content(self.parser, name="twitter:image:alt"))

    def test_json_ld_parses_and_faq_matches(self) -> None:
        self.assertTrue(self.parser.json_ld)
        graph = None
        types: set[str] = set()
        faq_entities = []
        software_version = None
        for block in self.parser.json_ld:
            data = json.loads(block)
            nodes = data.get("@graph", [data])
            for node in nodes:
                node_type = node.get("@type")
                if isinstance(node_type, list):
                    types.update(node_type)
                elif isinstance(node_type, str):
                    types.add(node_type)
                if node_type == "FAQPage" or (isinstance(node_type, list) and "FAQPage" in node_type):
                    faq_entities = node.get("mainEntity", [])
                if node.get("softwareVersion"):
                    software_version = node.get("softwareVersion")
            graph = data
        self.assertIsNotNone(graph)
        self.assertIn("SoftwareApplication", types)
        self.assertIn("SoftwareSourceCode", types)
        self.assertIn("FAQPage", types)
        self.assertEqual(software_version, VERSION)
        visible = [(q, a) for q, a in self.parser.faq]
        marked = [
            (item["name"], item["acceptedAnswer"]["text"])
            for item in faq_entities
        ]
        self.assertEqual(visible, marked)
        self.assertGreaterEqual(len(visible), 5)
        self.assertLessEqual(len(visible), 8)

    def test_semantics_and_relative_paths(self) -> None:
        self.assertEqual(self.parser.h1, 1)
        for required in ("header", "nav", "main", "footer"):
            self.assertIn(required, self.parser.tags)
        self.assertIn("Skip to content", self.html)
        self.assertEqual(len(self.parser.ids), len(set(self.parser.ids)))
        ranks = [int(tag[1]) for tag in self.parser.headings]
        for prev, current in zip(ranks, ranks[1:]):
            self.assertLessEqual(current, prev + 1)
        for _tag, link in self.parser.links:
            self.assertFalse(link.startswith("/"), f"root-relative path {link}")
        self.assertNotIn('href="/', self.html)
        self.assertNotIn('src="/', self.html)
        deferred = [s for s in self.parser.scripts if s.get("src") == "assets/main.js"]
        self.assertTrue(deferred)
        self.assertIn("defer", deferred[0])

    def test_local_links_assets_and_fragments(self) -> None:
        for _tag, link in self.parser.links:
            if link.startswith(("https://", "http://", "mailto:")):
                parsed = urlparse(link)
                if parsed.fragment and parsed.path in {"", "/", "/pstack-skills", "/pstack-skills/"}:
                    self.assertIn(parsed.fragment, self.parser.ids, link)
                continue
            if link.startswith("#"):
                self.assertIn(link[1:], self.parser.ids, link)
                continue
            target = (SITE / unquote(link.split("#", 1)[0].split("?", 1)[0])).resolve()
            self.assertTrue(str(target).startswith(str(SITE.resolve())))
            self.assertTrue(target.exists(), link)
            if "#" in link:
                frag = link.split("#", 1)[1]
                if target.name == "index.html" or target == SITE.resolve() or link.split("#", 1)[0] in {"./", ""}:
                    self.assertIn(frag, self.parser.ids, link)

    def test_sitemap_robots_and_llms(self) -> None:
        tree = ET.parse(SITE / "sitemap.xml")
        ns = {"sm": "http://www.sitemaps.org/schemas/sitemap/0.9"}
        locs = [el.text for el in tree.findall("sm:url/sm:loc", ns)]
        self.assertEqual(locs, [CANONICAL])
        lastmods = [el.text for el in tree.findall("sm:url/sm:lastmod", ns)]
        self.assertEqual(lastmods, ["2027-01-02"])
        self.assertTrue((SITE / "index.html").is_file())
        robots = (SITE / "robots.txt").read_text(encoding="utf-8")
        self.assertIn("Sitemap: https://pedroknigge.github.io/pstack-skills/sitemap.xml", robots)
        self.assertNotRegex(robots, r"(?im)^Disallow:\s*/\s*$")
        self.assertIn("Allow: /", robots)
        lines = self.llms.splitlines()
        self.assertTrue(lines[0].startswith("# "))
        rest = [line for line in lines[1:] if line.strip()]
        self.assertTrue(rest[0].startswith("> "))
        self.assertIn("not an official poteto or Cursor release", self.llms)
        self.assertIn("not an official poteto or Cursor release", self.llms_full)
        self.assertIn("not an official poteto or Cursor release", self.html)

    def test_og_image_and_payload_budget(self) -> None:
        og = SITE / "assets" / "og.png"
        self.assertEqual(png_size(og), (1200, 630))
        self.assertLess(og.stat().st_size, 300 * 1024)
        total = (
            (SITE / "index.html").stat().st_size
            + (SITE / "assets" / "styles.css").stat().st_size
            + (SITE / "assets" / "main.js").stat().st_size
        )
        self.assertLess(total, 300 * 1024)

    def test_versions_install_and_facts(self) -> None:
        self.assertEqual(VERSION, "0.0.6")
        for name, text in (
            ("index.html", self.html),
            ("llms.txt", self.llms),
            ("llms-full.txt", self.llms_full),
        ):
            self.assertIn(VERSION, text, name)
            self.assertIn(VERSION_DATE, text, name)
            self.assertIn(INSTALL, text, name)
        self.assertIn(f'"softwareVersion": "{VERSION}"', self.html)
        self.assertIn(INSTALL, self.readme)
        skill_count = len(list((ROOT / "skills").glob("*/SKILL.md")))
        leaf_count = len(list((ROOT / "skills").glob("ps-*/SKILL.md")))
        self.assertEqual(skill_count, 61)
        self.assertEqual(leaf_count, 60)
        self.assertIn("61 skills", self.html)
        self.assertIn("60", self.html)
        self.assertIn("https://pedroknigge.github.io/pstack-skills/", self.readme)

    def test_images_have_alt_and_dimensions_when_present(self) -> None:
        for image in self.parser.images:
            self.assertTrue(image.get("alt"), image)
            self.assertTrue(image.get("width"), image)
            self.assertTrue(image.get("height"), image)


if __name__ == "__main__":
    unittest.main()
