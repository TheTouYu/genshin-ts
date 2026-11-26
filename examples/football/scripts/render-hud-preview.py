"""Render exported real-Lua UI trees for offline visual review (not a game screenshot)."""
import argparse
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont


def rgba(value):
    value = int(value) & 0xFFFFFFFF
    return ((value >> 16) & 255, (value >> 8) & 255, value & 255, (value >> 24) & 255)


def render(path, out):
    data = json.loads(path.read_text(encoding="utf-8"))
    width, height = data["width"], data["height"]
    # Neutral pitch backdrop so the UI contrast can be judged without faking an in-game result.
    im = Image.new("RGBA", (width, height), (83, 111, 81, 255))
    d = ImageDraw.Draw(im)
    for i in range(8):
        x = int(width * i / 8)
        d.rectangle((x, 0, x + width / 16, height), fill=(89, 118, 86, 255))
    d.line((width / 2, 110, width / 2, height), fill=(164, 180, 146), width=2)
    r = height * 0.22
    d.ellipse((width/2-r, height/2-r, width/2+r, height/2+r), outline=(164, 180, 146), width=2)
    d.rectangle((width*.16, height*.17, width*.84, height*.87), outline=(164, 180, 146), width=2)
    font_path = "C:/Windows/Fonts/msyh.ttc"
    for item in data["controls"]:
        x = item["x"] + width/2
        y = height/2 - item["y"]
        w, h = item["w"], item["h"]
        if item["kind"] == "image":
            d.rectangle((round(x-w/2), round(y-h/2), round(x+w/2), round(y+h/2)), fill=rgba(item["color"]))
        elif item["text"]:
            font = ImageFont.truetype(font_path, max(1, round(item["fs"])))
            bbox = d.textbbox((0, 0), item["text"], font=font)
            tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
            tx = x-w/2 if item["align"] == "Left" else x-tw/2
            d.text((tx, y-th/2-bbox[1]), item["text"], font=font, fill=rgba(item["color"]))
    im.convert("RGB").save(out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("directory", type=Path)
    args = ap.parse_args()
    for source in sorted(args.directory.glob("hud-*.json")):
        dest = source.with_suffix(".png")
        render(source, dest)
        print(dest)
