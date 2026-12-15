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
            for name, alt in content["screens"].items():
                self.assertNotRegex(alt, "concealed|скрыты|yashirilgan", name)
                # Every capture shows demo data and says so.
                self.assertRegex(alt, "demo|демонстрационн|namunaviy", name)

    def test_localized_captures_are_complete_without_javascript(self):
        # (section marker, capture, alt key, displayed in a device frame)
        placed = [('class="hero"', "map", "map", True), ('id="how"', "feed", "feed", True),
                  ('id="map"', "map", "map_detail", False), ('id="community"', "leaderboard", "leaderboard", True),
                  ('id="community"', "profile", "profile", True)]
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                parsed = Tags()
                parsed.feed(document)
                images = [p for p in parsed.all("img") if "app-" in p["src"]]
                self.assertEqual(len(images), 5)
                self.assertEqual(len(parsed.all("picture")), 5)
                self.assertEqual(document.count('<div class="phone phone-'), 4)
                self.assertEqual(set(content["screens"]), {alt for _s, _n, alt, _f in placed})
                for image, (section, name, alt, _framed) in zip(images, placed):
                    # Each page shows the app in the page's own language.
                    self.assertIn(f"app-{lang}-{name}-540", image["src"])
                    self.assertIn(f"app-{lang}-{name}-270", image["srcset"])
                    self.assertEqual(image["alt"], content["screens"][alt])
                    self.assertEqual((image["width"], image["height"]), ("540", "1106"))
                    self.assertEqual(image["decoding"], "async")
                    self.assertIn("270w", image["srcset"])
                    self.assertIn("540w", image["srcset"])
                    self.assertIn(image["src"], document[document.index(section):])
                # Only the hero capture is above the fold; the rest load lazily.
                self.assertEqual([image["loading"] for image in images], ["eager"] + ["lazy"] * 4)
                self.assertEqual(images[0]["fetchpriority"], "high")
                for source in parsed.all("source"):
                    self.assertEqual(source["type"], "image/webp")
                    for variant in source["srcset"].split(", "):
                        self.assertTrue((OUT / variant.split()[0].lstrip("/")).is_file())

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
