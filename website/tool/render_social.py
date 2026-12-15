"""Regenerate the checked-in logo and social cards (optional; requires Pillow)."""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

root = Path(__file__).resolve().parents[1]
# Design system B: the bundled Onest variable font, ink on paper, one accent fill.
PAPER, SURFACE, INK, MUTED, SECOND, ACCENT = "#ffffff", "#f3f3f4", "#0f0f10", "#6b6b70", "#8e8e93", "#ff6a3d"


def onest(size: int, weight: int) -> ImageFont.FreeTypeFont:
    font = ImageFont.truetype(root / "src/onest.ttf", size)
    font.set_variation_by_axes([weight])
    return font


messages = {
    "en": ("The cats of Tashkent.", "On one map.", "CATS · LOST PETS · COMMUNITY"),
    "ru": ("Коты Ташкента.", "На одной карте.", "КОШКИ · ПОТЕРЯВШИЕСЯ ПИТОМЦЫ · СООБЩЕСТВО"),
    "uz": ("Toshkent mushuklari.", "Bitta xaritada.", "MUSHUKLAR · YO\u02bbQOLGAN HAYVONLAR · HAMJAMIYAT"),
}
icon = Image.open(root.parent / "frontend/assets/app_icon.png").convert("RGBA")
icon.resize((192, 192), Image.Resampling.LANCZOS).save(root / "src/logo.png", optimize=True)
icon.thumbnail((250, 250), Image.Resampling.LANCZOS)
mask = Image.new("L", icon.size, 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, icon.width - 1, icon.height - 1), radius=40, fill=255)
for lang, (first, second, caption) in messages.items():
    canvas = Image.new("RGB", (1200, 630), PAPER)
    draw = ImageDraw.Draw(canvas)
    brand = onest(44, 700)
    draw.text((80, 72), "Mushukistan", font=brand, fill=INK)
    draw.text((80 + draw.textlength("Mushukistan", font=brand), 72), ".", font=brand, fill=ACCENT)
    draw.rounded_rectangle((850, 150, 1120, 420), radius=48, fill=SURFACE)
    canvas.paste(icon, (860, 160), Image.composite(icon.getchannel("A"), mask, mask))
    size = 76
    while draw.textlength(first, font=onest(size, 700)) > 730:
        size -= 2
    draw.text((78, 232), first, font=onest(size, 700), fill=INK)
    draw.text((78, 232 + round(size * 1.08)), second, font=onest(size, 700), fill=SECOND)
    draw.text((80, 536), caption, font=onest(20, 600), fill=MUTED)
    canvas.save(root / f"src/social-{lang}.png", optimize=True)
