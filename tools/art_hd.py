"""Bake original layers at 2× after regenerating the pixel art.

Python 3.11, realesrgan-ncnn-py 2.0.0 Pillow and NumPy. No runtime model or Python.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from realesrgan_ncnn_py import Realesrgan

ART = Path(__file__).resolve().parents[1] / "game/art"
NEAREST = Image.Resampling.NEAREST


def enhance(model, path):
    src = Image.open(path).convert("RGBA")
    sprite = path.parent.name == "cast_px"
    if sprite:
        # Only colours go through the network, not the matching rim mask.
        src = src.crop((0, 0, src.width, src.height // 2))
    base = src.resize((2 * src.width, 2 * src.height), NEAREST)
    detail = model.process_pil(src.convert("RGB"))
    assert detail.size == base.size
    if sprite:
        # Quantize to this uniform, never a neighbouring hue; no temporal dithering.
        pal = sorted({c[:3] for n, c in src.getcolors(1024) if c[3]})
        table = Image.new("P", (1, 1))
        table.putpalette([v for rgb in pal for v in rgb] + list(pal[0]) * (256 - len(pal)))
        out = Image.blend(base.convert("RGB"), detail, .76).quantize(
            palette=table, dither=Image.Dither.NONE).convert("RGB")
        # Preserve single-pixel strokes (eyes, glints and embroidery).
        rgb = np.asarray(src)
        similar = sum(np.all(rgb == np.roll(rgb, delta, axis=(0, 1)), axis=-1)
                      for delta in [(0, 1), (0, -1), (1, 0), (-1, 0)])
        protect = Image.fromarray((similar <= 2).astype("uint8") * 255).resize(out.size, NEAREST)
        out.paste(base.convert("RGB"), mask=protect)
    else:
        out = Image.blend(base.convert("RGB"), detail, .72)
    if src.getchannel("A").getextrema()[0] < 255:
        out.putalpha(base.getchannel("A"))
    if sprite:
        atlas = Image.open(path).convert("RGBA").resize((out.width, out.height * 2), NEAREST)
        atlas.paste(out, (0, 0))
        out = atlas
    dest = ART / "hd" / path.relative_to(ART)
    dest.parent.mkdir(parents=True, exist_ok=True)
    out.save(dest)
    print(path.relative_to(ART), out.size, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pilot", action="store_true")
    parser.add_argument("--device", type=int, default=0)
    args = parser.parse_args()
    model = Realesrgan(gpuid=args.device, tilesize=192, model=0)  # realesr-animevideov3-x2
    for folder in ["bg_px", "tex", "cast_px", "ui/px", "ice"]:
        for path in sorted((ART / folder).glob("*.png")):
            if folder in ("ui/px", "cast_px") and not path.stem.startswith(("mizu", "storm")):
                continue
            if args.pilot and path.stem not in ("moss", "mizu", "storm", "storm_p2"):
                continue
            enhance(model, path)


if __name__ == "__main__":
    main()
