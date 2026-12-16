#!/usr/bin/env python3
"""Generate Fortaleza de Gelo & Cavaleiro Negro source art via Sunburst (cx/gpt-image-2.6-sunburst)."""
import base64
import json
import os
import sys
import urllib.request
from pathlib import Path

URL = os.environ["NINEROUTER_URL"].rstrip("/") + "/v1/images/generations"
KEY = os.environ["NINEROUTER_KEY"]
OUT = Path(__file__).resolve().parent / "dev_src"
OUT.mkdir(parents=True, exist_ok=True)

ITEMS = [
    (
        "sunburst_ice_bg.png",
        "1536x1024",
        "2D side-view game arena backdrop of a monumental gothic Ice Fortress Great Hall, dark fantasy style like Blasphemous meets Ori and the Will of the Wisps. Straight-on orthographic architectural view with deep vaulted obsidian-and-frost cathedral arches, towering frosted lancet windows streaming silver-cyan moonlight and subtle pale aurora beams, distant frozen chandeliers, cold atmospheric mist in the center so foreground silhouettes read clearly. Rich painterly lighting, ultra crisp stonework detail. NO characters, NO UI, NO text, NO foreground gameplay platforms blocking the central arena.",
    ),
    (
        "sunburst_ice_tiles.png",
        "1536x1024",
        "Clean 2D orthographic game tile material sheet on solid pure black (#000000) background, no text, no labels. Two clean horizontal bands separated by black space: TOP BAND is a seamless straight-on strip of carved dark gothic castle stone blocks topped with thick sunlit frost-white snow caps and razor-sharp translucent icicles underneath; BOTTOM BAND is a seamless straight-on strip of gleaming smooth slippery glacier ice platforms, luminous cyan-turquoise crystal with internal cracks and crisp white specular top rim. Ultra-high-craft painterly detail, sharp top-left rim lighting.",
    ),
    (
        "sunburst_knight_poses.png",
        "1536x1024",
        "Clean 2D side-view action game character sprite pose sheet on flat solid magenta (#FF00FF) background for chroma-key extraction. Hero: Dark Swordsman inspired by Guts (Berserk), original dark fantasy design, scarred matte-black steel plate armor, dramatic tattered black cloak, mechanical left iron forearm with a compact steel repeating crossbow mounted on it, colossal thick raw-iron greatsword strapped across his back. Exactly 5 full-body poses facing RIGHT in one horizontal row, same height, feet aligned on one baseline, no overlap, no shadows, no text: (1) idle ready stance, (2) dynamic running stride, (3) leaning forward aiming mechanical-arm crossbow right, (4) massive two-handed colossal greatsword wide forward sweep with steel-crimson slash, (5) Berserker Fury form with jagged black iron wolf-helmet closed over his face, glowing crimson eyes and dark-red embers.",
    ),
    (
        "sunburst_knight_portrait.png",
        "1024x1024",
        "Dramatic dark fantasy game character selection portrait, chest-up three-quarter view facing slightly right. Dark Swordsman inspired by Guts (Berserk): scarred matte-black steel armor, tattered obsidian cloak collar, short spiky black hair, intense battle-hardened gaze, colossal raw-iron greatsword visible behind his shoulder, cold steel-blue rim light and subtle crimson embers against dark stormy charcoal mist. Ultra-crisp painterly indie AAA art quality, no text, no frame, no UI.",
    ),
]

def gen(filename: str, size: str, prompt: str) -> None:
    dest = OUT / filename
    if dest.exists() and dest.stat().st_size > 20000:
        print(f"SKIP {filename} (already exists)")
        return
    payload = json.dumps({
        "model": "cx/gpt-image-2.6-sunburst",
        "prompt": prompt,
        "size": size,
        "quality": "high",
        "response_format": "b64_json",
    }).encode("utf-8")
    req = urllib.request.Request(
        URL,
        data=payload,
        headers={
            "Authorization": f"Bearer {KEY}",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    print(f"GEN {filename} ({size}) via cx/gpt-image-2.6-sunburst ...", flush=True)
    with urllib.request.urlopen(req, timeout=240) as resp:
        body = json.loads(resp.read().decode("utf-8"))
    item = body["data"][0]
    if "b64_json" in item and item["b64_json"]:
        raw = base64.b64decode(item["b64_json"])
    elif "url" in item and item["url"]:
        with urllib.request.urlopen(item["url"], timeout=120) as img_resp:
            raw = img_resp.read()
    else:
        raise RuntimeError(f"Unexpected response for {filename}: {list(item.keys())}")
    dest.write_bytes(raw)
    print(f"OK {filename} ({len(raw)} bytes)", flush=True)

if __name__ == "__main__":
    only = set(sys.argv[1:])
    for fn, sz, pr in ITEMS:
        if only and fn not in only:
            continue
        gen(fn, sz, pr)
