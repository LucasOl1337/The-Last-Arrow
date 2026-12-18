"""Dev-only Raven kit. Run with --fetch once (twelve paid takes), then without."""
from pathlib import Path
import sys

import numpy as np
import sfx_dev_lab as lab

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'game/dev/itachi_astra/sfx'
JOBS = {
    'shoot': ('Single fast thrown kunai, metallic steel click into spinning blade flyby, crisp short whipping whoosh', 1.1),
    'dash': ('Raven shadow dodge: abrupt rushing air with two powerful close crow wing beats, fluttering feathers in a dark gust', 1.3),
    'melee': ('Instant tanto cut, one biting steel slash through leather, thick wind snap with a brief bright blade ring', 1.1),
    'ult': ('Cinematic raven swarm unleashed: explosive wingbeats erupt into a huge rolling thunderclap, distant crow cries in the dark wind tail', 2.5),
}


def report(name, x):
    freq = np.fft.rfftfreq(len(x), 1 / lab.RATE)
    power = np.sum(abs(np.fft.rfft(x, axis=0)) ** 2, axis=1)
    bands = np.histogram(freq, [20, 100, 400, 1800, 5500, 22051], weights=power)[0]
    crest = 20 * np.log10(abs(x).max() / np.sqrt(np.mean(x*x)))
    print(name, '%.3fs crest %.1f dB' % (len(x) / lab.RATE, crest),
          'sub/lo/mid/pres/air %', np.round(100 * bands / bands.sum(), 1))
    assert np.std(x[:, 0] - x[:, 1]) > 1e-5


def balance(x, ult):
    # Smooth broad-band matching on the mix, with identical curves on L/R.
    f = np.fft.rfftfreq(len(x), 1 / lab.RATE)
    spectrum = np.fft.rfft(x, axis=0)
    power = np.sum(abs(spectrum)**2, axis=1)
    bands = np.histogram(f, [0, 400, 1800, 5500, 22051], weights=power)[0]
    target = [.55, .23, .17, .05] if ult else [.465, .272, .169, .094]
    gains = np.sqrt(np.array(target) * bands.sum() / np.maximum(bands, 1))
    curve = np.interp(f, [300, 500, 1500, 2050, 5000, 6000], gains[[0,1,1,2,2,3]])
    return np.fft.irfft(spectrum * curve[:, None], n=len(x), axis=0)


def bake():
    for i in (1, 2):
        takes = {}
        for action in [*JOBS, 'steel', 'wings']:
            x = lab.v2('itachi_' + action, i)
            report(f'raw {action}_{i}', x)
            takes[action] = lab.trim_stereo(x, 2.3 if action == 'ult' else .74, .04)
        for action, layer, gain, duration in [('shoot', 'steel', .65, .48), ('dash', 'wings', 1.8, .65),
                                               ('melee', 'steel', .8, .56), ('ult', 'wings', .9, 2.18)]:
            ult = action == 'ult'
            body = lab.pitch_stereo(takes[layer], .65 if action == 'melee' else .91)
            layers = [(takes[action], 0, 1), (body, .008, gain)]
            if ult:
                layers.extend([(body[::-1], .55, .52), (body, 1.28, .35)])
            elif layer == 'steel':
                layers.append((lab.pitch_stereo(takes['wings'], 1.37), .025, .45))
            mix = lab.mix_stereo(layers)[:int(duration*lab.RATE)]
            mix = lab.compress_and_master(mix, duration, .20 if ult else .055,
                                           hp=38 if ult else 46, width=1.19, drive=1.53)
            if action == 'melee':
                # A short cutting edge and a tapered, quieter metal tail.
                mix *= np.exp(-np.linspace(0, 2.9, len(mix)))[:, None]
            mix = balance(mix, ult)
            if action == 'dash':
                mix = lab.stereo_eq(mix, bell_hz=3400, bell_db=1.8)
            master = lab.compress_and_master(mix, duration, .18 if ult else .045,
                                             hp=36 if ult else 44, low_shelf_db=1.5,
                                             bell_db=0, width=1.08, drive=1.55)
            # Set the crest after mixing; the wing foley has sparse, sharp peaks.
            peak = abs(master).max()
            low, high = .35, 10.
            for _ in range(12):
                factor = (low + high) / 2
                signal = np.tanh(master * factor) / np.tanh(peak * factor)
                if np.mean(signal**2) < .115:
                    low = factor
                else:
                    high = factor
            master = signal * .84
            path = OUT / f'itachi_astra_{action}_{i}.ogg'
            lab.encode_ogg_stereo(path, master)
            report(path.name, lab.dec_stereo(path))


if __name__ == '__main__':
    if '--fetch' in sys.argv:
        suffix = (', weighty low-mid body and punchy sub-bass impact, one isolated AAA MOBA SFX, '
                  'immediate attack, studio stereo, no voice, no grunt, no 8-bit, no music')
        lab.V2_JOBS = {'itachi_' + k: (p + suffix, s, .56, 2) for k, (p, s) in JOBS.items()}
        # Texture stems complement the weight of the four transient banks.
        for part, prompt in [('wings', 'Two strong close wild raven wing flaps taking flight, crisp rustling black feathers'),
                             ('steel', 'Dry clean single tempered knife zing and sharp fast swish, detailed metallic blade scrape')]:
            lab.V2_JOBS['itachi_' + part] = (prompt + ', isolated studio stereo foley, no voice, no grunt, no 8-bit, no music', 1.2, .58, 2)
        lab.fetch()
    else:
        bake()
