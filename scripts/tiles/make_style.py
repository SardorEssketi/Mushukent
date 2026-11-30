"""Build a tileserver-gl style for one base style and one label set.

usage: python -I make_style.py <base-style-dir> <style-id> <label-set> <out-root> [hide-layer-id,...|-] [patch.json]
  label-set: ru     -> coalesce(name:ru, name)       (Cyrillic, app language ru)
             latin  -> coalesce(name:latin, name)    (Latin script, app languages uz/en)
Adding a set is one entry in LABELS; the output goes to <out-root>/<style-id>-<label-set>/.
"""
import json
import shutil
import sys
from pathlib import Path

LABELS = {
    "ru": ["coalesce", ["get", "name:ru"], ["get", "name"]],
    "latin": ["coalesce", ["get", "name:latin"], ["get", "name"]],
}
# Metropolis (Positron) has no Cyrillic glyphs: every label uses Noto Sans.
FONT_MAP = {
    "Metropolis Regular": "Noto Sans Regular",
    "Metropolis Light": "Noto Sans Regular",
    "Metropolis Medium Italic": "Noto Sans Italic",
    "Metropolis Light Italic": "Noto Sans Italic",
}


def is_name_field(value) -> bool:
    text = json.dumps(value)
    return "name:latin" in text or "name:nonlatin" in text or "{name" in text


def main() -> None:
    base, style_id, label_set, out_root = sys.argv[1:5]
    hidden = set(sys.argv[5].split(",")) if len(sys.argv) > 5 and sys.argv[5] != "-" else set()
    patches = json.loads(Path(sys.argv[6]).read_text(encoding="utf-8")) if len(sys.argv) > 6 else {}
    style = json.loads((Path(base) / "style.json").read_text(encoding="utf-8"))
    out = Path(out_root) / f"{style_id}-{label_set}"
    out.mkdir(parents=True, exist_ok=True)

    style["sources"] = {
        "openmaptiles": {"type": "vector", "url": "mbtiles://{tashkent}"}
    }
    style["glyphs"] = "{fontstack}/{range}.pbf"
    style["sprite"] = "{styleJsonFolder}/sprite"
    style["name"] = f"{style_id}-{label_set}"
    missing = hidden - {l["id"] for l in style["layers"]}
    if missing:
        sys.exit(f"unknown layers to hide: {sorted(missing)}")
    style["layers"] = [l for l in style["layers"] if l["id"] not in hidden]
    unknown = set(patches) - {l["id"] for l in style["layers"]}
    if unknown:
        sys.exit(f"unknown layers to patch: {sorted(unknown)}")
    for layer in style["layers"]:
        layer.update(patches.get(layer["id"], {}))
    changed = 0
    for layer in style["layers"]:
        layout = layer.get("layout", {})
        if "text-field" in layout and is_name_field(layout["text-field"]):
            layout["text-field"] = LABELS[label_set]
            changed += 1
        if "text-font" in layout:
            fonts = [FONT_MAP.get(f, f) for f in layout["text-font"]]
            layout["text-font"] = list(dict.fromkeys(fonts))
    (out / "style.json").write_text(json.dumps(style, ensure_ascii=False), encoding="utf-8")
    for sprite in Path(base).glob("sprite*"):
        shutil.copy(sprite, out / sprite.name)
    print(f"{out.name}: {changed} label layers -> {label_set}; hidden: {sorted(hidden) or 'none'}; patched: {sorted(patches) or 'none'}")


if __name__ == "__main__":
    main()
