"""Visuels de la fiche Play Store de XIM : icône, bannière et captures avec titre.

1. Refaire les captures brutes de l'app :
   SAMA_SCREENSHOTS=1 flutter test test/store_screenshots_test.dart --update-goldens
2. Puis, depuis apps/mobile :  python3 store/compose_store.py
   (Pillow requis : pip install pillow). Résultat dans store/playstore/.
Anglais : captures avec SAMA_LANG=en, puis  python3 store/compose_store.py en  → store/playstore/en/.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent  # apps/mobile
OUT = ROOT / "store" / "playstore"
LANG = sys.argv[1] if len(sys.argv) > 1 else "fr"
RAW = ROOT / "test" / "screenshots" / ("store_en" if LANG == "en" else "store")
if LANG == "en":
    OUT = OUT / "en"
LOGO = ROOT / "assets" / "brand" / "logo.png"
BOLD = str(ROOT / "assets" / "fonts" / "Roboto-Bold.ttf")
REGULAR = str(ROOT / "assets" / "fonts" / "Roboto-Regular.ttf")
BRAND = str(ROOT / "assets" / "fonts" / "LilitaOne-Regular.ttf")

TOP = (14, 154, 94)
BOTTOM = (4, 58, 39)
CREAM = (233, 240, 201)
WHITE = (255, 255, 255)

CAPTURES = [
    ("1_accueil", "Toute votre boutique", "dans la poche"),
    ("2_caisse", "Encaissez en", "quelques secondes"),
    ("3_variantes", "Tailles, couleurs,", "au mètre, au carton"),
    ("4_credit_client", "Suivez les crédits", "de vos clients"),
    ("5_stock", "Votre stock,", "toujours à jour"),
    ("6_rapports", "Vos chiffres du jour,", "clairs et simples"),
    ("7_boutique", "Votre boutique en ligne,", "à partager sur WhatsApp"),
    ("8_recu", "Des reçus envoyés", "par WhatsApp"),
]

CAPTURES_EN = [
    ("1_accueil", "Your whole shop", "in your pocket"),
    ("2_caisse", "Check out in", "a few seconds"),
    ("3_variantes", "Sizes, colours,", "by the metre, by the carton"),
    ("4_credit_client", "Keep track of", "customer credit"),
    ("5_stock", "Your stock,", "always up to date"),
    ("6_rapports", "Today's figures,", "clear and simple"),
    ("7_boutique", "Your online shop,", "to share on WhatsApp"),
    ("8_recu", "Receipts sent", "on WhatsApp"),
]
BANNER = {
    "fr": ("La caisse, le stock, les crédits", "et la boutique en ligne", "Sénégal · Côte d’Ivoire · Congo"),
    "en": ("Register, stock, customer credit", "and your online shop", "Senegal · Côte d’Ivoire · Congo"),
}


def gradient(size, top=TOP, bottom=BOTTOM):
    w, h = size
    col = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        col.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return col.resize((w, h))


def rounded_mask(size, radius):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius, fill=255)
    return m


def phone(screen, width, radius, bezel):
    """Téléphone noir arrondi autour d'une capture (largeur extérieure `width`)."""
    inner_w = width - 2 * bezel
    inner_h = round(screen.height * inner_w / screen.width)
    shot = screen.convert("RGB").resize((inner_w, inner_h), Image.LANCZOS)
    body = Image.new("RGBA", (width, inner_h + 2 * bezel), (18, 24, 21, 255))
    body.putalpha(rounded_mask(body.size, radius))
    body.paste(shot, (bezel, bezel), rounded_mask(shot.size, radius - bezel))
    return body


def shadow(img, offset=(0, 18), blur=30, alpha=110):
    s = Image.new("RGBA", (img.width + 4 * blur, img.height + 4 * blur), (0, 0, 0, 0))
    a = img.getchannel("A").point(lambda v: v * alpha // 255)
    s.paste((0, 0, 0, 255), (2 * blur + offset[0], 2 * blur + offset[1]), a)
    return s.filter(ImageFilter.GaussianBlur(blur)), 2 * blur


def centered(draw, text, y, font, fill, width):
    w = draw.textlength(text, font=font)
    draw.text(((width - w) / 2, y), text, font=font, fill=fill)


def capture(name, line1, line2):
    W, H = 1080, 1920
    img = gradient((W, H)).convert("RGBA")
    d = ImageDraw.Draw(img)
    size = 84
    font = ImageFont.truetype(BOLD, size)
    while max(d.textlength(line1, font=font), d.textlength(line2, font=font)) > W - 120:
        size -= 2
        font = ImageFont.truetype(BOLD, size)
    centered(d, line1, 125, font, WHITE, W)
    centered(d, line2, 225, font, CREAM, W)
    ph = phone(Image.open(RAW / f"{name}.png"), 880, 72, 12)
    sh, pad = shadow(ph)
    img.alpha_composite(sh, (100 - pad, 380 - pad))
    img.alpha_composite(ph, (100, 380))
    return img.convert("RGB")


def icon():
    """Icône 512 × 512 : logo XIM sur fond blanc (Google arrondit lui-même les coins)."""
    img = Image.new("RGBA", (512, 512), (255, 255, 255, 255))
    logo = Image.open(LOGO).convert("RGBA").resize((400, 400), Image.LANCZOS)
    img.alpha_composite(logo, (56, 60))
    return img.convert("RGB")


def banner():
    W, H = 1024, 500
    img = gradient((W, H)).convert("RGBA")
    d = ImageDraw.Draw(img)
    # Logo sur une tuile blanche, puis le nom XIM
    tile = Image.new("RGBA", (120, 120), (255, 255, 255, 255))
    tile.putalpha(rounded_mask(tile.size, 28))
    logo = Image.open(LOGO).convert("RGBA").resize((96, 96), Image.LANCZOS)
    tile.alpha_composite(logo, (12, 12))
    sh, pad = shadow(tile, offset=(0, 8), blur=14, alpha=90)
    img.alpha_composite(sh, (62 - pad, 70 - pad))
    img.alpha_composite(tile, (62, 70))
    d.text((206, 62), "XIM", font=ImageFont.truetype(BRAND, 118), fill=WHITE)
    f = ImageFont.truetype(BOLD, 40)
    l1, l2, l3 = BANNER[LANG]
    d.text((62, 232), l1, font=f, fill=WHITE)
    d.text((62, 288), l2, font=f, fill=CREAM)
    d.text((62, 368), l3, font=ImageFont.truetype(REGULAR, 26), fill=CREAM)
    ph = phone(Image.open(RAW / "2_caisse.png"), 320, 34, 7)
    sh, pad = shadow(ph, offset=(0, 10), blur=18)
    img.alpha_composite(sh, (680 - pad, 40 - pad))
    img.alpha_composite(ph, (680, 40))
    return img.convert("RGB")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    icon().save(OUT / "icone-512.png", optimize=True)
    banner().save(OUT / "banniere-1024x500.png", optimize=True)
    for i, (name, l1, l2) in enumerate(CAPTURES_EN if LANG == "en" else CAPTURES, 1):
        capture(name, l1, l2).save(OUT / f"capture-{i}.png", optimize=True)
    print("Visuels écrits dans", OUT)


if __name__ == "__main__":
    main()
