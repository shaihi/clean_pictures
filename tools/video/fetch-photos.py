"""Downloads the CC0 photos of photos.json and makes the bad copies that the videos need.

    fetch-photos.py <folder>
"""
import json
import sys
import time
import urllib.request
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

LONGEST = 1200
AGENT = {"User-Agent": "demo-photo-fetcher/1.0"}


def download(url: str) -> bytes:
    for attempt in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60) as answer:
                return answer.read()
        except OSError as error:
            if attempt == 3:
                raise SystemExit(f"{url}: {error}")
            time.sleep(4 * (attempt + 1))
    raise AssertionError


def fetch(folder: Path) -> None:
    for photo in json.loads((Path(__file__).parent / "photos.json").read_text()):
        target = folder / f"{photo['name']}.jpg"
        if target.exists():
            continue
        picture = Image.open(BytesIO(download(photo["file"]))).convert("RGB")
        picture.thumbnail((LONGEST, LONGEST), Image.Resampling.LANCZOS)
        picture.save(target, quality=88)
        time.sleep(0.5)


def smear(picture: Image.Image, distance: int, copies: int = 24) -> Image.Image:
    """Blurs along a diagonal, as when the camera moves."""
    result = picture
    for step in range(1, copies):
        shift = distance * step // copies
        moved = picture.transform(picture.size, Image.Transform.AFFINE, (1, 0, shift, 0, 1, shift // 3))
        result = Image.blend(result, moved, 1 / (step + 1))
    inset = distance
    return result.crop((0, 0, picture.width - inset, picture.height - inset // 3))


def spoil(folder: Path) -> None:
    def load(name: str) -> Image.Image:
        return Image.open(folder / f"{name}.jpg").convert("RGB")

    dog = load("dog")
    width, height = dog.size
    copies = {
        "dog-cropped": dog.crop((int(width * .33), int(height * .22), width, int(height * .89))),
        "dog-dark": ImageEnhance.Brightness(dog).enhance(.34),
        "dog-moved": smear(dog, 90),
        "blurry-1": smear(load("castle"), 150),
        "blurry-2": load("kitten-2").filter(ImageFilter.GaussianBlur(17)),
        "blurry-3": smear(load("horse-1"), 130),
        "floor": smear(ImageEnhance.Color(load("bridge-2").crop((180, 700, 640, 1100))).enhance(.5), 60),
        "pocket": ImageEnhance.Brightness(load("rose").crop((0, 0, 300, 220)).resize((1200, 880)).filter(ImageFilter.GaussianBlur(40))).enhance(.45),
    }
    for name, picture in copies.items():
        picture.save(folder / f"{name}.jpg", quality=88)


def font(size: int, name: str = "Helvetica.ttc") -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(f"/System/Library/Fonts/{name}", size)


def draw_papers(folder: Path) -> None:
    """A receipt and a screenshot of a chat, both invented."""
    table = Image.open(folder / "coffee-2.jpg").convert("RGB").resize((1000, 1000)).filter(ImageFilter.GaussianBlur(30))
    paper = Image.new("RGB", (470, 860), "#f6f3ea")
    pen = ImageDraw.Draw(paper)
    pen.text((235, 60), "CORNER SHOP", font=font(40, "Menlo.ttc"), fill="#333", anchor="mm")
    lines = [("Milk", "1.89"), ("Bread", "2.40"), ("Batteries AA", "6.99"), ("Bananas", "1.15"), ("Light bulb", "4.50"), ("Gum", "0.99")]
    for row, (name, price) in enumerate(lines):
        pen.text((40, 150 + row * 62), name, font=font(28, "Menlo.ttc"), fill="#444")
        pen.text((430, 150 + row * 62), price, font=font(28, "Menlo.ttc"), fill="#444", anchor="ra")
    pen.line((40, 540, 430, 540), fill="#777", width=3)
    pen.text((40, 565), "TOTAL", font=font(38, "Menlo.ttc"), fill="#222")
    pen.text((430, 565), "17.92", font=font(38, "Menlo.ttc"), fill="#222", anchor="ra")
    for bar in range(60):
        pen.rectangle((50 + bar * 6, 680, 50 + bar * 6 + (2 if bar * 7 % 5 else 4), 780), fill="#222")
    turned = paper.convert("RGBA").rotate(7, expand=True, resample=Image.Resampling.BICUBIC)
    table.paste(turned, ((1000 - turned.width) // 2, (1000 - turned.height) // 2), turned)
    table.save(folder / "receipt.jpg", quality=88)

    phone = Image.new("RGB", (620, 1100), "#ffffff")
    pen = ImageDraw.Draw(phone)
    pen.text((40, 28), "9:41", font=font(28), fill="#000")
    pen.text((310, 100), "Plumber", font=font(32), fill="#000", anchor="mm")
    pen.line((0, 140, 620, 140), fill="#ddd", width=2)
    talk = [(0, "Tuesday at 10?"), (1, "Works for me"), (0, "Door code?"), (1, "I will be home"), (0, "Ok"), (1, "Thanks!"), (0, "On my way")]
    for row, (mine, text) in enumerate(talk):
        wide = int(pen.textlength(text, font=font(32))) + 56
        left, top = (590 - wide if mine else 30), 180 + row * 118
        pen.rounded_rectangle((left, top, left + wide, top + 76), 36, fill="#0a84ff" if mine else "#e6e6ea")
        pen.text((left + 28, top + 38), text, font=font(32), fill="#fff" if mine else "#000", anchor="lm")
    phone.save(folder / "screenshot.jpg", quality=90)


if __name__ == "__main__":
    place = Path(sys.argv[1])
    place.mkdir(parents=True, exist_ok=True)
    fetch(place)
    spoil(place)
    draw_papers(place)
