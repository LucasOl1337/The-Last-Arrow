#!/usr/bin/env python3
"""Itachi · Opus 5.5 — own stereo SFX banks for Modo Dev (/tla-criar-sfx).

Builds four themed banks with two stereo 44.1 kHz variations each in
`game/dev/itachi_opus/sfx/` (never touching `game/audio/clips/`):

  itachi_opus_shoot_{1,2}.ogg  metallic kunai throw (steel flick + tight air zip)
  itachi_opus_dash_{1,2}.ogg   crow-wing shadow burst (feathers + dark air pressure)
  itachi_opus_melee_{1,2}.ogg  quick tanto/kunai cut (razor steel + low-mid punch)
  itachi_opus_ult_{1,2}.ogg    Tsukuyomi Carmesim activation (sharingan swell + crows + bass drop)

Pipeline (official tla-criar-sfx):
  1. ElevenLabs Sound Generation v2 stereo takes, 1.0–2.6 s windows,
     prompt_influence 0.50–0.60, explicit negatives (no voice/no music/no 8-bit).
  2. Audit: per-take band split sub/lo/mid/pres/air + crest factor (`audit`).
  3. Full-spectrum stereo mastering with the shared lab DSP (bass mono, side
     widening, soft-knee body compression, tanh warmth, -1 dBFS peak), OGG -ac 2.

Usage:
  python3 tools/itachi_opus_sfx.py fetch   # stereo v2 stems -> .local/itachi_sfx/
  python3 tools/itachi_opus_sfx.py build   # master + encode -> game/dev/itachi_opus/sfx/
  python3 tools/itachi_opus_sfx.py audit   # band/crest report of the built banks
"""
from __future__ import annotations

import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import sfx_dev_lab as lab  # noqa: E402  (shared stereo DSP + key resolution)

TAKES = ROOT / ".local/itachi_sfx"
OUT = ROOT / "game/dev/itachi_opus/sfx"
RATE = lab.RATE
NEG = "studio stereo, no voice, no grunt, no music, no 8-bit, no laser"

JOBS: dict[str, tuple[str, float, float, int]] = {
    "kunai_throw": (
        "fast ninja steel kunai throw, sharp metallic flick release from the fingers and a tight razor air zip "
        "cutting forward, small ring-pommel metal tick, punchy warm low-mid body, AAA MOBA assassin projectile, " + NEG,
        1.1, 0.55, 4,
    ),
    "crow_dash": (
        "sudden burst of black crow wings flapping away, dense feather flutter swoosh with dark low-mid air pressure "
        "whoosh, shadow ninja vanishing dodge, weighty and fast, AAA MOBA assassin dash sound effect, no bird calls, " + NEG,
        1.2, 0.55, 4,
    ),
    "tanto_cut": (
        "quick lethal tanto blade slash slicing close through air, crisp razor steel edge cut with a punchy dark "
        "low-mid impact and short metallic shing tail, ninja assassin melee, AAA MOBA sound effect, " + NEG,
        1.1, 0.55, 4,
    ),
    "tsukuyomi_ult": (
        "cinematic genjutsu ultimate activation that hits IMMEDIATELY at the very start: sharp dark metallic eye-flash "
        "impact with a heavy sub-bass boom, then a dense swarm of crow wings bursting outward in stereo and an "
        "ominous dark metallic resonance tail fading out, AAA MOBA shadow assassin ultimate, " + NEG,
        2.4, 0.55, 4,
    ),
    "crow_burst": (
        "instant sharp burst of many black crow wings exploding into flight at once, immediate fast feather flutter "
        "attack with a dark low-mid air pressure whoosh that decays quickly, shadow ninja vanishing dodge, AAA MOBA "
        "assassin dash, no bird calls, " + NEG,
        1.1, 0.60, 4,
    ),
    "sub_punch": (
        "tight clean modern esports action game low-end kinetic punch impact, warm deep 60Hz to 180Hz bass thump "
        "with crisp fast decay, dry sound design sub layer, no explosion debris, " + NEG,
        1.0, 0.60, 3,
    ),
}

# Layer recipes per variation, chosen after the band/crest audit of every take.
PICKS = {
    "itachi_opus_shoot": [{"throw": 3, "body": 2, "air": 1, "sub": 1}, {"throw": 2, "body": 1, "air": 3, "sub": 2}],
    "itachi_opus_dash": [{"burst": 3, "wings": 1, "sub": 1}, {"burst": 1, "wings": 4, "sub": 3}],
    "itachi_opus_melee": [{"cut": 1, "body": 3, "air": 2, "sub": 1}, {"cut": 2, "body": 4, "air": 4, "sub": 2}],
    "itachi_opus_ult": [{"boom": 1, "flash": 2, "wings": 1, "swarm": 4, "tail": 2}, {"boom": 4, "flash": 1, "wings": 3, "swarm": 3, "tail": 4}],
}


def take(name: str, n: int) -> np.ndarray:
    return lab.dec_stereo(TAKES / f"{name}_{n}.mp3")


def fetch() -> None:
    key = lab.resolve_elevenlabs_key()
    tasks = []
    for name, (prompt, dur, infl, count) in JOBS.items():
        for n in range(1, count + 1):
            payload = {"text": prompt, "duration_seconds": dur, "prompt_influence": infl,
                       "model_id": "eleven_text_to_sound_v2"}
            tasks.append(("https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_192",
                          payload, TAKES / f"{name}_{n}.mp3", key))
    fails = 0
    with ThreadPoolExecutor(5) as pool:
        for res in pool.map(lambda t: lab._post_audio(*t), tasks):
            print(" ", res)
            fails += res.startswith("FAIL")
    if fails:
        sys.exit(f"{fails} takes failed")


def bands(x: np.ndarray) -> dict[str, float]:
    mono = x.mean(axis=1)
    spec = np.abs(np.fft.rfft(mono)) ** 2
    f = np.fft.rfftfreq(mono.size, 1.0 / RATE)
    total = spec[(f >= 20)].sum() or 1.0
    def share(a: float, b: float) -> float:
        return float(spec[(f >= a) & (f < b)].sum() / total * 100.0)
    rms = float(np.sqrt(np.mean(x ** 2))) or 1e-9
    return {
        "sub+lo": share(20, 400), "mid": share(400, 1800), "pres": share(1800, 5500),
        "air": share(5500, 22050), "crest": 20 * np.log10(np.abs(x).max() / rms), "dur": x.shape[0] / RATE,
    }


# Acoustic targets from tla-criar-sfx (measured on the approved references).
TARGETS = {
    "combat": {"sub+lo": (25, 55), "mid": (20, 35), "pres": (15, 28), "air": (0, 15), "crest": (9, 11)},
    "ult": {"sub+lo": (45, 75), "mid": (10, 28), "pres": (8, 20), "air": (0, 12), "crest": (7, 11)},
}
GRID = (0.08, 0.15, 0.3, 0.5, 0.75, 1.0)


def _miss(b: dict[str, float], target: dict[str, tuple[float, float]]) -> float:
    total = 0.0
    for key, (lo, hi) in target.items():
        v = b[key]
        total += (max(0.0, lo - v) + max(0.0, v - hi)) * (3.0 if key == "crest" else 1.0)
    return total


def _layers(bank: str, p: dict) -> tuple[list[tuple[np.ndarray, float]], dict]:
    """Prepared layers (signal, offset) and the master settings of one variation."""
    trim, eq = lab.trim_stereo, lab.stereo_eq
    if bank == "itachi_opus_shoot":
        # Kunai flick + air zip, a low-passed blade body for weight, a short sub thump.
        return [(trim(eq(take("kunai_throw", p["throw"]), hp=700, lp=9000), 0.42, 0.10), 0.0),
                (trim(eq(take("tanto_cut", p["body"]), hp=90, lp=2400), 0.32, 0.10), 0.0),
                (trim(eq(take("crow_burst", p["air"]), hp=400, lp=5000), 0.30, 0.10), 0.0),
                (trim(eq(take("sub_punch", p["sub"]), hp=40, lp=220), 0.16, 0.07), 0.004)], \
            dict(max_s=0.44, fade_out=0.10, hp=52, low_shelf_db=1.6, high_shelf_db=-2.6, width=1.14, drive=1.38)
    if bank == "itachi_opus_dash":
        # Fast crow-wing burst carries the attack; deep wing whoosh and a sub hold the body.
        return [(trim(eq(take("crow_burst", p["burst"]), hp=200, lp=8000), 0.52, 0.14), 0.0),
                (trim(eq(take("crow_dash", p["wings"]), hp=45, lp=2400), 0.52, 0.14, thresh=0.05), 0.0),
                (trim(eq(take("sub_punch", p["sub"]), hp=38, lp=200), 0.18, 0.08), 0.0)], \
            dict(max_s=0.56, fade_out=0.14, hp=48, low_shelf_db=2.0, high_shelf_db=-2.8, width=1.24, drive=1.36)
    if bank == "itachi_opus_melee":
        return [(trim(eq(take("tanto_cut", p["cut"]), hp=180, lp=9000), 0.50, 0.12), 0.0),
                (trim(eq(take("tanto_cut", p["body"]), hp=50, lp=1800), 0.40, 0.12), 0.0),
                (trim(eq(take("crow_burst", p["air"]), hp=300, lp=4500), 0.36, 0.10), 0.0),
                (trim(eq(take("sub_punch", p["sub"]), hp=38, lp=240), 0.20, 0.08), 0.010)], \
            dict(max_s=0.56, fade_out=0.12, hp=46, low_shelf_db=1.6, high_shelf_db=-2.6, width=1.16, drive=1.45)
    # Tsukuyomi Carmesim: steel eye-flash + sub boom at t=0, then a stereo crow swarm.
    # The flash leads (gain 1.0); the boom and swarm are tuned against the ult target.
    return [(trim(eq(take("tanto_cut", p["flash"]), hp=260, lp=8000), 0.55, 0.16), 0.0),
            (trim(eq(take("tsukuyomi_ult", p["boom"]), hp=34), 2.15, 0.40, thresh=0.02), 0.0),
            (trim(eq(take("crow_burst", p["wings"]), hp=180, lp=7500), 0.90, 0.30), 0.10),
            (trim(eq(take("crow_dash", p["swarm"]), hp=60, lp=3000), 1.0, 0.40, thresh=0.05), 0.18),
            (trim(eq(take("crow_burst", p["tail"]), hp=220, lp=6500), 0.90, 0.40), 0.55)], \
        dict(max_s=2.15, fade_out=0.40, hp=34, low_shelf_hz=220, low_shelf_db=1.2, high_shelf_db=-2.0,
             width=1.26, drive=1.50)


def build() -> dict[str, np.ndarray]:
    out: dict[str, np.ndarray] = {}
    import itertools
    for bank, picks in PICKS.items():
        target = TARGETS["ult" if bank.endswith("_ult") else "combat"]
        for i, p in enumerate(picks, 1):
            layers, settings = _layers(bank, p)
            best = None
            # Lead layer fixed at 1.0; search the others on GRID against the acoustic target.
            for gains in itertools.product(*([GRID] * (len(layers) - 1))):
                g = (1.0,) + gains
                x = lab.compress_and_master(lab.mix_stereo([(s, o, k) for (s, o), k in zip(layers, g)]), **settings)
                score = _miss(bands(x), target)
                if best is None or score < best[0]:
                    best = (score, g, x)
            out[f"{bank}_{i}"] = best[2]
            print(f"{bank}_{i}: gains={best[1]} miss={best[0]:.1f}")
    OUT.mkdir(parents=True, exist_ok=True)
    for name, x in out.items():
        lab.encode_ogg_stereo(OUT / f"{name}.ogg", x)
        b = bands(x)
        print(f"{name:16s} " + "  ".join(f"{k}={v:5.1f}" for k, v in b.items()))
    return out


def audit() -> None:
    for p in sorted(OUT.glob("*.ogg")):
        x = lab.dec_stereo(p)
        b = bands(x)
        print(f"{p.name:20s} " + "  ".join(f"{k}={v:5.1f}" for k, v in b.items()))
    for p in sorted(TAKES.glob("*.mp3")):
        b = bands(lab.dec_stereo(p))
        print(f"  take {p.name:22s} " + "  ".join(f"{k}={v:5.1f}" for k, v in b.items()))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "build"
    {"fetch": fetch, "build": build, "audit": audit}[cmd]()
