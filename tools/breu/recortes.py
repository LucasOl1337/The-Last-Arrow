"""Extract and ink the source drawings. python -I recortes.py ROSTOS BRACOS PERNAS TORAX"""
from pathlib import Path
import sys
import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

SRC = Path(__file__).resolve().parent / 'src'


def cut(image, name, box):
    rgb = np.array(image.crop(box).convert('RGB')).astype('float32')
    red, green, blue = rgb.transpose(2, 0, 1)
    key = np.minimum(green, blue) - red
    a = np.clip(1.025 - key / 240, 0, 1)
    a[key > 185] = 0
    # The hairline on the cyan matte is always ink, never an illuminated edge.
    rgb[key > 15] = [10, 7, 12]
    stamp = Image.fromarray(rgb.astype('uint8'))
    stamp = ImageEnhance.Contrast(stamp).enhance(1.10)
    stamp.putalpha(Image.fromarray(np.uint8(a * 255)))
    stamp = stamp.crop(stamp.getbbox())
    print(name, stamp.size)
    stamp.thumbnail((300, 320), Image.Resampling.LANCZOS)
    stamp.save(SRC / (name + '.png'), optimize=True)


if __name__ == '__main__':
    for path, names, y in zip(sys.argv[1:], [('calmo', 'dentes', 'grito', 'dor'),
                                            ('tatuagem', 'punho', 'ombreira', 'manopla'),
                                            ('coxa', 'greva', 'bota', 'sol'), ('aco',)], [600, 630, 630, 0], strict=True):
        with Image.open(path) as sheet:
            assert sheet.size == (1254, 1254)
            if not y:
                cut(sheet, names[0], (0, 0, 1254, 1254))
                continue
            for i, name in enumerate(names):
                x = i % 2 * 620
                cut(sheet, name, (x, y if i > 1 else 0, 1254 if x else 620, 1254 if i > 1 else y))
