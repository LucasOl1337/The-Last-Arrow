#!/usr/bin/env python3
"""Generate, audit, and master Itachi · Neon stereo 44.1 kHz SFX banks (tla-criar-sfx v2).

Generates 4 dedicated stereo banks (2 variations each) isolated in `game/dev/itachi_neon/sfx/`:
  - itachi_neon_shoot_{1,2}.ogg  : crisp metallic kunai flick & high-speed blade air slice
  - itachi_neon_dash_{1,2}.ogg   : rapid Crow Shunshin burst (dark crow wingbeat + shadow wind whoosh)
  - itachi_neon_melee_{1,2}.ogg  : lethal shinobi tanto slash (razor tempered steel + dark low-mid body)
  - itachi_neon_ult_{1,2}.ogg    : Tsukuyomi · Corvos activation (ominous genjutsu pulse + massive
                              sub-bass shockwave + swirling dark crow tempest & crimson flame roar)

Follows `/tla-criar-sfx` strictly:
  - ElevenLabs Sound Generation v2 (`eleven_text_to_sound_v2`), native stereo 44.1 kHz (`-ac 2`)
  - Long generation windows (1.1–2.5 s) sculpted with clean full-spectrum stereo mastering
  - Preserved low-end weight (gentle HP 36–48 Hz, bass mono <150 Hz, controlled highs)
  - Spectral band audit (sub/lo/mid/pres/air + crest factor) + stereo audit WAV strips
  - Never touches `game/audio/clips/`.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
RAW_DIR = ROOT / ".local/itachi_neon/sfx_raw"
AUDIT_DIR = ROOT / ".local/itachi_neon/sfx_audit"
OUT_DIR = ROOT / "game/dev/itachi_neon/sfx"
RATE = 44100

JOBS: dict[str, tuple[str, float, float, int]] = {
    "kunai_throw": (
        "ultra crisp weighty AAA MOBA ninja kunai knife throw release, sharp metallic steel flick and wrist snap launching a spinning dagger slicing rapidly through air with punchy low-mid air whoosh and tight razor steel whistle, studio stereo esports combat SFX, no voice, no grunt, no 8-bit, no music",
        1.1,
        0.58,
        4,
    ),
    "crow_dash": (
        "punchy high-speed AAA MOBA shadow ninja crow-step dash, rapid explosive burst of black crow wings flapping fused with a dark weighty low-mid shadow wind whoosh and crisp fluttering feather rush, responsive esports dodge sound effect, studio stereo, no caw screaming, no voice, no 8-bit, no music",
        1.2,
        0.55,
        4,
    ),
    "tanto_melee": (
        "lethal AAA MOBA shadow shinobi short tanto blade slash slicing fiercely through air, tight weighty dark low-mid wind cut fused with a razor-sharp cold tempered steel edge ring and crisp metallic snap, high-impact assassin melee SFX, studio stereo, no voice, no grunt, no 8-bit, no music",
        1.2,
        0.56,
        4,
    ),
    "tsukuyomi_ult": (
        "epic dark cinematic AAA MOBA shadow illusionist ultimate ability activation, sharp ominous crystalline eye-flare pulse immediately dropping into a colossal chest-rattling sub-bass shockwave, dark swirling flock of rushing crow wings and menacing crimson shadow flame surge with resonant low-end tail, full-spectrum stereo game ultimate SFX, no voice, no music",
        2.5,
        0.52,
        4,
    ),
    "sub_layer": (
        "tight clean modern esports action game low-end kinetic punch impact, warm deep 60Hz to 180Hz bass thump with crisp fast decay, dry sound design sub layer, no explosion debris, no voice, no music",
        1.0,
        0.60,
        2,
    ),
    "shadow_whoosh": (
        "weighty dark ninja cloth and air-whip whoosh cut, warm rich 150Hz to 1200Hz low-mid wind body with crisp rapid sweep and smooth decay, AAA MOBA assassin motion layer, studio stereo, no voice, no music",
        1.1,
        0.58,
        2,
    ),
    "sharingan_flash": (
        "ominous sharp dark fantasy illusion activation pulse, brief intense metallic chime resonance and shadowy arcane energy surge sweeping into dark rushing wind, AAA MOBA shadow mage spell cast SFX, studio stereo, no voice, no music",
        1.5,
        0.55,
        2,
    ),
}


def resolve_elevenlabs_key() -> str:
    env_key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    if env_key:
        return env_key
    for cmd in (
        ["secret-tool", "lookup", "servico", "elevenlabs", "usuario", "tts-agentes"],
        ["cofre", "pessoal", "pega", "ElevenLabs · API · tts-agentes"],
    ):
        try:
            out = subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=30).strip()
            if out:
                return out
        except Exception:
            continue
    raise RuntimeError("ELEVENLABS_API_KEY not found in env, secret-tool, or cofre.")


def _post_audio(url: str, payload: dict, out_path: Path, key: str) -> str:
    if out_path.exists() and out_path.stat().st_size > 1500:
        return f"skip {out_path.name}"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    body = json.dumps(payload).encode("utf-8")
    last_err = None
    for attempt in range(4):
        req = urllib.request.Request(
            url,
            data=body,
            headers={"xi-api-key": key, "Content-Type": "application/json", "Accept": "audio/mpeg"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=150) as resp:
                data = resp.read()
            if len(data) < 800:
                raise RuntimeError("empty audio")
            out_path.write_bytes(data)
            return f"ok   {out_path.name} ({len(data)} B)"
        except urllib.error.HTTPError as e:
            last_err = f"HTTP {e.code}: {e.read().decode('utf-8', 'ignore')[:160]}"
            if e.code in (429, 500, 502, 503, 504):
                time.sleep(2 * (attempt + 1))
                continue
            break
        except Exception as e:
            last_err = str(e)
            time.sleep(2 * (attempt + 1))
    return f"FAIL {out_path.name}: {last_err}"


def dec_stereo(path: Path) -> np.ndarray:
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "2", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True,
        check=True,
    ).stdout
    x = np.frombuffer(raw, np.float32).astype(np.float64).reshape(-1, 2)
    return x - x.mean(axis=0, keepdims=True)


def enc_ogg(x: np.ndarray, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.clip(x, -1.0, 1.0).astype(np.float32).tobytes()
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y",
            "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "pipe:0",
            "-c:a", "libvorbis", "-ac", "2", "-ar", str(RATE), "-q:a", "7",
            str(path),
        ],
        input=pcm,
        check=True,
    )


def enc_wav(x: np.ndarray, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.clip(x, -1.0, 1.0).astype(np.float32).tobytes()
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y",
            "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "pipe:0",
            "-c:a", "pcm_s16le", "-ac", "2", "-ar", str(RATE),
            str(path),
        ],
        input=pcm,
        check=True,
    )


def stereo_eq(
    x: np.ndarray,
    hp: float | None = 42.0,
    lp: float | None = None,
    low_shelf_hz: float | None = None,
    low_shelf_db: float = 0.0,
    bell_hz: float | None = None,
    bell_db: float = 0.0,
    high_shelf_hz: float | None = None,
    high_shelf_db: float = 0.0,
) -> np.ndarray:
    n = x.shape[0]
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    gain = np.ones_like(freqs)
    if hp and hp > 0.0:
        ratio = hp / np.maximum(freqs, 1e-6)
        gain /= np.sqrt(1.0 + ratio ** 4)
        gain[0] = 0.0
    if lp and lp > 0.0:
        ratio = freqs / lp
        gain /= np.sqrt(1.0 + ratio ** 4)
    if low_shelf_hz and low_shelf_db != 0.0:
        sig = 1.0 / (1.0 + np.exp(3.0 * np.log2(np.maximum(freqs, 1.0) / low_shelf_hz)))
        gain *= 10.0 ** ((low_shelf_db * sig) / 20.0)
    if bell_hz and bell_db != 0.0:
        dist = np.log2(np.maximum(freqs, 1.0) / bell_hz)
        bell = np.exp(-0.5 * (dist / 0.50) ** 2)
        gain *= 10.0 ** ((bell_db * bell) / 20.0)
    if high_shelf_hz and high_shelf_db != 0.0:
        sig = 1.0 / (1.0 + np.exp(-3.0 * np.log2(np.maximum(freqs, 1.0) / high_shelf_hz)))
        gain *= 10.0 ** ((high_shelf_db * sig) / 20.0)
    out = np.empty_like(x)
    for ch in range(2):
        out[:, ch] = np.fft.irfft(np.fft.rfft(x[:, ch]) * gain, n=n)
    return out


def widen_stereo(x: np.ndarray, width: float = 1.16, bass_mono_hz: float = 150.0) -> np.ndarray:
    n = x.shape[0]
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    mid = 0.5 * (x[:, 0] + x[:, 1])
    side = 0.5 * (x[:, 0] - x[:, 1])
    s_spec = np.fft.rfft(side)
    ratio = bass_mono_hz / np.maximum(freqs, 1e-6)
    hp_side = 1.0 / np.sqrt(1.0 + ratio ** 4)
    hp_side[0] = 0.0
    side_clean = np.fft.irfft(s_spec * hp_side, n=n) * width
    return np.column_stack([mid + side_clean, mid - side_clean])


def trim_stereo(
    x: np.ndarray,
    max_s: float,
    fade_out: float = 0.08,
    thresh: float = 0.025,
    pre_ms: float = 3.0,
) -> np.ndarray:
    env = np.max(np.abs(x), axis=1)
    peak = env.max() or 1.0
    loud = np.nonzero(env > peak * thresh)[0]
    start = max(0, int(loud[0]) - int(pre_ms * 0.001 * RATE)) if len(loud) else 0
    quiet = np.nonzero(env > peak * 0.004)[0]
    end = int(quiet[-1]) + int(0.05 * RATE) if len(quiet) else x.shape[0]
    y = x[start : min(end, start + int(max_s * RATE))].copy()
    if y.shape[0] < 64:
        return y
    fi = min(y.shape[0], max(1, int(0.0015 * RATE)))
    y[:fi] *= np.linspace(0.0, 1.0, fi)[:, None]
    fo = min(y.shape[0], max(1, int(fade_out * RATE)))
    y[-fo:] *= (np.linspace(1.0, 0.0, fo) ** 1.7)[:, None]
    return y


def mix_stereo(layers: list[tuple[np.ndarray, float, float]]) -> np.ndarray:
    total = 1
    for sig, off, _ in layers:
        total = max(total, int(off * RATE) + sig.shape[0])
    out = np.zeros((total, 2), dtype=np.float64)
    for sig, off, g in layers:
        i0 = max(0, int(off * RATE))
        pk = np.abs(sig).max() or 1.0
        s = sig / pk
        end = min(total, i0 + s.shape[0])
        out[i0:end] += s[: end - i0] * g
    return out


def master_stereo(
    x: np.ndarray,
    max_s: float,
    fade_out: float = 0.08,
    hp: float = 44.0,
    low_shelf_hz: float = 260.0,
    low_shelf_db: float = 2.0,
    high_shelf_hz: float = 7000.0,
    high_shelf_db: float = -2.2,
    width: float = 1.18,
    drive: float = 1.38,
    peak_db: float = -1.0,
) -> np.ndarray:
    x = x - x.mean(axis=0, keepdims=True)
    x = stereo_eq(
        x,
        hp=hp,
        low_shelf_hz=low_shelf_hz,
        low_shelf_db=low_shelf_db,
        high_shelf_hz=high_shelf_hz,
        high_shelf_db=high_shelf_db,
    )
    x = widen_stereo(x, width=width, bass_mono_hz=150.0)
    x = trim_stereo(x, max_s=max_s, fade_out=fade_out)
    pk = np.abs(x).max() or 1.0
    x = x / pk
    # Soft-knee envelope compressor + warm analog saturation
    env = np.max(np.abs(x), axis=1)
    win = max(1, int(0.008 * RATE))
    kernel = np.ones(win) / win
    smooth = np.convolve(env, kernel, mode="same")
    thresh = 0.24
    ratio = 2.5
    over = np.maximum(smooth - thresh, 0.0)
    gain = np.where(smooth > thresh, (thresh + over / ratio) / np.maximum(smooth, 1e-9), 1.0)
    x = x * gain[:, None]
    x = np.tanh(x * drive) / np.tanh(drive)
    pk = np.abs(x).max() or 1.0
    target = 10.0 ** (peak_db / 20.0)
    return x * (target / pk)


def analyze(x: np.ndarray) -> dict[str, float]:
    mono = 0.5 * (x[:, 0] + x[:, 1])
    n = len(mono)
    spec = np.abs(np.fft.rfft(mono)) ** 2
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    total = float(spec.sum()) or 1.0
    sub = float(spec[(freqs >= 20) & (freqs < 120)].sum()) / total * 100.0
    lo = float(spec[(freqs >= 120) & (freqs < 400)].sum()) / total * 100.0
    mid = float(spec[(freqs >= 400) & (freqs < 1800)].sum()) / total * 100.0
    pres = float(spec[(freqs >= 1800) & (freqs < 5500)].sum()) / total * 100.0
    air = float(spec[freqs >= 5500].sum()) / total * 100.0
    pk = float(np.abs(x).max()) or 1e-9
    rms = float(np.sqrt(np.mean(x ** 2))) or 1e-9
    crest = 20.0 * np.log10(pk / rms)
    return {
        "dur": n / float(RATE),
        "sub_lo": sub + lo,
        "sub": sub,
        "lo": lo,
        "mid": mid,
        "pres": pres,
        "air": air,
        "crest": crest,
    }


def fetch() -> None:
    key = resolve_elevenlabs_key()
    tasks = []
    for name, (prompt, dur, infl, count) in JOBS.items():
        for n in range(1, count + 1):
            p = RAW_DIR / f"{name}_{n}.mp3"
            payload = {
                "text": prompt,
                "duration_seconds": dur,
                "prompt_influence": infl,
                "model_id": "eleven_text_to_sound_v2",
            }
            tasks.append((
                "https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_192",
                payload,
                p,
                key,
            ))
    print(f"Fetching {len(tasks)} stereo v2 takes into {RAW_DIR}...")
    fails = 0
    with ThreadPoolExecutor(6) as pool:
        for res in pool.map(lambda t: _post_audio(*t), tasks):
            print(" ", res)
            if res.startswith("FAIL"):
                fails += 1
    if fails:
        sys.exit(f"{fails} takes failed")


def audit_raw() -> None:
    AUDIT_DIR.mkdir(parents=True, exist_ok=True)
    gap = np.zeros((int(0.35 * RATE), 2), dtype=np.float64)
    for name, (_, _, _, count) in JOBS.items():
        parts = []
        print(f"\n=== RAW {name} ===")
        for n in range(1, count + 1):
            p = RAW_DIR / f"{name}_{n}.mp3"
            if not p.exists():
                continue
            x = dec_stereo(p)
            m = analyze(x)
            print(
                f"  #{n}: dur={m['dur']:.2f}s sub+lo={m['sub_lo']:4.1f}% "
                f"mid={m['mid']:4.1f}% pres={m['pres']:4.1f}% air={m['air']:4.1f}% crest={m['crest']:4.1f}dB"
            )
            pk = np.abs(x).max() or 1.0
            parts.append(x / pk * 0.85)
            parts.append(gap)
        if parts:
            enc_wav(np.vstack(parts), AUDIT_DIR / f"raw_{name}.wav")


def build(picks: dict[str, tuple[int, int]] | None = None) -> None:
    picks = picks or {
        "kunai_throw": (1, 2),
        "crow_dash": (2, 4),
        "tanto_melee": (1, 4),
        "tsukuyomi_ult": (1, 2),
    }
    subs = [
        trim_stereo(dec_stereo(RAW_DIR / "sub_layer_1.mp3"), max_s=0.35, fade_out=0.08),
        trim_stereo(dec_stereo(RAW_DIR / "sub_layer_2.mp3"), max_s=0.35, fade_out=0.08),
    ]
    whooshes = [
        trim_stereo(dec_stereo(RAW_DIR / "shadow_whoosh_1.mp3"), max_s=0.52, fade_out=0.09),
        trim_stereo(dec_stereo(RAW_DIR / "shadow_whoosh_2.mp3"), max_s=0.52, fade_out=0.09),
    ]
    flashes = [
        trim_stereo(dec_stereo(RAW_DIR / "sharingan_flash_1.mp3"), max_s=1.45, fade_out=0.18),
        trim_stereo(dec_stereo(RAW_DIR / "sharingan_flash_2.mp3"), max_s=1.45, fade_out=0.18),
    ]
    crows = [
        trim_stereo(dec_stereo(RAW_DIR / "crow_dash_2.mp3"), max_s=0.68, fade_out=0.12),
        trim_stereo(dec_stereo(RAW_DIR / "crow_dash_4.mp3"), max_s=0.68, fade_out=0.12),
    ]

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    AUDIT_DIR.mkdir(parents=True, exist_ok=True)
    gap = np.zeros((int(0.38 * RATE), 2), dtype=np.float64)
    master_parts = []

    print("\n=== MASTERED ITACHI STEREO BANKS ===")
    # 1. itachi_shoot: crisp kunai metallic flick + warm shadow whoosh body + tight sub snap
    for idx, take_num in enumerate(picks["kunai_throw"], start=1):
        raw = trim_stereo(dec_stereo(RAW_DIR / f"kunai_throw_{take_num}.mp3"), max_s=0.52, fade_out=0.06, thresh=0.025)
        mixed = mix_stereo([
            (raw, 0.0, 0.88),
            (whooshes[(idx - 1) % 2], 0.0, 0.72),
            (subs[(idx - 1) % 2], 0.0, 0.34),
        ])
        mastered = master_stereo(
            mixed, max_s=0.45, fade_out=0.07, hp=46.0,
            low_shelf_hz=280.0, low_shelf_db=3.0, high_shelf_hz=6200.0, high_shelf_db=-3.2,
            width=1.15, drive=1.36,
        )
        out_path = OUT_DIR / f"itachi_neon_shoot_{idx}.ogg"
        enc_ogg(mastered, out_path)
        ver = dec_stereo(out_path)
        m = analyze(ver)
        print(f"  {out_path.name:20s} dur={m['dur']:.2f}s sub+lo={m['sub_lo']:4.1f}% mid={m['mid']:4.1f}% pres={m['pres']:4.1f}% air={m['air']:4.1f}% crest={m['crest']:4.1f}dB")
        master_parts.extend([ver, gap])

    # 2. itachi_dash: crow wingbeat burst (no caw!) + shadow whoosh + sub kinetic push
    for idx, take_num in enumerate(picks["crow_dash"], start=1):
        raw = trim_stereo(dec_stereo(RAW_DIR / f"crow_dash_{take_num}.mp3"), max_s=0.60, fade_out=0.08, thresh=0.025)
        mixed = mix_stereo([
            (raw, 0.0, 0.95),
            (whooshes[(idx - 1) % 2], 0.01, 0.65),
            (subs[(idx - 1) % 2], 0.0, 0.25),
        ])
        mastered = master_stereo(
            mixed, max_s=0.52, fade_out=0.09, hp=44.0,
            low_shelf_hz=260.0, low_shelf_db=2.2, high_shelf_hz=7000.0, high_shelf_db=-2.0,
            width=1.24, drive=1.35,
        )
        out_path = OUT_DIR / f"itachi_neon_dash_{idx}.ogg"
        enc_ogg(mastered, out_path)
        ver = dec_stereo(out_path)
        m = analyze(ver)
        print(f"  {out_path.name:20s} dur={m['dur']:.2f}s sub+lo={m['sub_lo']:4.1f}% mid={m['mid']:4.1f}% pres={m['pres']:4.1f}% air={m['air']:4.1f}% crest={m['crest']:4.1f}dB")
        master_parts.extend([ver, gap])

    # 3. itachi_melee: razor tanto blade slash + weighty dark wind cut + sub impact
    for idx, take_num in enumerate(picks["tanto_melee"], start=1):
        raw = trim_stereo(dec_stereo(RAW_DIR / f"tanto_melee_{take_num}.mp3"), max_s=0.60, fade_out=0.08, thresh=0.025)
        mixed = mix_stereo([
            (raw, 0.0, 0.95),
            (whooshes[(idx - 1) % 2], 0.0, 0.80),
            (subs[(idx - 1) % 2], 0.0, 0.36),
        ])
        mastered = master_stereo(
            mixed, max_s=0.54, fade_out=0.08, hp=44.0,
            low_shelf_hz=260.0, low_shelf_db=2.6, high_shelf_hz=6800.0, high_shelf_db=-2.4,
            width=1.18, drive=1.42,
        )
        out_path = OUT_DIR / f"itachi_neon_melee_{idx}.ogg"
        enc_ogg(mastered, out_path)
        ver = dec_stereo(out_path)
        m = analyze(ver)
        print(f"  {out_path.name:20s} dur={m['dur']:.2f}s sub+lo={m['sub_lo']:4.1f}% mid={m['mid']:4.1f}% pres={m['pres']:4.1f}% air={m['air']:4.1f}% crest={m['crest']:4.1f}dB")
        master_parts.extend([ver, gap])

    # 4. itachi_ult: Tsukuyomi Sharingan eye-flare + colossal bass drop + rushing crow storm
    for idx, take_num in enumerate(picks["tsukuyomi_ult"], start=1):
        raw = trim_stereo(dec_stereo(RAW_DIR / f"tsukuyomi_ult_{take_num}.mp3"), max_s=2.35, fade_out=0.22, thresh=0.02)
        mixed = mix_stereo([
            (flashes[(idx - 1) % 2], 0.0, 0.86),
            (raw, 0.06, 1.00),
            (crows[(idx - 1) % 2], 0.14, 0.72),
            (whooshes[(idx - 1) % 2], 0.16, 0.55),
        ])
        mastered = master_stereo(
            mixed, max_s=2.15, fade_out=0.26, hp=36.0,
            low_shelf_hz=240.0, low_shelf_db=2.0, high_shelf_hz=6800.0, high_shelf_db=-2.4,
            width=1.26, drive=1.44,
        )
        out_path = OUT_DIR / f"itachi_neon_ult_{idx}.ogg"
        enc_ogg(mastered, out_path)
        ver = dec_stereo(out_path)
        m = analyze(ver)
        print(f"  {out_path.name:20s} dur={m['dur']:.2f}s sub+lo={m['sub_lo']:4.1f}% mid={m['mid']:4.1f}% pres={m['pres']:4.1f}% air={m['air']:4.1f}% crest={m['crest']:4.1f}dB")
        master_parts.extend([ver, gap])

    if master_parts:
        enc_wav(np.vstack(master_parts), AUDIT_DIR / "master_all.wav")
        print(f"Saved master audit strip: {AUDIT_DIR / 'master_all.wav'}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("cmd", choices=["fetch", "audit", "build", "all"])
    ap.add_argument("--picks", help="Optional JSON mapping src_name -> [take1, take2]")
    args = ap.parse_args()
    picks = json.loads(args.picks) if args.picks else None
    if args.cmd in ("fetch", "all"):
        fetch()
    if args.cmd in ("audit", "all"):
        audit_raw()
    if args.cmd in ("build", "all"):
        build(picks)


if __name__ == "__main__":
    main()
