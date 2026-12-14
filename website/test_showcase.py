"""Release regressions for authentic, private-by-default screenshot publication."""

import hashlib
import json
import unittest
from pathlib import Path

from PIL import Image

from build import CONTENT, OUT, ROOT, main
from test_site import Tags


class ShowcaseTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        main()

    def test_all_reviewed_derivatives_are_bounded_and_metadata_free(self):
        source = ROOT / "src/screenshots"
        review = json.loads((source / "publication.json").read_text())
        self.assertEqual(len(review["variants"]), 48)
        self.assertEqual({p.name for p in source.iterdir()}, set(review["variants"]) | {"publication.json"})
        for name, info in review["variants"].items():
            with self.subTest(name=name):
                file = source / name
                self.assertEqual(hashlib.sha256(file.read_bytes()).hexdigest(), info["sha256"])
                self.assertNotIn(info["sha256"], review["source_sha256"].values())
                self.assertLess(file.stat().st_size, 160_000)
                with Image.open(file) as image:
                    self.assertEqual(image.size, (info["width"], info["height"]))
                    self.assertEqual(image.width * 1106, image.height * 540)
                    self.assertFalse(image.getexif())
                    self.assertNotIn("icc_profile", image.info)
                    # The app navigation ends on a white surface, not Android's black bar.
                    self.assertGreater(sum(image.convert("RGB").getpixel((image.width // 2, image.height - 3))), 700)

    def test_published_captures_are_the_reviewed_demo_data_set(self):
        # Recipe 3 publishes captures of a local stack with demo accounts and
        # free-licence stock photographs, so it has no redaction covers. Captures with real
        # users or photographs need a new recipe (and covers) and a new review.
        review = json.loads((ROOT / "src/screenshots/publication.json").read_text())
        self.assertEqual(review["recipe_version"], 3)
        self.assertEqual(review["source_size"], [1170, 2397])
        self.assertIn("Demo accounts and free-licence stock cat photographs only",
                      review["publication_review"])
        self.assertEqual(set(review["source_sha256"]),
                         {f"{lang}/{name}" for lang in CONTENT
                          for name in ("map", "feed", "leaderboard", "profile")})
        for content in CONTENT.values():
            for name, _title, _caption, alt in content["screens"]:
                self.assertNotRegex(alt, "concealed|скрыты|yashirilgan", name)

    def test_localized_showcase_is_complete_without_javascript(self):
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                parsed = Tags()
                parsed.feed(document)
                # The strip follows the hero, then the three points, then the other sections.
                self.assertLess(document.index('class="hero"'), document.index('id="showcase"'))
                self.assertLess(document.index('id="showcase"'), document.index('id="how"'))
                self.assertLess(document.index('id="how"'), document.index('id="about"'))
                self.assertIn(content["showcase_title"], " ".join(parsed.text))
                self.assertNotIn('class="showcase-note"', document)
                images = [p for p in parsed.all("img") if "app-" in p["src"]]
                self.assertEqual(len(images), 4)
                self.assertEqual(len(parsed.all("picture")), 4)
                for image, (name, title, caption, alt) in zip(images, content["screens"]):
                    # Each page shows the app in the page's own language.
                    self.assertIn(f"app-{lang}-{name}-540", image["src"])
                    self.assertIn(f"app-{lang}-{name}-270", image["srcset"])
                    self.assertEqual(image["alt"], alt)
                    self.assertEqual((image["width"], image["height"]), ("540", "1106"))
                    self.assertEqual(image["loading"], "lazy")
                    self.assertEqual(image["decoding"], "async")
                    self.assertIn("270w", image["srcset"])
                    self.assertIn("540w", image["srcset"])
                    self.assertIn(title, " ".join(parsed.text))
                    self.assertIn(caption, " ".join(parsed.text))
                for source in parsed.all("source"):
                    self.assertEqual(source["type"], "image/webp")
                    for variant in source["srcset"].split(", "):
                        self.assertTrue((OUT / variant.split()[0].lstrip("/")).is_file())
                gallery = next(p for p in parsed.all("ol") if p.get("class") == "showcase-gallery")
                self.assertEqual(gallery["tabindex"], "0")
                self.assertEqual(gallery["aria-label"], content["showcase_label"])
                self.assertEqual(gallery["aria-describedby"], "showcase-hint")
                self.assertEqual(len([p for p in parsed.all("article") if p.get("class") == "feature"]), 6)

    def test_private_sources_cannot_enter_generated_site(self):
        review = json.loads((ROOT / "src/screenshots/publication.json").read_text())
        public = list(OUT.rglob("*"))
        images = [p for p in public if p.is_file() and p.name.startswith("app-")]
        self.assertEqual(len(images), 48)
        for file in public:
            self.assertNotIn("original", file.name)
            self.assertNotIn("private", file.name)
            self.assertNotEqual(file.name, "publication.json")
            if file.is_file():
                self.assertNotIn(hashlib.sha256(file.read_bytes()).hexdigest(), review["source_sha256"].values())


if __name__ == "__main__":
    unittest.main()
