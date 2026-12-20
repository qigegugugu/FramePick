#!/usr/bin/env python3
"""Generate the FramePick (帧择) app icon.

Concept "Obsidian Stack, bright": a bright slate-blue squircle with three fanned
matte photo frames. The front ivory frame holds a deep blue glass window with a
warm horizon glow and a small amber selection ring — pick the frame, no clip-art.
Run with a Python that has Pillow + numpy (DSH bundled python works).
"""
import math
import os
import subprocess

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Resources")
DOCS = os.path.join(ROOT, "docs")
W, S = 1024, 2048
SC = S / W


def P(x, y):
    return (x * SC, y * SC)


def layer():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def squircle(cx, cy, a, n=5.0, steps=2000):
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        ct, st = math.cos(t), math.sin(t)
        pts.append(P(cx + a * math.copysign(abs(ct) ** (2 / n), ct),
                     cy + a * math.copysign(abs(st) ** (2 / n), st)))
    return pts


def grad(c1, c2, angle=35, radial_center=None):
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    if radial_center is None:
        a = math.radians(angle)
        t = np.clip((xx * math.sin(a) + yy * math.cos(a)) / S, 0, 1)
    else:
        cx, cy = radial_center[0] * SC, radial_center[1] * SC
        t = np.clip(np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (900 * SC), 0, 1)
    arr = np.zeros((S, S, 4), np.uint8)
    for i in range(3):
        arr[..., i] = np.clip(c1[i] * (1 - t) + c2[i] * t, 0, 255).astype(np.uint8)
    arr[..., 3] = 255
    return Image.fromarray(arr, "RGBA")


def add_glow(icon, cx, cy, rx, ry, color, alpha, blur):
    g = layer()
    ImageDraw.Draw(g).ellipse([P(cx - rx, cy - ry), P(cx + rx, cy + ry)], fill=(*color, alpha))
    g = g.filter(ImageFilter.GaussianBlur(blur * SC))
    icon.alpha_composite(g)


def card(cx, cy, w, h, radius, angle, fill1, fill2, outline=None, outline_w=0, shadow_alpha=150):
    box = [cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2]
    lay = layer()
    sh = layer()
    ImageDraw.Draw(sh).rounded_rectangle([v * SC for v in box], radius=radius * SC, fill=(0, 0, 0, shadow_alpha))
    sh = sh.filter(ImageFilter.GaussianBlur(16 * SC))
    lay.alpha_composite(sh)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([v * SC for v in box], radius=radius * SC, fill=255)
    plate = grad(fill1, fill2, 35)
    tmp = layer()
    tmp.paste(plate, (0, int(11 * SC)), mask)
    if outline:
        ImageDraw.Draw(tmp).rounded_rectangle([v * SC for v in box], radius=radius * SC,
                                              outline=outline, width=int(outline_w * SC))
    lay.alpha_composite(tmp)
    return lay.rotate(angle, resample=Image.BICUBIC, center=P(cx, cy))


def main():
    os.makedirs(RES, exist_ok=True)
    os.makedirs(DOCS, exist_ok=True)

    # Brighter slate-blue base with two soft ambient lights.
    icon = grad((42, 54, 78), (15, 21, 32), 55)
    add_glow(icon, 300, 200, 620, 500, (135, 176, 232), 78, 175)
    add_glow(icon, 760, 820, 460, 380, (255, 184, 110), 34, 180)

    # Two slate photo frames fanned behind.
    icon.alpha_composite(card(510, 470, 540, 410, 58, 13,
                              (82, 99, 130), (40, 51, 72), (255, 255, 255, 58), 3))
    icon.alpha_composite(card(512, 492, 540, 410, 58, 4,
                              (108, 126, 158), (56, 70, 96), (255, 255, 255, 72), 3))

    # Front ivory frame.
    front = card(505, 522, 560, 430, 62, -5,
                 (255, 251, 240), (190, 191, 186), None, 0, shadow_alpha=175)
    lay = layer()
    cx, cy, w, h = 505, 522, 560, 430
    box = [cx - w / 2 + 28, cy - h / 2 + 28, cx + w / 2 - 28, cy + h / 2 - 28]
    # warm highlight rim on the outer ivory frame
    ImageDraw.Draw(lay).rounded_rectangle([v * SC for v in box], radius=38 * SC,
                                          outline=(255, 255, 255, 190), width=int(3 * SC))
    # deep blue glass window with a soft warm horizon inside
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([v * SC for v in box], radius=38 * SC, fill=255)
    glass = layer()
    gg = grad((46, 63, 90), (20, 28, 43), 50)
    glass.paste(gg, (0, 0), mask)
    hl = layer()
    hd = ImageDraw.Draw(hl)
    hd.ellipse([P(300, 390), P(600, 660)], fill=(255, 184, 100, 95))
    hl = hl.filter(ImageFilter.GaussianBlur(62 * SC))
    hl.putalpha(Image.composite(hl.getchannel("A"), Image.new("L", (S, S), 0), mask))
    glass.alpha_composite(hl)
    # subtle diagonal sheen on the glass
    shn = layer()
    sd = ImageDraw.Draw(shn)
    sd.polygon([P(box[0], box[1]), P(box[0] + 230, box[1]), P(box[0], box[1] + 300)], fill=(255, 255, 255, 26))
    shn.putalpha(Image.composite(shn.getchannel("A"), Image.new("L", (S, S), 0), mask))
    glass.alpha_composite(shn)
    ImageDraw.Draw(glass).rounded_rectangle([v * SC for v in box], radius=38 * SC,
                                            outline=(255, 255, 255, 40), width=int(2 * SC))
    lay.alpha_composite(glass)

    # amber selection tab, top-right, with a subtle warm halo
    glow = layer()
    ImageDraw.Draw(glow).rounded_rectangle([P(718, 300), P(812, 394)], radius=42 * SC, fill=(255, 178, 64, 130))
    glow = glow.filter(ImageFilter.GaussianBlur(18 * SC))
    lay.alpha_composite(glow)
    ad = ImageDraw.Draw(lay)
    ad.rounded_rectangle([P(718, 300), P(812, 394)], radius=42 * SC, fill=(255, 190, 90, 255))
    ad.rounded_rectangle([P(735, 317), P(795, 377)], radius=26 * SC, outline=(28, 34, 46, 190), width=int(5 * SC))
    front.alpha_composite(lay.rotate(-5, resample=Image.BICUBIC, center=P(cx, cy)))
    icon.alpha_composite(front)

    # squircle mask + inner rim + soft drop shadow
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(squircle(512, 512, 416), fill=255)
    rim = layer()
    ImageDraw.Draw(rim).polygon(squircle(512, 512, 412), outline=(255, 255, 255, 46), width=int(2.5 * SC))
    icon.alpha_composite(rim)
    clipped = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    clipped.paste(icon, (0, 0), mask)
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(shm).polygon([(x, y + 16 * SC) for x, y in squircle(512, 512, 412)], fill=255)
    shm = shm.filter(ImageFilter.GaussianBlur(20 * SC)).point(lambda a: int(a * 0.36))
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 255)); sh.putalpha(shm)
    canvas.alpha_composite(sh); canvas.alpha_composite(clipped)

    master = canvas.resize((W, W), Image.LANCZOS)
    master.save(os.path.join(RES, "AppIcon-1024.png"), "PNG")
    master.save(os.path.join(DOCS, "logo.png"), "PNG")
    iconset = os.path.join(RES, "AppIcon.iconset")
    os.makedirs(iconset, exist_ok=True)
    specs = [("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32),
             ("icon_32x32@2x.png", 64), ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
             ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512), ("icon_512x512.png", 512),
             ("icon_512x512@2x.png", 1024)]
    for name, size in specs:
        master.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, name), "PNG")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(RES, "AppIcon.icns")], check=True)
    print("wrote FramePick logo + icns")


if __name__ == "__main__":
    main()
