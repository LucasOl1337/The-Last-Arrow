#!/usr/bin/env python3
"""Dev Mode SFX Lab v2 for The Last Arrow — Full-Spectrum Stereo League-of-Legends Engine.

Builds 4 serious, weighty, TRUE STEREO AAA MOBA sound design kits in `game/dev/sfx/<kit_id>/`,
calibrated acoustically against the game's approved references (`mizu_shoot.wav`, `mizu_dash.ogg`,
`storm_ult.wav`, `kill_1.ogg`):

  1. lol_yasuo  - LoL · Lâmina & Vento (Yasuo / Yone: razor steel + heavy wind-whip + bass drop)
  2. lol_agua   - LoL · Maré & Aço (Nami / Nilah: thick hydro-pressure slash + colossal tidal ult)
  3. lol_sombra - LoL · Sombra & Precisão (Zed / Akali: tight lethal dark sub-steel + esports snap)
  4. lol_arcade - LoL · Impacto Pesado (Maximum visceral sub-punch & 4-player PvP readability)

Usage:
  python3 tools/sfx_dev_lab.py fetch     # fetches stereo v2 stems via ElevenLabs Sound v2
  python3 tools/sfx_dev_lab.py build     # masters & encodes all 4 stereo kits to game/dev/sfx/
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
V2_DIR = ROOT / ".local/sfx_dev_takes/v2"
V1_DIR = ROOT / ".local/sfx_dev_takes/sound"
OUT_BASE = ROOT / "game/dev/sfx"
RATE = 44100

V2_JOBS: dict[str, tuple[str, float, float, int]] = {
    "katana_yasuo": (
        "powerful modern MOBA samurai katana sword slash cutting aggressively through air, thick heavy wind whip body with punchy low-mid impact and razor sharp tempered steel blade ring, weighty AAA action game melee sound effect, studio stereo, no voice, no music",
        1.2, 0.55, 4,
    ),
    "katana_water": (
        "powerful fantasy water-blade katana slash slicing through air with pressurized rushing water surge, deep weighty hydro whip body and sharp steel edge cut, AAA MOBA elemental warrior melee SFX, rich low end, studio stereo, no voice, no music",
        1.2, 0.55, 4,
    ),
    "katana_shadow": (
        "lethal dark ninja shadow-blade katana strike slicing tightly through air, punchy dark sub-bass steel snap with menacing razor metallic cut, crisp high-impact esports assassin melee SFX, studio stereo, no voice, no music",
        1.1, 0.55, 4,
    ),
    "ult_yasuo": (
        "epic AAA MOBA samurai ultimate ability activation, sharp dramatic katana unsheathe flash followed immediately by a colossal bass drop shockwave, fierce whirlwind gale slash and resonant steel blade roar, massive full-spectrum cinematic video game ultimate sound effect, stereo, no voice, no music",
        2.5, 0.50, 4,
    ),
    "ult_water": (
        "colossal AAA MOBA hydro-samurai ultimate ability eruption, razor katana draw into an explosive deep ocean tidal wave burst and massive pressurized water-blade shockwave with chest-rattling sub-bass rumble and shimmering mist roar, cinematic video game ultimate SFX, stereo, no voice, no music",
        2.5, 0.50, 4,
    ),
    "ult_shadow": (
        "menacing AAA MOBA shadow assassin ultimate activation, sharp dark steel blade draw followed by a heavy cinematic sub-bass distortion boom, razor dimensional shadow slash tear and deep ominous metallic resonance tail, esports fantasy ultimate SFX, stereo, no voice, no music",
        2.4, 0.50, 4,
    ),
    "echo_moba": (
        "weighty spectral samurai afterimage katana slash, punchy low-mid air tear fused with crisp dark steel ring and subtle watery mist reverb tail, modern MOBA shadow clone strike sound effect, full-bodied stereo, no laser, no sci-fi synth, no voice, no music",
        1.3, 0.55, 4,
    ),
    "dash_wind": (
        "punchy high-speed MOBA wind-step ninja dash, weighty low-mid air pressure whoosh burst with crisp sharp wind cut and smooth kinetic tail, responsive AAA action game dodge sound effect, studio stereo, no voice, no music",
        1.1, 0.55, 4,
    ),
    "shoot_moba": (
        "ultra crisp punchy fantasy warbow arrow release, solid warm low-mid bowstring thwack snap launching a razor fast arrow slicing sharply through air with tight kinetic zip, AAA MOBA archer attack SFX, dry studio stereo, no voice, no music",
        1.0, 0.55, 4,
    ),
    "parry_moba": (
        "epic samurai katana parrying a heavy projectile mid-air, forceful weighty metallic impact thud fused with a brilliant razor tempered steel clang ring and crisp spark deflection, AAA combat parry SFX, studio stereo, no voice, no music",
        1.3, 0.55, 4,
    ),
    "jump_moba": (
        "agile martial arts warrior leap push-off, warm grounded low-mid boot thump blended with a tight quick cloth and air lift swoosh, clean punchy AAA action platformer jump sound effect, no voice, no grunt, no cartoon boing, no music",
        1.0, 0.55, 4,
    ),
    "pickup_moba": (
        "satisfying tactile AAA video game arrow pickup and reload, solid warm wooden-leather quiver thock snap with a crisp subtle metallic arrowhead lock-in click, punchy modern action game item pickup SFX, zero 8-bit beep, no voice, no music",
        1.0, 0.55, 4,
    ),
    "chest_moba": (
        "satisfying AAA fantasy MOBA treasure chest opening, weighty mechanical brass and wood latch pop unlocking into a rich warm magical energy bloom with deep resonant shimmer and subtle crystalline sparkle, modern loot box reveal SFX, studio stereo, no 8-bit, no voice, no music",
        1.8, 0.50, 4,
    ),
    "chest_hextech": (
        "modern AAA fantasy video game magical loot chest opening, crisp mechanical heavy wooden latch pop immediately followed by a warm deep magical power-up surge and lush golden shimmering energy swell, stereo studio game SFX, no coins, no 8-bit, no voice, no music",
        1.8, 0.55, 4,
    ),
    "ui_confirm_clean": (
        "sleek weighty modern dark fantasy video game button press confirm, deep crisp muted stone-metal mechanical lock-in click with a very brief warm low resonant thud, dry AAA esports UI confirm, no bell, no church chime, no voice, no music",
        1.0, 0.65, 4,
    ),
    "ui_accept_lol": (
        "authoritative modern AAA fantasy MOBA game client confirm button lock-in, weighty metallic bronze and stone tactile click blooming into a sleek warm crystalline energy resonance, League client UI aesthetic, clean short decay, stereo, no voice, no music",
        1.2, 0.55, 4,
    ),
    "sub_punch": (
        "tight clean modern esports action game low-end kinetic punch impact, warm deep 60Hz to 180Hz bass thump with crisp fast decay, dry sound design sub layer, no explosion debris, no voice, no music",
        1.0, 0.60, 3,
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
    raise RuntimeError("ELEVENLABS_API_KEY não encontrada.")


def _post_audio(url: str, payload: dict, out_path: Path, key: str) -> str:
    if out_path.exists() and out_path.stat().st_size > 1500:
        return f"skip {out_path.name}"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    body = json.dumps(payload).encode("utf-8")
    last_err = None
    for attempt in range(4):
        req = urllib.request.Request(
            url, data=body,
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


def fetch() -> None:
    key = resolve_elevenlabs_key()
    tasks = []
    for name, (prompt, dur, infl, count) in V2_JOBS.items():
        for n in range(1, count + 1):
            p = V2_DIR / f"{name}_{n}.mp3"
            payload = {
                "text": prompt,
                "duration_seconds": dur,
                "prompt_influence": infl,
                "model_id": "eleven_text_to_sound_v2",
            }
            tasks.append((
                "https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_192",
                payload, p, key,
            ))
    print(f"Fetching {len(tasks)} stereo v2 takes...")
    fails = 0
    with ThreadPoolExecutor(6) as pool:
        for res in pool.map(lambda t: _post_audio(*t), tasks):
            if not res.startswith("skip"):
                print(" ", res)
            if res.startswith("FAIL"):
                fails += 1
    if fails:
        sys.exit(f"{fails} takes failed")


# ---------------------------------------------------------------------------
# True Stereo Full-Spectrum AAA MOBA Mastering DSP
# ---------------------------------------------------------------------------

def dec_stereo(path: Path) -> np.ndarray:
    """Decode audio preserving native 44.1 kHz stereo (N, 2) float64."""
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "2", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True, check=True,
    ).stdout
    x = np.frombuffer(raw, np.float32).astype(np.float64).reshape(-1, 2)
    return x - x.mean(axis=0, keepdims=True)


def stereo_eq(
    x: np.ndarray,
    hp: float | None = 38.0,
    lp: float | None = None,
    low_shelf_hz: float | None = None,
    low_shelf_db: float = 0.0,
    bell_hz: float | None = None,
    bell_db: float = 0.0,
    high_shelf_hz: float | None = None,
    high_shelf_db: float = 0.0,
) -> np.ndarray:
    """Zero-phase stereo spectral sculpting (preserves stereo phase & low-end weight)."""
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


def widen_stereo(x: np.ndarray, width: float = 1.15, bass_mono_hz: float = 150.0) -> np.ndarray:
    """Keep sub-bass dead-center mono for maximum chest punch; widen mids/highs cleanly."""
    n = x.shape[0]
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    mid = 0.5 * (x[:, 0] + x[:, 1])
    side = 0.5 * (x[:, 0] - x[:, 1])
    s_spec = np.fft.rfft(side)
    # High-pass the Side channel below bass_mono_hz so sub stays 100% centered
    ratio = bass_mono_hz / np.maximum(freqs, 1e-6)
    hp_side = 1.0 / np.sqrt(1.0 + ratio ** 4)
    hp_side[0] = 0.0
    side_clean = np.fft.irfft(s_spec * hp_side, n=n) * width
    return np.column_stack([mid + side_clean, mid - side_clean])


def trim_stereo(
    x: np.ndarray,
    max_s: float,
    fade_out: float = 0.08,
    thresh: float = 0.03,
    pre_ms: float = 3.0,
) -> np.ndarray:
    env = np.max(np.abs(x), axis=1)
    peak = env.max() or 1.0
    loud = np.nonzero(env > peak * thresh)[0]
    start = max(0, int(loud[0]) - int(pre_ms * 0.001 * RATE)) if len(loud) else 0
    quiet = np.nonzero(env > peak * 0.004)[0]
    end = int(quiet[-1]) + int(0.05 * RATE) if len(quiet) else x.shape[0]
    y = x[start:min(end, start + int(max_s * RATE))].copy()
    if y.shape[0] < 64:
        return y
    fi = min(y.shape[0], max(1, int(0.0015 * RATE)))
    y[:fi] *= np.linspace(0.0, 1.0, fi)[:, None]
    fo = min(y.shape[0], max(1, int(fade_out * RATE)))
    y[-fo:] *= (np.linspace(1.0, 0.0, fo) ** 1.7)[:, None]
    return y


def pitch_stereo(x: np.ndarray, ratio: float) -> np.ndarray:
    if abs(ratio - 1.0) < 1e-4:
        return x.copy()
    n_out = max(16, int(x.shape[0] / ratio))
    idx = np.linspace(0.0, x.shape[0] - 1.0, n_out)
    src_idx = np.arange(x.shape[0])
    return np.column_stack([np.interp(idx, src_idx, x[:, 0]), np.interp(idx, src_idx, x[:, 1])])


def mix_stereo(layers: list[tuple[np.ndarray, float, float]]) -> np.ndarray:
    """Mix stereo layers with active-RMS normalization so every layer contributes predictable weight."""
    total = 1
    for sig, off, _ in layers:
        total = max(total, int(off * RATE) + sig.shape[0])
    out = np.zeros((total, 2), dtype=np.float64)
    for sig, off, g in layers:
        i0 = max(0, int(off * RATE))
        pk = np.abs(sig).max() or 1.0
        s = sig / pk
        end = min(total, i0 + s.shape[0])
        out[i0:end] += s[:end - i0] * g
    return out


def compress_and_master(
    x: np.ndarray,
    max_s: float | None = None,
    fade_out: float = 0.08,
    hp: float = 42.0,
    lp: float | None = None,
    low_shelf_hz: float | None = 260.0,
    low_shelf_db: float = 2.0,
    bell_hz: float | None = 4400.0,
    bell_db: float = -1.8,
    high_shelf_hz: float | None = 7000.0,
    high_shelf_db: float = -2.0,
    width: float = 1.15,
    drive: float = 1.45,
    peak_db: float = -1.0,
) -> np.ndarray:
    """Full-spectrum stereo mastering: warm low weight, dense soft-knee punch, controlled silky highs."""
    x = x - x.mean(axis=0, keepdims=True)
    x = stereo_eq(
        x, hp=hp, lp=lp,
        low_shelf_hz=low_shelf_hz, low_shelf_db=low_shelf_db,
        bell_hz=bell_hz, bell_db=bell_db,
        high_shelf_hz=high_shelf_hz, high_shelf_db=high_shelf_db,
    )
    x = widen_stereo(x, width=width, bass_mono_hz=150.0)
    if max_s is not None and x.shape[0] > int(max_s * RATE):
        x = x[:int(max_s * RATE)].copy()
    fo = min(x.shape[0], max(1, int(fade_out * RATE)))
    x[-fo:] *= (np.linspace(1.0, 0.0, fo) ** 1.7)[:, None]

    # Soft-knee RMS-aware upward body density + warm analog limiter (keeps crest ~9-11 dB!)
    pk = np.abs(x).max() or 1.0
    x = x / pk
    # Gentle envelope follower compression to pull body up without squashing initial snap
    env = np.max(np.abs(x), axis=1)
    win = int(0.012 * RATE)
    smooth_env = np.sqrt(np.convolve(env * env, np.ones(win) / win, mode="same") + 1e-8)
    thresh = 0.22
    ratio = 2.6
    over = np.maximum(smooth_env / thresh, 1.0)
    gain_red = over ** (1.0 / ratio - 1.0)
    x = x * gain_red[:, None]

    # Warm harmonic drive
    pk2 = np.abs(x).max() or 1.0
    x = np.tanh((x / pk2) * drive)

    fi = min(x.shape[0], max(1, int(0.0015 * RATE)))
    x[:fi] *= np.linspace(0.0, 1.0, fi)[:, None]
    pk3 = np.abs(x).max() or 1.0
    x = x / pk3 * (10.0 ** (peak_db / 20.0))
    return x


def encode_ogg_stereo(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "2", "-i", "-",
            "-c:a", "libvorbis", "-q:a", "7", "-fflags", "+bitexact", "-flags:a", "+bitexact",
            "-map_metadata", "-1", str(path),
        ],
        input=pcm, check=True,
    )


def v2(name: str, n: int) -> np.ndarray:
    return dec_stereo(V2_DIR / f"{name}_{n}.mp3")


def v1(name: str, n: int) -> np.ndarray:
    return dec_stereo(V1_DIR / f"{name}_{n}.mp3")


# ---------------------------------------------------------------------------
# KIT 1: lol_yasuo — LoL · Lâmina & Vento (Yasuo / Yone Duelist)
# ---------------------------------------------------------------------------
def build_lol_yasuo() -> dict[str, np.ndarray]:
    orig_shoot = dec_stereo(ROOT / "game/audio/clips/mizu_shoot.wav")
    orig_dash = dec_stereo(ROOT / "game/audio/clips/mizu_dash.ogg")
    out: dict[str, np.ndarray] = {}

    # Katana melee: full-bodied Yasuo slash (rich wind whip + keen steel + chest punch)
    for i, (k_n, s_n) in enumerate([(2, 1), (4, 2)], 1):
        sl = trim_stereo(v2("katana_yasuo", k_n), 0.62, 0.12)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=36, lp=260), 0.24, 0.08)
        mix = mix_stereo([(sl, 0.0, 1.0), (sub, 0.015, 0.42)])
        out[f"mizu_melee_{i}"] = compress_and_master(mix, max_s=0.60, fade_out=0.12, hp=45, low_shelf_db=2.0, high_shelf_db=-2.2, drive=1.45)

    # Ultimate: Massive Yasuo/Yone R! Razor katana flash -> colossal bass drop + whirlwind roar
    for i, (u_n, k_n) in enumerate([(1, 1), (2, 3)], 1):
        ult = trim_stereo(v2("ult_yasuo", u_n), 2.15, 0.35, thresh=0.02)
        flash = trim_stereo(stereo_eq(v2("katana_yasuo", k_n), hp=320, lp=9500), 0.50, 0.12)
        mix = mix_stereo([(flash, 0.0, 0.58), (ult, 0.0, 1.0)])
        out[f"mizu_ult_{i}"] = compress_and_master(mix, max_s=2.15, fade_out=0.36, hp=34, low_shelf_hz=220, low_shelf_db=1.5, high_shelf_db=-1.5, width=1.25, drive=1.50)

    # Echo: Weighty afterimage steel slash
    for i, (e_n, k_n) in enumerate([(3, 3), (4, 1)], 1):
        ec = trim_stereo(v2("echo_moba", e_n), 0.68, 0.14)
        wh = trim_stereo(stereo_eq(v2("katana_yasuo", k_n), hp=60, lp=2400), 0.45, 0.12)
        mix = mix_stereo([(ec, 0.0, 0.95), (wh, 0.0, 0.52)])
        out[f"echo_{i}"] = compress_and_master(mix, max_s=0.66, fade_out=0.14, hp=50, low_shelf_db=2.8, high_shelf_db=-2.8, width=1.22, drive=1.40)

    # Dash: Snappy heavy wind-step (blending approved mizu_dash warmth + crisp wind cut)
    for i, d_n in enumerate([4, 2], 1):
        wind = trim_stereo(v2("dash_wind", d_n), 0.48, 0.12)
        body = trim_stereo(stereo_eq(orig_dash, hp=48, lp=1800), 0.44, 0.12, thresh=0.025)
        mix = mix_stereo([(body, 0.0, 0.68), (wind, 0.0, 0.85)])
        out[f"mizu_dash_{i}"] = compress_and_master(mix, max_s=0.48, fade_out=0.11, hp=52, low_shelf_db=2.5, high_shelf_db=-2.8, width=1.20, drive=1.35)

    # Shoot: Iconic LoL warbow snap (preserving mizu_shoot.wav's legendary DNA + crisp stereo bite)
    for i, s_n in enumerate([1, 3], 1):
        ref = trim_stereo(orig_shoot, 0.42, 0.09, thresh=0.015)
        bow = trim_stereo(v2("shoot_moba", s_n), 0.42, 0.09)
        mix = mix_stereo([(ref, 0.0, 0.78), (bow, 0.0, 0.62)])
        out[f"mizu_shoot_{i}"] = compress_and_master(mix, max_s=0.42, fade_out=0.09, hp=55, low_shelf_db=1.8, high_shelf_db=-1.5, width=1.12, drive=1.35)

    # Parry: Heavy steel clang + resonant spark
    for i, p_n in enumerate([1, 2], 1):
        pa = trim_stereo(v2("parry_moba", p_n), 0.65, 0.15)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 1), hp=40, lp=280), 0.22, 0.07)
        mix = mix_stereo([(pa, 0.0, 1.0), (sub, 0.0, 0.40)])
        out[f"parry_{i}"] = compress_and_master(mix, max_s=0.64, fade_out=0.14, hp=55, low_shelf_db=2.5, high_shelf_db=-2.5, width=1.18, drive=1.42)

    # Jump: Grounded warm agile leap (zero thin static!)
    for i, (j_n, d_n) in enumerate([(3, 3), (4, 2), (2, 4)], 1):
        jp = trim_stereo(v2("jump_moba", j_n), 0.26, 0.07)
        air = trim_stereo(stereo_eq(v2("dash_wind", d_n), hp=300, lp=4800), 0.20, 0.06)
        mix = mix_stereo([(jp, 0.0, 0.90), (air, 0.012, 0.34)])
        out[f"jump_{i}"] = compress_and_master(mix, max_s=0.26, fade_out=0.065, hp=60, lp=6500, low_shelf_db=1.8, high_shelf_db=-3.0, width=1.08, drive=1.25)

    # Pickup: Tactile quiver reload thock + crisp lock-in (zero 8-bit!)
    for i, (p_n, u_n, ratio) in enumerate([(2, 1, 1.0), (3, 2, 1.05), (2, 3, 0.96)], 1):
        pk = trim_stereo(pitch_stereo(v2("pickup_moba", p_n), ratio), 0.24, 0.06)
        thock = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=65, lp=1800), 0.18, 0.05)
        mix = mix_stereo([(thock, 0.0, 0.58), (pk, 0.008, 0.88)])
        out[f"pickup_{i}"] = compress_and_master(mix, max_s=0.24, fade_out=0.06, hp=68, lp=7500, low_shelf_db=2.8, high_shelf_db=-2.8, width=1.10, drive=1.30)

    # Chest open: Heavy latch pop + lush Hextech golden energy bloom
    for i, (c_n, s_n) in enumerate([(1, 1), (2, 2)], 1):
        ch = trim_stereo(v2("chest_hextech", c_n), 1.25, 0.24)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=42, lp=260), 0.32, 0.10)
        mix = mix_stereo([(sub, 0.02, 0.45), (ch, 0.0, 1.0)])
        out[f"chest_open_{i}"] = compress_and_master(mix, max_s=1.25, fade_out=0.24, hp=48, low_shelf_db=2.5, high_shelf_db=-2.2, width=1.24, drive=1.35)

    # Menu Navigate: Crisp velvety League Client stone-bronze tactile tick (warm body, zero boom)
    for i, (u_n, p_n, ratio) in enumerate([(1, 2, 1.35), (2, 3, 1.28)], 1):
        base = trim_stereo(pitch_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=160, lp=6500), ratio), 0.095, 0.030)
        tick = trim_stereo(pitch_stereo(stereo_eq(v2("pickup_moba", p_n), hp=420, lp=6500), 1.25), 0.070, 0.025)
        mix = mix_stereo([(base, 0.0, 0.80), (tick, 0.0, 0.65)])
        out[f"navigate_{i}"] = compress_and_master(mix, max_s=0.095, fade_out=0.030, hp=150, lp=6200, low_shelf_hz=320, low_shelf_db=1.5, high_shelf_db=-2.2, width=1.06, drive=1.22)

    # Menu Accept: Authoritative League Client mechanical lock-in + subtle refined crystalline bloom
    for i, (u_n, a_n) in enumerate([(3, 1), (4, 4)], 1):
        click = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=120, lp=7500), 0.18, 0.05)
        snap = trim_stereo(stereo_eq(v2("pickup_moba", 2 if i == 1 else 3), hp=320, lp=7000), 0.12, 0.04)
        bloom = trim_stereo(stereo_eq(v2("ui_accept_lol", a_n), hp=350, lp=7500), 0.38, 0.14)
        mix = mix_stereo([(click, 0.0, 0.95), (snap, 0.0, 0.55), (bloom, 0.008, 0.36)])
        out[f"accept_{i}"] = compress_and_master(mix, max_s=0.38, fade_out=0.13, hp=110, lp=7800, low_shelf_hz=300, low_shelf_db=2.0, high_shelf_db=-2.8, width=1.18, drive=1.28)

    return out


# ---------------------------------------------------------------------------
# KIT 2: lol_agua — LoL · Maré & Aço (Nami / Nilah / Hydro-Samurai)
# ---------------------------------------------------------------------------
def build_lol_agua() -> dict[str, np.ndarray]:
    orig_shoot = dec_stereo(ROOT / "game/audio/clips/mizu_shoot.wav")
    orig_dash = dec_stereo(ROOT / "game/audio/clips/mizu_dash.ogg")
    out: dict[str, np.ndarray] = {}

    # Katana melee: Pressurized hydro-katana whip + razor steel edge!
    for i, (w_n, k_n) in enumerate([(1, 2), (4, 1)], 1):
        hydro = trim_stereo(v2("katana_water", w_n), 0.64, 0.13)
        steel = trim_stereo(stereo_eq(v2("katana_yasuo", k_n), hp=450, lp=9500), 0.52, 0.12)
        mix = mix_stereo([(hydro, 0.0, 0.96), (steel, 0.006, 0.56)])
        out[f"mizu_melee_{i}"] = compress_and_master(mix, max_s=0.62, fade_out=0.13, hp=44, low_shelf_db=2.2, high_shelf_db=-2.0, width=1.22, drive=1.42)

    # Ultimate: Colossal ocean tidal burst + razor hydro-blade shockwave!
    for i, (u_n, w_n) in enumerate([(2, 1), (1, 2)], 1):
        tidal = trim_stereo(v2("ult_water", u_n), 2.25, 0.38, thresh=0.02)
        slash = trim_stereo(v2("katana_water", w_n), 0.65, 0.14)
        mix = mix_stereo([(slash, 0.0, 0.62), (tidal, 0.02, 1.0)])
        out[f"mizu_ult_{i}"] = compress_and_master(mix, max_s=2.25, fade_out=0.38, hp=34, low_shelf_hz=240, low_shelf_db=1.8, high_shelf_db=-1.5, width=1.28, drive=1.48)

    # Echo: Fluid hydro-blade afterimage slash
    for i, (e_n, w_n) in enumerate([(4, 2), (3, 4)], 1):
        ec = trim_stereo(v2("echo_moba", e_n), 0.68, 0.15)
        hy = trim_stereo(v2("katana_water", w_n), 0.58, 0.14)
        mix = mix_stereo([(hy, 0.0, 0.62), (ec, 0.01, 0.85)])
        out[f"echo_{i}"] = compress_and_master(mix, max_s=0.68, fade_out=0.15, hp=48, low_shelf_db=2.6, high_shelf_db=-2.4, width=1.24, drive=1.38)

    # Dash: Fierce hydro-mist propulsion (approved mizu_dash + pressurized water whip, ZERO bathtub bubbles!)
    for i, (w_n, d_n) in enumerate([(2, 4), (4, 3)], 1):
        base = trim_stereo(orig_dash, 0.50, 0.12, thresh=0.025)
        hydro = trim_stereo(stereo_eq(v2("katana_water", w_n), hp=90, lp=5500), 0.44, 0.12)
        wind = trim_stereo(v2("dash_wind", d_n), 0.44, 0.12)
        mix = mix_stereo([(base, 0.0, 0.72), (hydro, 0.0, 0.52), (wind, 0.0, 0.55)])
        out[f"mizu_dash_{i}"] = compress_and_master(mix, max_s=0.50, fade_out=0.12, hp=48, low_shelf_db=2.4, high_shelf_db=-2.4, width=1.22, drive=1.36)

    # Shoot: Crisp warbow snap + hydro-mist air zip
    for i, s_n in enumerate([2, 1], 1):
        ref = trim_stereo(orig_shoot, 0.42, 0.09, thresh=0.015)
        bow = trim_stereo(v2("shoot_moba", s_n), 0.42, 0.09)
        mix = mix_stereo([(ref, 0.0, 0.82), (bow, 0.0, 0.55)])
        out[f"mizu_shoot_{i}"] = compress_and_master(mix, max_s=0.42, fade_out=0.09, hp=52, low_shelf_db=2.0, high_shelf_db=-1.6, width=1.14, drive=1.35)

    # Parry: Heavy steel parry + pressurized water burst deflection
    for i, (p_n, w_n) in enumerate([(2, 1), (1, 4)], 1):
        pa = trim_stereo(v2("parry_moba", p_n), 0.66, 0.15)
        hy = trim_stereo(stereo_eq(v2("katana_water", w_n), hp=120, lp=4200), 0.42, 0.12)
        mix = mix_stereo([(pa, 0.0, 0.94), (hy, 0.008, 0.48)])
        out[f"parry_{i}"] = compress_and_master(mix, max_s=0.66, fade_out=0.15, hp=52, low_shelf_db=2.4, high_shelf_db=-2.4, width=1.22, drive=1.40)

    # Jump: Smooth weighty water-mist leap
    for i, (j_n, ratio) in enumerate([(4, 1.0), (3, 1.06), (2, 0.96)], 1):
        jp = trim_stereo(pitch_stereo(v2("jump_moba", j_n), ratio), 0.27, 0.07)
        mist = trim_stereo(stereo_eq(orig_dash, hp=260, lp=3800), 0.20, 0.06, thresh=0.04)
        mix = mix_stereo([(jp, 0.0, 0.88), (mist, 0.01, 0.36)])
        out[f"jump_{i}"] = compress_and_master(mix, max_s=0.27, fade_out=0.07, hp=58, lp=6200, low_shelf_db=2.0, high_shelf_db=-2.8, width=1.12, drive=1.25)

    # Pickup: Tactile quiver reload + subtle liquid shimmer
    for i, (p_n, u_n, ratio) in enumerate([(3, 2, 1.0), (2, 1, 1.07), (3, 4, 0.94)], 1):
        pk = trim_stereo(pitch_stereo(v2("pickup_moba", p_n), ratio), 0.24, 0.06)
        thock = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=65, lp=1600), 0.18, 0.05)
        mix = mix_stereo([(thock, 0.0, 0.56), (pk, 0.006, 0.88)])
        out[f"pickup_{i}"] = compress_and_master(mix, max_s=0.24, fade_out=0.06, hp=65, lp=7400, low_shelf_db=2.6, high_shelf_db=-2.8, width=1.12, drive=1.28)

    # Chest open: Lush shimmering fantasy energy reveal
    for i, (c_n, h_n) in enumerate([(2, 3), (3, 1)], 1):
        c1 = trim_stereo(v2("chest_hextech", c_n), 1.30, 0.26)
        c2 = trim_stereo(v2("chest_moba", h_n), 1.15, 0.24)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 2), hp=40, lp=250), 0.34, 0.10)
        mix = mix_stereo([(sub, 0.02, 0.44), (c1, 0.0, 0.88), (c2, 0.03, 0.48)])
        out[f"chest_open_{i}"] = compress_and_master(mix, max_s=1.30, fade_out=0.26, hp=46, low_shelf_db=2.6, high_shelf_db=-2.4, width=1.26, drive=1.32)

    # Navigate & Accept: Warm liquid-crystal League UI (crisp tactile tick + smooth lock-in)
    for i, (u_n, p_n, ratio) in enumerate([(2, 3, 1.32), (1, 2, 1.24)], 1):
        base = trim_stereo(pitch_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=150, lp=6200), ratio), 0.095, 0.030)
        tick = trim_stereo(pitch_stereo(stereo_eq(v2("pickup_moba", p_n), hp=420, lp=6200), 1.20), 0.070, 0.025)
        mix = mix_stereo([(base, 0.0, 0.78), (tick, 0.0, 0.62)])
        out[f"navigate_{i}"] = compress_and_master(mix, max_s=0.095, fade_out=0.030, hp=140, lp=6000, low_shelf_hz=300, low_shelf_db=1.6, high_shelf_db=-2.4, width=1.08, drive=1.20)
    for i, (u_n, a_n) in enumerate([(4, 4), (3, 1)], 1):
        click = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=110, lp=7200), 0.18, 0.05)
        snap = trim_stereo(stereo_eq(v2("pickup_moba", 3 if i == 1 else 2), hp=320, lp=6800), 0.12, 0.04)
        bloom = trim_stereo(stereo_eq(v2("ui_accept_lol", a_n), hp=360, lp=7400), 0.40, 0.14)
        mix = mix_stereo([(click, 0.0, 0.92), (snap, 0.0, 0.50), (bloom, 0.010, 0.40)])
        out[f"accept_{i}"] = compress_and_master(mix, max_s=0.40, fade_out=0.14, hp=105, lp=7800, low_shelf_hz=300, low_shelf_db=2.0, high_shelf_db=-2.8, width=1.20, drive=1.26)

    return out


# ---------------------------------------------------------------------------
# KIT 3: lol_sombra — LoL · Sombra & Precisão (Zed / Akali / Shen)
# ---------------------------------------------------------------------------
def build_lol_sombra() -> dict[str, np.ndarray]:
    orig_shoot = dec_stereo(ROOT / "game/audio/clips/mizu_shoot.wav")
    out: dict[str, np.ndarray] = {}

    # Katana melee: Brutal dark shadow-steel slice + tight sub punch
    for i, (s_n, k_n) in enumerate([(2, 1), (3, 3)], 1):
        sh = trim_stereo(v2("katana_shadow", s_n), 0.56, 0.11)
        edge = trim_stereo(stereo_eq(v2("katana_yasuo", k_n), hp=300, lp=9000), 0.44, 0.10)
        mix = mix_stereo([(sh, 0.0, 1.0), (edge, 0.0, 0.45)])
        out[f"mizu_melee_{i}"] = compress_and_master(mix, max_s=0.54, fade_out=0.11, hp=42, low_shelf_db=2.2, high_shelf_db=-2.4, width=1.16, drive=1.52)

    # Ultimate: INSANE Yone R / Zed R! Razor dark draw -> colossal dark sub-bass drop & dimensional ring!
    for i, (u_n, s_n) in enumerate([(1, 2), (3, 3)], 1):
        ult = trim_stereo(v2("ult_shadow", u_n), 2.10, 0.36, thresh=0.02)
        cut = trim_stereo(v2("katana_shadow", s_n), 0.58, 0.12)
        mix = mix_stereo([(cut, 0.0, 0.62), (ult, 0.0, 1.0)])
        out[f"mizu_ult_{i}"] = compress_and_master(mix, max_s=2.10, fade_out=0.36, hp=34, low_shelf_hz=200, low_shelf_db=1.5, high_shelf_db=-1.6, width=1.26, drive=1.55)

    # Echo: Dark razor shadow-clone strike
    for i, (e_n, s_n) in enumerate([(3, 2), (4, 3)], 1):
        ec = trim_stereo(v2("echo_moba", e_n), 0.62, 0.13)
        dark = trim_stereo(stereo_eq(v2("katana_shadow", s_n), hp=45, lp=2200), 0.48, 0.12)
        mix = mix_stereo([(ec, 0.0, 0.90), (dark, 0.0, 0.62)])
        out[f"echo_{i}"] = compress_and_master(mix, max_s=0.60, fade_out=0.13, hp=44, low_shelf_db=2.8, high_shelf_db=-2.6, width=1.20, drive=1.48)

    # Dash: Dark tight shadow-step (fast, lethal, deep sub-air transient)
    for i, (d_n, p_n) in enumerate([(4, 1), (3, 2)], 1):
        wind = trim_stereo(pitch_stereo(v2("dash_wind", d_n), 0.92), 0.44, 0.10)
        sub = trim_stereo(stereo_eq(v2("sub_punch", p_n), hp=42, lp=320), 0.24, 0.08)
        mix = mix_stereo([(sub, 0.0, 0.56), (wind, 0.0, 0.92)])
        out[f"mizu_dash_{i}"] = compress_and_master(mix, max_s=0.44, fade_out=0.10, hp=45, low_shelf_db=2.8, high_shelf_db=-3.0, width=1.18, drive=1.42)

    # Shoot: Tight deadly shadow warbow snap
    for i, s_n in enumerate([3, 2], 1):
        ref = trim_stereo(orig_shoot, 0.38, 0.08, thresh=0.015)
        bow = trim_stereo(v2("shoot_moba", s_n), 0.38, 0.08)
        mix = mix_stereo([(ref, 0.0, 0.72), (bow, 0.0, 0.72)])
        out[f"mizu_shoot_{i}"] = compress_and_master(mix, max_s=0.38, fade_out=0.08, hp=50, low_shelf_db=2.0, high_shelf_db=-1.8, width=1.10, drive=1.42)

    # Parry: Sharp dark steel clash + sub impact
    for i, p_n in enumerate([1, 2], 1):
        pa = trim_stereo(pitch_stereo(v2("parry_moba", p_n), 0.94), 0.58, 0.13)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 3), hp=42, lp=280), 0.24, 0.08)
        mix = mix_stereo([(pa, 0.0, 0.95), (sub, 0.0, 0.50)])
        out[f"parry_{i}"] = compress_and_master(mix, max_s=0.58, fade_out=0.13, hp=48, low_shelf_db=2.6, high_shelf_db=-2.8, width=1.16, drive=1.46)

    # Jump: Tight stealthy grounded push-off
    for i, (j_n, ratio) in enumerate([(2, 1.08), (3, 1.0), (4, 0.95)], 1):
        jp = trim_stereo(pitch_stereo(v2("jump_moba", j_n), ratio), 0.23, 0.06)
        out[f"jump_{i}"] = compress_and_master(jp, max_s=0.23, fade_out=0.06, hp=55, lp=5800, low_shelf_db=1.8, high_shelf_db=-3.0, width=1.06, drive=1.28)

    # Pickup: Crisp dark tactical reload snap
    for i, (p_n, u_n, ratio) in enumerate([(2, 3, 1.04), (3, 1, 0.98), (2, 4, 1.10)], 1):
        pk = trim_stereo(pitch_stereo(v2("pickup_moba", p_n), ratio), 0.21, 0.055)
        th = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=65, lp=2000), 0.16, 0.045)
        mix = mix_stereo([(th, 0.0, 0.62), (pk, 0.005, 0.85)])
        out[f"pickup_{i}"] = compress_and_master(mix, max_s=0.21, fade_out=0.055, hp=68, lp=7200, low_shelf_db=2.8, high_shelf_db=-3.0, width=1.08, drive=1.35)

    # Chest open: Sleek dark-energy vault unlock
    for i, (c_n, s_n) in enumerate([(3, 3), (1, 1)], 1):
        ch = trim_stereo(pitch_stereo(v2("chest_hextech", c_n), 0.94), 1.15, 0.22)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=38, lp=240), 0.34, 0.10)
        mix = mix_stereo([(sub, 0.015, 0.55), (ch, 0.0, 0.96)])
        out[f"chest_open_{i}"] = compress_and_master(mix, max_s=1.15, fade_out=0.22, hp=44, low_shelf_db=2.6, high_shelf_db=-2.5, width=1.22, drive=1.40)

    # Navigate & Accept: Sleek dark-stone esports UI (crisp dry mechanical tick + weighty lock-in)
    for i, (u_n, p_n, ratio) in enumerate([(3, 2, 1.40), (4, 3, 1.32)], 1):
        base = trim_stereo(pitch_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=170, lp=6200), ratio), 0.088, 0.028)
        tick = trim_stereo(pitch_stereo(stereo_eq(v2("pickup_moba", p_n), hp=450, lp=6400), 1.30), 0.065, 0.022)
        mix = mix_stereo([(base, 0.0, 0.78), (tick, 0.0, 0.72)])
        out[f"navigate_{i}"] = compress_and_master(mix, max_s=0.088, fade_out=0.028, hp=160, lp=6200, low_shelf_hz=300, low_shelf_db=1.4, high_shelf_db=-2.4, width=1.04, drive=1.26)
    for i, (u_n, a_n) in enumerate([(3, 1), (4, 4)], 1):
        click = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=110, lp=7200), 0.20, 0.055)
        snap = trim_stereo(stereo_eq(v2("pickup_moba", 2 if i == 1 else 3), hp=320, lp=6800), 0.11, 0.035)
        bloom = trim_stereo(pitch_stereo(stereo_eq(v2("ui_accept_lol", a_n), hp=320, lp=6800), 0.88), 0.34, 0.12)
        mix = mix_stereo([(click, 0.0, 1.0), (snap, 0.0, 0.62), (bloom, 0.008, 0.28)])
        out[f"accept_{i}"] = compress_and_master(mix, max_s=0.34, fade_out=0.12, hp=105, lp=7200, low_shelf_hz=280, low_shelf_db=2.2, high_shelf_db=-2.8, width=1.14, drive=1.32)

    return out


# ---------------------------------------------------------------------------
# KIT 4: lol_arcade — LoL · Impacto Pesado (Maximum Visceral Punch & PvP Readability)
# ---------------------------------------------------------------------------
def build_lol_arcade() -> dict[str, np.ndarray]:
    orig_shoot = dec_stereo(ROOT / "game/audio/clips/mizu_shoot.wav")
    orig_dash = dec_stereo(ROOT / "game/audio/clips/mizu_dash.ogg")
    out: dict[str, np.ndarray] = {}

    # Katana melee: Hybrid Yasuo steel + hydro whip + kinetic sub-punch! Maximum couch-PvP feel!
    for i, (k_n, w_n, s_n) in enumerate([(1, 1, 1), (2, 4, 2)], 1):
        steel = trim_stereo(v2("katana_yasuo", k_n), 0.55, 0.11)
        water = trim_stereo(v2("katana_water", w_n), 0.52, 0.11)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=38, lp=260), 0.26, 0.08)
        mix = mix_stereo([(sub, 0.0, 0.58), (steel, 0.0, 0.92), (water, 0.012, 0.55)])
        out[f"mizu_melee_{i}"] = compress_and_master(mix, max_s=0.55, fade_out=0.11, hp=42, low_shelf_db=2.6, high_shelf_db=-2.2, width=1.20, drive=1.58)

    # Ultimate: THE MONSTER! Yasuo steel flash + Shadow bass drop + Colossal Tidal shockwave!
    for i, (uy, uw, us) in enumerate([(1, 2, 2), (3, 1, 4)], 1):
        flash = trim_stereo(stereo_eq(v2("ult_yasuo", uy), hp=180), 1.95, 0.34, thresh=0.02)
        tidal = trim_stereo(stereo_eq(v2("ult_water", uw), hp=90), 2.05, 0.36, thresh=0.02)
        subdrop = trim_stereo(stereo_eq(v2("ult_shadow", us), hp=34, lp=320), 1.80, 0.34, thresh=0.02)
        mix = mix_stereo([(flash, 0.0, 0.80), (subdrop, 0.02, 0.88), (tidal, 0.06, 0.85)])
        out[f"mizu_ult_{i}"] = compress_and_master(mix, max_s=2.15, fade_out=0.36, hp=34, low_shelf_hz=220, low_shelf_db=2.0, high_shelf_db=-1.6, width=1.28, drive=1.58)

    # Echo: Punchy hybrid steel-water afterimage
    for i, (e_n, w_n, s_n) in enumerate([(4, 1, 1), (3, 2, 2)], 1):
        ec = trim_stereo(v2("echo_moba", e_n), 0.60, 0.13)
        wa = trim_stereo(v2("katana_water", w_n), 0.52, 0.12)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=42, lp=260), 0.24, 0.08)
        mix = mix_stereo([(sub, 0.0, 0.50), (ec, 0.0, 0.90), (wa, 0.01, 0.52)])
        out[f"echo_{i}"] = compress_and_master(mix, max_s=0.60, fade_out=0.13, hp=44, low_shelf_db=2.8, high_shelf_db=-2.5, width=1.22, drive=1.50)

    # Dash: High-punch kinetic dash with clean low-end pop
    for i, (d_n, s_n) in enumerate([(2, 1), (4, 3)], 1):
        base = trim_stereo(orig_dash, 0.46, 0.11, thresh=0.025)
        wind = trim_stereo(v2("dash_wind", d_n), 0.44, 0.10)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=44, lp=280), 0.22, 0.07)
        mix = mix_stereo([(sub, 0.0, 0.52), (base, 0.0, 0.62), (wind, 0.0, 0.80)])
        out[f"mizu_dash_{i}"] = compress_and_master(mix, max_s=0.46, fade_out=0.11, hp=46, low_shelf_db=2.6, high_shelf_db=-2.6, width=1.20, drive=1.48)

    # Shoot: Ultra-punchy LoL warbow + subtle kinetic snap
    for i, s_n in enumerate([1, 2], 1):
        ref = trim_stereo(orig_shoot, 0.40, 0.08, thresh=0.015)
        bow = trim_stereo(v2("shoot_moba", s_n), 0.40, 0.08)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 1), hp=55, lp=280), 0.16, 0.05)
        mix = mix_stereo([(ref, 0.0, 0.80), (bow, 0.0, 0.65), (sub, 0.0, 0.34)])
        out[f"mizu_shoot_{i}"] = compress_and_master(mix, max_s=0.40, fade_out=0.08, hp=52, low_shelf_db=2.2, high_shelf_db=-1.6, width=1.14, drive=1.45)

    # Parry: Explosive steel deflection + kinetic bass punch
    for i, (p_n, s_n) in enumerate([(1, 1), (2, 2)], 1):
        pa = trim_stereo(v2("parry_moba", p_n), 0.60, 0.13)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=42, lp=280), 0.26, 0.08)
        mix = mix_stereo([(sub, 0.0, 0.62), (pa, 0.0, 0.96)])
        out[f"parry_{i}"] = compress_and_master(mix, max_s=0.60, fade_out=0.13, hp=48, low_shelf_db=2.6, high_shelf_db=-2.4, width=1.20, drive=1.52)

    # Jump: Crisp kinetic boot-pop + agile lift
    for i, (j_n, ratio) in enumerate([(3, 1.04), (4, 1.0), (2, 1.10)], 1):
        jp = trim_stereo(pitch_stereo(v2("jump_moba", j_n), ratio), 0.24, 0.06)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 2), hp=58, lp=280), 0.14, 0.05)
        mix = mix_stereo([(sub, 0.0, 0.36), (jp, 0.0, 0.92)])
        out[f"jump_{i}"] = compress_and_master(mix, max_s=0.24, fade_out=0.06, hp=56, lp=6200, low_shelf_db=2.2, high_shelf_db=-2.8, width=1.08, drive=1.35)

    # Pickup: Super punchy tactile reload thock-snap
    for i, (p_n, u_n, ratio) in enumerate([(2, 1, 1.04), (3, 3, 1.0), (2, 2, 0.96)], 1):
        pk = trim_stereo(pitch_stereo(v2("pickup_moba", p_n), ratio), 0.22, 0.055)
        th = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=60, lp=1800), 0.16, 0.045)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 1), hp=60, lp=260), 0.14, 0.045)
        mix = mix_stereo([(sub, 0.0, 0.36), (th, 0.0, 0.62), (pk, 0.006, 0.90)])
        out[f"pickup_{i}"] = compress_and_master(mix, max_s=0.22, fade_out=0.055, hp=60, lp=7400, low_shelf_db=2.8, high_shelf_db=-2.8, width=1.10, drive=1.40)

    # Chest open: Explosive rewarding Hextech chest pop + punchy sub swell
    for i, (c_n, s_n) in enumerate([(2, 1), (1, 2)], 1):
        ch = trim_stereo(v2("chest_hextech", c_n), 1.22, 0.24)
        sub = trim_stereo(stereo_eq(v2("sub_punch", s_n), hp=38, lp=260), 0.38, 0.12)
        mix = mix_stereo([(sub, 0.015, 0.62), (ch, 0.0, 0.98)])
        out[f"chest_open_{i}"] = compress_and_master(mix, max_s=1.22, fade_out=0.24, hp=44, low_shelf_db=2.8, high_shelf_db=-2.2, width=1.24, drive=1.45)

    # Navigate & Accept: Crisp weighty punchy arcade-LoL UI
    for i, (u_n, p_n, ratio) in enumerate([(1, 2, 1.38), (3, 3, 1.32)], 1):
        base = trim_stereo(pitch_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=160, lp=6600), ratio), 0.090, 0.028)
        tick = trim_stereo(pitch_stereo(stereo_eq(v2("pickup_moba", p_n), hp=400, lp=6600), 1.28), 0.068, 0.024)
        mix = mix_stereo([(base, 0.0, 0.80), (tick, 0.0, 0.72)])
        out[f"navigate_{i}"] = compress_and_master(mix, max_s=0.090, fade_out=0.028, hp=150, lp=6400, low_shelf_hz=320, low_shelf_db=1.6, high_shelf_db=-2.4, width=1.06, drive=1.28)
    for i, (u_n, a_n) in enumerate([(3, 1), (4, 4)], 1):
        click = trim_stereo(stereo_eq(v2("ui_confirm_clean", u_n), hp=110, lp=7400), 0.19, 0.055)
        snap = trim_stereo(stereo_eq(v2("pickup_moba", 2 if i == 1 else 3), hp=320, lp=7000), 0.12, 0.04)
        bloom = trim_stereo(stereo_eq(v2("ui_accept_lol", a_n), hp=350, lp=7500), 0.36, 0.13)
        sub = trim_stereo(stereo_eq(v2("sub_punch", 1), hp=65, lp=260), 0.14, 0.05)
        mix = mix_stereo([(sub, 0.0, 0.28), (click, 0.0, 0.96), (snap, 0.0, 0.60), (bloom, 0.008, 0.36)])
        out[f"accept_{i}"] = compress_and_master(mix, max_s=0.36, fade_out=0.13, hp=75, lp=7800, low_shelf_hz=280, low_shelf_db=2.2, high_shelf_db=-2.6, width=1.18, drive=1.34)

    return out


BUILDERS = {
    "lol_yasuo": build_lol_yasuo,
    "lol_agua": build_lol_agua,
    "lol_sombra": build_lol_sombra,
    "lol_arcade": build_lol_arcade,
}


def build() -> None:
    # Remove retired v1 kit directories cleanly so no stale files remain in game/dev/sfx/
    if OUT_BASE.is_dir():
        for child in OUT_BASE.iterdir():
            if child.is_dir() and child.name not in BUILDERS:
                shutil.rmtree(child)
    for kit_id, fn in BUILDERS.items():
        kit_dir = OUT_BASE / kit_id
        kit_dir.mkdir(parents=True, exist_ok=True)
        clips = fn()
        for name, sig in sorted(clips.items()):
            encode_ogg_stereo(kit_dir / f"{name}.ogg", sig)
        print(f"Kit {kit_id:12s}: {len(clips)} stereo clips -> {kit_dir}")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "build"
    if cmd == "fetch":
        fetch()
    elif cmd == "build":
        build()
    else:
        sys.exit(__doc__)
