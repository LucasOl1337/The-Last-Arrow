#!/usr/bin/env python3
"""Dev Mode SFX Lab generator for The Last Arrow (Mizu + Core + UI).

Builds 4 distinct SFX design approaches in `game/dev/sfx/<kit_id>/`:
  1. camadas_lol   - Riot/LoL 3-layer multi-stem composition (isolated ElevenLabs stems + DSP carving)
  2. foley_puro    - Curated single-pass ElevenLabs Sound v2 organic foley + warm de-harsh mastering
  3. ionia_musical - Hybrid LoL Ionia (ElevenLabs foley + ElevenLabs Music API Japanese micro-stems)
  4. flow_cinema   - Google Flow Music (Lyria 4) isolated acoustic stems + cinematic ElevenLabs cores

Every cue is crafted with zero-latency transient trimming, anti-fatigue frequency
carving (de-harshing narrow 3.5-5.5 kHz spikes on spammed actions), consistent
perceptual loudness, and 2-3 variations per high-frequency action.

Usage:
  python3 tools/sfx_dev_lab.py fetch           # fetches raw ElevenLabs Sound v2 + Music stems
  python3 tools/sfx_dev_lab.py build           # masters & encodes all 4 dev kits to game/dev/sfx/
"""
from __future__ import annotations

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

ROOT = Path(__file__).resolve().parent.parent
TAKES = ROOT / ".local/sfx_dev_takes"
SOUND_DIR = TAKES / "sound"
MUSIC_DIR = TAKES / "music"
FLOW_SEG = TAKES / "flow_music/segments"
OUT_BASE = ROOT / "game/dev/sfx"
RATE = 44100

SOUND_JOBS: dict[str, tuple[str, float, float, int]] = {
    "stem_katana_shing": (
        "razor sharp Japanese katana steel blade unsheathing and ringing cleanly through air, bright keen tempered steel flash, close dry studio weapon foley, no voice, no music",
        0.65, 0.65, 4,
    ),
    "stem_katana_whoosh": (
        "fast razor steel samurai katana sword slashing furiously through air, tight wind whip cut with crisp metallic edge, dry studio foley, no voice, no music",
        0.60, 0.65, 4,
    ),
    "stem_water_slash": (
        "forceful sharp jet of cold water slicing cleanly through air with crisp pressurized spray splash, elemental hydro magic cut, close studio sound design, no voice, no music",
        0.85, 0.65, 4,
    ),
    "stem_water_surge": (
        "dramatic mystical tidal water wave erupting and swirling with shimmering crystalline water mist and deep kinetic whoosh, fantasy game ultimate sound effect, no voice, no music",
        1.30, 0.60, 4,
    ),
    "stem_sub_impact": (
        "tight cinematic sub-bass kinetic impact boom with clean deep punch and short decay, modern esports action game spell hit, dry studio sound design, no voice, no music",
        0.65, 0.65, 3,
    ),
    "stem_quiver_arrow": (
        "wooden arrow sliding cleanly into a leather quiver with a crisp light hardwood shaft click and subtle fletching brush, close dry archery foley, no voice, no music",
        0.55, 0.65, 4,
    ),
    "stem_chest_latch": (
        "ornate fantasy wooden treasure chest iron latch unlocking and lid popping open cleanly with crisp mechanical wood click, close dry studio foley, no voice, no music",
        0.65, 0.65, 4,
    ),
    "stem_parry_steel": (
        "sharp katana steel blade deflecting a flying metal arrowhead in mid-air, brilliant crisp metallic sword clash ring and quick spark zing, close dry weapon foley, no voice, no music",
        0.75, 0.65, 4,
    ),
    "stem_dash_air": (
        "fast agile ninja wind-step dash slicing through air with crisp rushing breeze and light water mist trail, clean kinetic game movement whoosh, no voice, no music",
        0.60, 0.65, 4,
    ),
    "stem_jump_step": (
        "agile martial artist light sandal push-off leap with subtle quick silk kimono air lift swoosh, crisp dry movement foley, no human voice, no grunt, no sigh, no music",
        0.55, 0.65, 4,
    ),
    "stem_ui_wood": (
        "sleek dark lacquered wooden tile soft tactile click, refined modern fantasy RPG menu hover tick, warm and crisp, very short, close dry studio recording, no voice, no music",
        0.50, 0.65, 4,
    ),
    "stem_ui_confirm": (
        "refined fantasy game menu confirm sound, warm lacquered wood tap blooming into a subtle crystalline water-glass harmonic tone, League of Legends client UI aesthetic, clean short decay, no voice, no music",
        0.65, 0.65, 4,
    ),
    "foley_melee": (
        "sharp authentic Japanese katana sword slash cutting swiftly through air with crisp tempered steel blade shing and clean whip cut, dry close samurai foley, no voice, no music",
        0.65, 0.65, 4,
    ),
    "foley_ult": (
        "epic Japanese samurai water-blade ultimate activation, sharp katana draw into an explosive hydro sword slash with crashing wave force and shimmering steel ring, high-budget MOBA champion ultimate SFX, no voice, no music",
        1.35, 0.60, 4,
    ),
    "foley_echo_clean": (
        "swift misty samurai katana slash slicing through cold rain and water spray with a delicate reverberant steel blade ring, organic wet sword cut foley, no synth, no laser, no sci-fi, no voice, no music",
        0.75, 0.65, 4,
    ),
    "foley_dash": (
        "agile samurai swift water-mist wind dash, crisp sweeping air burst with subtle fluid splash shimmer, responsive MOBA mobility skill SFX, no voice, no music",
        0.60, 0.65, 4,
    ),
    "foley_shoot": (
        "taut recurve wooden bowstring snapping sharply releasing a swift feathered arrow cutting clean through air, crisp dry League of Legends archery shot foley, no voice, no music",
        0.55, 0.65, 4,
    ),
    "foley_jump": (
        "light nimble ninja foot push-off and swift silk kimono air lift, clean unobtrusive action platformer jump foley, dry studio recording, no human voice, no grunt, no music",
        0.55, 0.65, 4,
    ),
    "foley_pickup": (
        "crisp tactile wooden arrow nock and quiver reload click with subtle warm wood knock, satisfying modern action game ammo pickup foley, no 8-bit synth beep, no voice, no music",
        0.55, 0.65, 4,
    ),
    "foley_chest": (
        "fantasy wooden chest metal clasp unlocking followed by a warm magical crystalline chime bloom, rewarding modern action RPG treasure open SFX, no 8-bit synth, no voice, no music",
        0.95, 0.60, 4,
    ),
    "foley_parry": (
        "crisp samurai katana parrying an arrow with a bright ringing steel deflection clang and quick spark zip, dry studio combat foley, no voice, no music",
        0.75, 0.65, 4,
    ),
    "foley_nav": (
        "subtle refined lacquered wood and stone tactile UI tick, sleek modern MOBA game menu hover sound, warm and unobtrusive, very short, no voice, no music",
        0.50, 0.65, 4,
    ),
    "foley_accept": (
        "crisp polished fantasy UI button confirm, solid tactile stone-wood click with gentle luminous chime resonance, modern MOBA client menu confirm, no voice, no music",
        0.65, 0.65, 4,
    ),
}

MUSIC_JOBS: dict[str, tuple[str, int]] = {
    "mus_koto_ult": (
        "dramatic Japanese Ionian fantasy stinger, single intense koto strum sweeping upward with breathy shakuhachi wind swell and shimmering water chimes, cinematic samurai ultimate motif, studio dry, no drums, no vocals",
        4000,
    ),
    "mus_koto_chest": (
        "magical radiant Japanese koto pentatonic upward arpeggio with sparkling water-bell chimes, rewarding fantasy treasure reveal stinger, bright crystalline decay, no drums, no vocals",
        3000,
    ),
    "mus_wood_ui": (
        "refined single warm Japanese wooden marimba and koto harmonic chord tap, elegant fantasy game menu confirmation chime, clean short decay, no drums, no vocals",
        3000,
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
    if out_path.exists() and out_path.stat().st_size > 1000:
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
            if len(data) < 500:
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
    for name, (prompt, dur, infl, count) in SOUND_JOBS.items():
        for n in range(1, count + 1):
            p = SOUND_DIR / f"{name}_{n}.mp3"
            payload = {
                "text": prompt,
                "duration_seconds": max(0.5, dur),
                "prompt_influence": infl,
                "model_id": "eleven_text_to_sound_v2",
            }
            tasks.append((
                "https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_192",
                payload, p, key,
            ))
    for name, (prompt, dur_ms) in MUSIC_JOBS.items():
        p = MUSIC_DIR / f"{name}.mp3"
        payload = {"prompt": prompt, "music_length_ms": dur_ms, "force_instrumental": True}
        tasks.append((
            "https://api.elevenlabs.io/v1/music?output_format=mp3_44100_192",
            payload, p, key,
        ))
    print(f"Fetching {len(tasks)} audio takes...")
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
# Studio DSP & Riot/LoL Multi-Layer Mastering Primitives
# ---------------------------------------------------------------------------

def dec(path: Path) -> np.ndarray:
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True, check=True,
    ).stdout
    x = np.frombuffer(raw, np.float32).astype(np.float64)
    return x - x.mean()


def fft_filter(
    x: np.ndarray,
    hp: float | None = None,
    lp: float | None = None,
    notch_hz: float | None = None,
    notch_db: float = -3.0,
    shelf_hz: float | None = None,
    shelf_db: float = 0.0,
) -> np.ndarray:
    """Zero-phase spectral sculpting: HP/LP + anti-fatigue de-harsh bell + warm/air shelf."""
    n = len(x)
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    gain = np.ones_like(freqs)
    if hp and hp > 0.0:
        ratio = hp / np.maximum(freqs, 1e-6)
        gain /= np.sqrt(1.0 + ratio ** 4)
        gain[0] = 0.0
    if lp and lp > 0.0:
        ratio = freqs / lp
        gain /= np.sqrt(1.0 + ratio ** 4)
    if notch_hz and notch_db != 0.0:
        # Broad Q=1.4 Gaussian bell in log-frequency space for smooth de-harshing
        log_dist = np.log2(np.maximum(freqs, 1.0) / notch_hz)
        bell = np.exp(-0.5 * (log_dist / 0.45) ** 2)
        gain *= 10.0 ** ((notch_db * bell) / 20.0)
    if shelf_hz and shelf_db != 0.0:
        sig = 1.0 / (1.0 + np.exp(-3.0 * np.log2(np.maximum(freqs, 1.0) / shelf_hz)))
        gain *= 10.0 ** ((shelf_db * sig) / 20.0)
    return np.fft.irfft(spec * gain, n=n)


def trim_zero_latency(
    x: np.ndarray,
    max_s: float,
    fade_out: float = 0.06,
    thresh: float = 0.035,
    pre_ms: float = 3.0,
    fade_in_ms: float = 1.5,
) -> np.ndarray:
    """Align transient onset to 0 ms gameplay feel while keeping clean attack & smooth tail."""
    env = np.abs(x)
    peak = env.max() or 1.0
    loud = np.nonzero(env > peak * thresh)[0]
    start = max(0, int(loud[0]) - int(pre_ms * 0.001 * RATE)) if len(loud) else 0
    quiet = np.nonzero(env > peak * 0.005)[0]
    end = int(quiet[-1]) + int(0.035 * RATE) if len(quiet) else len(x)
    x = x[start:min(end, start + int(max_s * RATE))].copy()
    if len(x) < 64:
        return x
    fi = min(len(x), max(1, int(fade_in_ms * 0.001 * RATE)))
    x[:fi] *= np.linspace(0.0, 1.0, fi)
    fo = min(len(x), max(1, int(fade_out * RATE)))
    x[-fo:] *= np.linspace(1.0, 0.0, fo) ** 1.8
    return x


def slice_window(x: np.ndarray, start_s: float, dur_s: float, fade_in: float = 0.006, fade_out: float = 0.08) -> np.ndarray:
    i0 = max(0, int(start_s * RATE))
    i1 = min(len(x), i0 + int(dur_s * RATE))
    y = x[i0:i1].copy()
    if len(y) < 32:
        return y
    fi = min(len(y), max(1, int(fade_in * RATE)))
    y[:fi] *= np.linspace(0.0, 1.0, fi)
    fo = min(len(y), max(1, int(fade_out * RATE)))
    y[-fo:] *= np.linspace(1.0, 0.0, fo) ** 1.8
    return y


def pitch_shift_linear(x: np.ndarray, ratio: float) -> np.ndarray:
    """Clean varispeed pitch shift for subtle organic variation or crispness."""
    if abs(ratio - 1.0) < 1e-4:
        return x.copy()
    n_out = max(16, int(len(x) / ratio))
    idx = np.linspace(0.0, len(x) - 1.0, n_out)
    return np.interp(idx, np.arange(len(x)), x)


def norm_rms(x: np.ndarray, target_rms: float = 0.18) -> np.ndarray:
    rms = np.sqrt(np.mean(x * x)) + 1e-9
    return x * (target_rms / rms)


def mix_layers(layers: list[tuple[np.ndarray, float, float]]) -> np.ndarray:
    """layers: list of (signal, offset_seconds, linear_gain)."""
    total = 1
    for sig, off, _ in layers:
        total = max(total, int(off * RATE) + len(sig))
    out = np.zeros(total, dtype=np.float64)
    for sig, off, g in layers:
        i0 = max(0, int(off * RATE))
        pk = np.abs(sig).max() or 1.0
        s = sig / pk
        end = min(total, i0 + len(s))
        out[i0:end] += s[:end - i0] * g
    return out


def master(
    x: np.ndarray,
    max_s: float | None = None,
    fade_out: float = 0.06,
    hp: float = 65.0,
    lp: float | None = None,
    deharsh_hz: float | None = 4200.0,
    deharsh_db: float = -2.5,
    shelf_hz: float | None = None,
    shelf_db: float = 0.0,
    drive: float = 1.15,
    peak_db: float = -1.0,
) -> np.ndarray:
    x = x - x.mean()
    x = fft_filter(x, hp=hp, lp=lp, notch_hz=deharsh_hz, notch_db=deharsh_db, shelf_hz=shelf_hz, shelf_db=shelf_db)
    if max_s is not None and len(x) > int(max_s * RATE):
        x = x[:int(max_s * RATE)].copy()
    fo = min(len(x), max(1, int(fade_out * RATE)))
    x[-fo:] *= np.linspace(1.0, 0.0, fo) ** 1.8
    if drive > 1.0:
        pk = np.abs(x).max() or 1.0
        x = np.tanh((x / pk) * drive)
    fi = min(len(x), max(1, int(0.0015 * RATE)))
    x[:fi] *= np.linspace(0.0, 1.0, fi)
    pk = np.abs(x).max() or 1.0
    x = x / pk * (10.0 ** (peak_db / 20.0))
    return x


def encode_ogg(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
            "-c:a", "libvorbis", "-q:a", "6", "-fflags", "+bitexact", "-flags:a", "+bitexact",
            "-map_metadata", "-1", str(path),
        ],
        input=pcm, check=True,
    )


def snd(name: str, n: int) -> np.ndarray:
    return dec(SOUND_DIR / f"{name}_{n}.mp3")


def mus(name: str) -> np.ndarray:
    return dec(MUSIC_DIR / f"{name}.mp3")


def flw(take: int, seg: int) -> np.ndarray:
    prefix = "flow_take1_traditional" if take == 1 else "flow_take2_cinematic"
    return dec(FLOW_SEG / f"{prefix}_seg{seg:02d}.mp3")


# ---------------------------------------------------------------------------
# KIT 1: camadas_lol — Riot/LoL 3-Layer Multi-Stem Composition
# (Core transient + Kinetic Body + Elemental Water/Steel Fantasy, EQ-carved)
# ---------------------------------------------------------------------------
def build_camadas_lol() -> dict[str, np.ndarray]:
    orig_shoot = dec(ROOT / "game/audio/clips/mizu_shoot.wav")
    out: dict[str, np.ndarray] = {}

    # 1. mizu_melee: Razor katana shing (core) + fast whoosh (body) + crisp cold water mist (fantasy)
    for i, (sh_n, wh_n, wt_n) in enumerate([(1, 2, 1), (2, 4, 3)], 1):
        shing = trim_zero_latency(fft_filter(snd("stem_katana_shing", sh_n), hp=1200, lp=12000), 0.36, 0.10)
        whoosh = trim_zero_latency(fft_filter(snd("stem_katana_whoosh", wh_n), hp=180, lp=5200), 0.34, 0.08)
        water = trim_zero_latency(fft_filter(snd("stem_water_slash", wt_n), hp=900, lp=9000), 0.38, 0.12)
        mix = mix_layers([(whoosh, 0.0, 0.92), (shing, 0.008, 0.78), (water, 0.032, 0.42)])
        out[f"mizu_melee_{i}"] = master(mix, max_s=0.40, fade_out=0.09, hp=140, deharsh_hz=4500, deharsh_db=-3.0, drive=1.22)

    # 2. mizu_ult: 2-phase LoL Champion Ultimate!
    # Phase A (0.00-0.16s): sharp katana draw flash; Phase B (0.13s+): sub punch + water surge + steel ring
    for i, (sh_n, sub_n, ws_n, sl_n) in enumerate([(1, 1, 1, 2), (3, 2, 3, 1)], 1):
        draw = trim_zero_latency(fft_filter(snd("stem_katana_shing", sh_n), hp=1100), 0.24, 0.07)
        sub = trim_zero_latency(fft_filter(snd("stem_sub_impact", sub_n), hp=38, lp=360), 0.48, 0.14)
        surge = trim_zero_latency(fft_filter(snd("stem_water_surge", ws_n), hp=140, lp=10500), 0.95, 0.24)
        cut = trim_zero_latency(fft_filter(snd("stem_katana_whoosh", sl_n), hp=300), 0.42, 0.10)
        mix = mix_layers([(draw, 0.0, 0.82), (sub, 0.11, 0.90), (cut, 0.12, 0.85), (surge, 0.13, 0.95)])
        out[f"mizu_ult_{i}"] = master(mix, max_s=1.12, fade_out=0.22, hp=42, deharsh_hz=4400, deharsh_db=-2.5, drive=1.25)

    # 3. echo: Spectral shadow water-katana follow-up (brighter airy steel + pressurized hydro spray)
    for i, (sh_n, wt_n) in enumerate([(4, 2), (2, 4)], 1):
        shing = pitch_shift_linear(trim_zero_latency(fft_filter(snd("stem_katana_shing", sh_n), hp=1500), 0.34, 0.10), 1.12)
        water = trim_zero_latency(fft_filter(snd("stem_water_slash", wt_n), hp=750, lp=9800), 0.44, 0.14)
        whoosh = trim_zero_latency(fft_filter(snd("stem_dash_air", 1 if i == 1 else 4), hp=500), 0.30, 0.10)
        mix = mix_layers([(shing, 0.0, 0.80), (whoosh, 0.01, 0.55), (water, 0.025, 0.85)])
        out[f"echo_{i}"] = master(mix, max_s=0.46, fade_out=0.12, hp=220, deharsh_hz=4800, deharsh_db=-3.0, drive=1.15)

    # 4. mizu_dash: Crisp ninja air-burst + subtle cold water mist trail
    for i, (d_n, w_n) in enumerate([(1, 3), (4, 1)], 1):
        air = trim_zero_latency(fft_filter(snd("stem_dash_air", d_n), hp=180, lp=8500), 0.34, 0.10)
        mist = trim_zero_latency(fft_filter(snd("stem_water_slash", w_n), hp=1400, lp=9200), 0.28, 0.10)
        mix = mix_layers([(air, 0.0, 0.95), (mist, 0.02, 0.34)])
        out[f"mizu_dash_{i}"] = master(mix, max_s=0.34, fade_out=0.09, hp=160, deharsh_hz=4200, deharsh_db=-2.5, drive=1.12)

    # 5. mizu_shoot: Preserve the iconic LoL bow snap DNA + fresh crisp foley arrow zip layer
    for i, f_n in enumerate([2, 1], 1):
        base = trim_zero_latency(orig_shoot, 0.28, 0.06, thresh=0.02)
        crisp = trim_zero_latency(fft_filter(snd("foley_shoot", f_n), hp=280, lp=10500), 0.28, 0.06)
        mix = mix_layers([(base, 0.0, 0.80), (crisp, 0.004, 0.55)])
        out[f"mizu_shoot_{i}"] = master(mix, max_s=0.28, fade_out=0.06, hp=150, deharsh_hz=4600, deharsh_db=-2.0, drive=1.18)

    # 6. jump: Ultra-tight dry sandal push-off + light kimono air flick (zero fatigue under spam!)
    for i, (s_n, f_n) in enumerate([(1, 1), (2, 2), (3, 3)], 1):
        step = trim_zero_latency(fft_filter(snd("stem_jump_step", s_n), hp=130, lp=4200), 0.16, 0.05)
        cloth = trim_zero_latency(fft_filter(snd("foley_jump", f_n), hp=320, lp=6800), 0.19, 0.06)
        mix = mix_layers([(step, 0.0, 0.65), (cloth, 0.008, 0.72)])
        out[f"jump_{i}"] = master(mix, max_s=0.20, fade_out=0.055, hp=130, lp=7000, deharsh_hz=3800, deharsh_db=-3.5, drive=1.08)

    # 7. pickup: Tactile wooden arrow into quiver + crisp warm wood knock (ZERO 8-bit beep!)
    for i, (q_n, p_n) in enumerate([(1, 1), (2, 2), (3, 3)], 1):
        quiv = trim_zero_latency(fft_filter(snd("stem_quiver_arrow", q_n), hp=260, lp=7800), 0.18, 0.05)
        knock = trim_zero_latency(fft_filter(snd("foley_pickup", p_n), hp=200, lp=6200), 0.16, 0.045)
        mix = mix_layers([(knock, 0.0, 0.78), (quiv, 0.015, 0.65)])
        out[f"pickup_{i}"] = master(mix, max_s=0.19, fade_out=0.05, hp=190, lp=7500, deharsh_hz=4000, deharsh_db=-3.5, drive=1.10)

    # 8. chest_open: Crisp wooden chest latch + luminous crystalline reward bloom
    for i, (l_n, c_n) in enumerate([(1, 2), (2, 3)], 1):
        latch = trim_zero_latency(fft_filter(snd("stem_chest_latch", l_n), hp=100, lp=7500), 0.24, 0.05)
        bloom = trim_zero_latency(fft_filter(snd("foley_chest", c_n), hp=320, lp=11000), 0.68, 0.16)
        mix = mix_layers([(latch, 0.0, 0.82), (bloom, 0.045, 0.88)])
        out[f"chest_open_{i}"] = master(mix, max_s=0.72, fade_out=0.15, hp=110, deharsh_hz=4600, deharsh_db=-2.5, drive=1.12)

    # 9. parry: Razor steel deflection clang + tight spark zing
    for i, (p1, p2) in enumerate([(1, 1), (2, 2)], 1):
        steel = trim_zero_latency(fft_filter(snd("stem_parry_steel", p1), hp=380), 0.42, 0.11)
        shing = trim_zero_latency(fft_filter(snd("stem_katana_shing", p2), hp=1400), 0.28, 0.08)
        mix = mix_layers([(steel, 0.0, 0.95), (shing, 0.012, 0.42)])
        out[f"parry_{i}"] = master(mix, max_s=0.44, fade_out=0.11, hp=280, deharsh_hz=5000, deharsh_db=-3.0, drive=1.18)

    # 10. navigate: Velvety lacquered wood tick (short, warm, zero harshness)
    for i, (w_n, n_n) in enumerate([(1, 1), (2, 2)], 1):
        w = trim_zero_latency(fft_filter(snd("stem_ui_wood", w_n), hp=180, lp=5800), 0.085, 0.028)
        n = trim_zero_latency(fft_filter(snd("foley_nav", n_n), hp=150, lp=5200), 0.085, 0.028)
        mix = mix_layers([(w, 0.0, 0.72), (n, 0.0, 0.50)])
        out[f"navigate_{i}"] = master(mix, max_s=0.09, fade_out=0.028, hp=160, lp=5800, deharsh_hz=3600, deharsh_db=-3.0, drive=1.05)

    # 11. accept: Tactile wood click + crystalline water-glass LoL client bloom
    for i, (w_n, c_n) in enumerate([(1, 1), (3, 2)], 1):
        w = trim_zero_latency(fft_filter(snd("stem_ui_wood", w_n), hp=180, lp=6000), 0.09, 0.03)
        c = trim_zero_latency(fft_filter(snd("stem_ui_confirm", c_n), hp=160, lp=9500), 0.36, 0.10)
        mix = mix_layers([(w, 0.0, 0.50), (c, 0.008, 0.92)])
        out[f"accept_{i}"] = master(mix, max_s=0.38, fade_out=0.10, hp=150, deharsh_hz=4400, deharsh_db=-2.5, drive=1.08)

    return out


# ---------------------------------------------------------------------------
# KIT 2: foley_puro — Curated Single-Pass Organic Foley + Warm De-Harsh Mastering
# (Zero multi-stem layering; tests pure high-craft acoustic AI foley + ear curation)
# ---------------------------------------------------------------------------
def build_foley_puro() -> dict[str, np.ndarray]:
    out: dict[str, np.ndarray] = {}
    specs = {
        "mizu_melee": ([("foley_melee", 2), ("foley_melee", 1)], 0.42, 0.09, 150, 11000, -2.5),
        "mizu_ult":   ([("foley_ult", 1), ("foley_ult", 2)],     1.18, 0.22,  55, 11500, -2.0),
        "echo":       ([("foley_echo_clean", 1), ("foley_echo_clean", 2)], 0.50, 0.12, 180, 10500, -2.5),
        "mizu_dash":  ([("foley_dash", 2), ("foley_dash", 1)],   0.36, 0.09, 160,  9000, -2.5),
        "mizu_shoot": ([("foley_shoot", 2), ("foley_shoot", 3)], 0.30, 0.07, 160, 10500, -2.0),
        "jump":       ([("foley_jump", 1), ("foley_jump", 2), ("foley_jump", 3)], 0.20, 0.055, 140, 7200, -3.5),
        "pickup":     ([("foley_pickup", 1), ("foley_pickup", 2), ("foley_pickup", 3)], 0.19, 0.05, 180, 7500, -3.5),
        "chest_open": ([("foley_chest", 2), ("foley_chest", 3)], 0.78, 0.16, 110, 11000, -2.5),
        "parry":      ([("foley_parry", 1), ("foley_parry", 2)], 0.44, 0.11, 260, 11000, -3.0),
        "navigate":   ([("foley_nav", 1), ("foley_nav", 2)],     0.095, 0.03, 150, 5600, -3.0),
        "accept":     ([("foley_accept", 1), ("foley_accept", 3)], 0.38, 0.10, 150, 9500, -2.5),
    }
    for cue, (picks, dur, fade, hp, lp, deharsh) in specs.items():
        for i, (stem_name, take_n) in enumerate(picks, 1):
            raw = trim_zero_latency(snd(stem_name, take_n), dur, fade, thresh=0.03)
            out[f"{cue}_{i}"] = master(
                raw, max_s=dur, fade_out=fade, hp=hp, lp=lp,
                deharsh_hz=4300, deharsh_db=deharsh, shelf_hz=2500, shelf_db=-1.0, drive=1.12,
            )
    return out


# ---------------------------------------------------------------------------
# KIT 3: ionia_musical — Hybrid LoL Ionia / Spirit Blossom
# (ElevenLabs Foley + ElevenLabs Music API Japanese koto/shakuhachi/chime micro-stems)
# ---------------------------------------------------------------------------
def build_ionia_musical() -> dict[str, np.ndarray]:
    koto_ult = mus("mus_koto_ult")
    koto_chest = mus("mus_koto_chest")
    wood_ui = mus("mus_wood_ui")
    orig_shoot = dec(ROOT / "game/audio/clips/mizu_shoot.wav")
    out: dict[str, np.ndarray] = {}

    # 1. mizu_melee: Razor katana slash + subtle glassy koto-water air harmonic tail
    koto_spark = slice_window(fft_filter(koto_ult, hp=1400, lp=9500), 0.15, 0.28, 0.004, 0.12)
    for i, (m_n, w_n) in enumerate([(2, 1), (4, 2)], 1):
        slash = trim_zero_latency(snd("foley_melee", m_n), 0.36, 0.09)
        water = trim_zero_latency(fft_filter(snd("stem_water_slash", w_n), hp=1100, lp=9000), 0.32, 0.10)
        k = pitch_shift_linear(koto_spark, 1.0 if i == 1 else 1.08)
        mix = mix_layers([(slash, 0.0, 0.92), (water, 0.02, 0.36), (k, 0.015, 0.30)])
        out[f"mizu_melee_{i}"] = master(mix, max_s=0.42, fade_out=0.10, hp=140, deharsh_hz=4600, deharsh_db=-2.8, drive=1.18)

    # 2. mizu_ult: EPIC Ionian Spirit Blossom Ultimate!
    # Katana unsheathe + ElevenLabs Music koto upward strum & shakuhachi swell + sub impact + tidal water burst!
    for i, (sh_n, sub_n, ws_n, mus_off) in enumerate([(1, 1, 1, 0.05), (4, 2, 2, 0.25)], 1):
        draw = trim_zero_latency(snd("stem_katana_shing", sh_n), 0.26, 0.07)
        koto_sw = slice_window(fft_filter(koto_ult, hp=220, lp=10500), mus_off, 1.05, 0.012, 0.28)
        sub = trim_zero_latency(fft_filter(snd("stem_sub_impact", sub_n), hp=38, lp=320), 0.45, 0.14)
        surge = trim_zero_latency(fft_filter(snd("stem_water_surge", ws_n), hp=180, lp=9500), 0.90, 0.24)
        mix = mix_layers([(draw, 0.0, 0.78), (koto_sw, 0.02, 0.88), (sub, 0.14, 0.85), (surge, 0.15, 0.78)])
        out[f"mizu_ult_{i}"] = master(mix, max_s=1.20, fade_out=0.26, hp=42, deharsh_hz=4500, deharsh_db=-2.2, drive=1.20)

    # 3. echo: Spectral shadow slash + shimmering water-bell harmonic bloom from ElevenLabs Music
    for i, (e_n, m_off) in enumerate([(1, 0.05), (3, 0.45)], 1):
        slash = trim_zero_latency(snd("foley_echo_clean", e_n), 0.42, 0.12)
        shimmer = slice_window(fft_filter(koto_chest, hp=1200, lp=10500), m_off, 0.44, 0.008, 0.16)
        mix = mix_layers([(slash, 0.0, 0.85), (shimmer, 0.02, 0.56)])
        out[f"echo_{i}"] = master(mix, max_s=0.52, fade_out=0.14, hp=180, deharsh_hz=4800, deharsh_db=-2.8, drive=1.12)

    # 4. mizu_dash: Fluid water-wind sweep + delicate breezy chime sparkle
    for i, (d_n, m_off) in enumerate([(2, 0.20), (3, 0.65)], 1):
        dash = trim_zero_latency(snd("foley_dash", d_n), 0.34, 0.09)
        air_ch = slice_window(fft_filter(koto_chest, hp=1800, lp=9500), m_off, 0.26, 0.01, 0.10)
        mix = mix_layers([(dash, 0.0, 0.92), (air_ch, 0.02, 0.28)])
        out[f"mizu_dash_{i}"] = master(mix, max_s=0.35, fade_out=0.09, hp=160, deharsh_hz=4400, deharsh_db=-2.5, drive=1.10)

    # 5. mizu_shoot: LoL archery release + subtle Ionian plucked string sheen
    for i, (f_n, pitch) in enumerate([(2, 1.0), (1, 1.04)], 1):
        base = trim_zero_latency(orig_shoot, 0.28, 0.06, thresh=0.02)
        bow = trim_zero_latency(snd("foley_shoot", f_n), 0.26, 0.06)
        pluck = pitch_shift_linear(slice_window(fft_filter(wood_ui, hp=600, lp=8500), 0.04, 0.16, 0.002, 0.07), pitch)
        mix = mix_layers([(base, 0.0, 0.78), (bow, 0.0, 0.45), (pluck, 0.005, 0.25)])
        out[f"mizu_shoot_{i}"] = master(mix, max_s=0.28, fade_out=0.06, hp=150, deharsh_hz=4500, deharsh_db=-2.2, drive=1.15)

    # 6. jump: Nimble kimono air lift + soft wooden marimba whisper
    for i, (j_n, ratio) in enumerate([(1, 1.0), (2, 1.06), (4, 0.95)], 1):
        j = trim_zero_latency(snd("foley_jump", j_n), 0.19, 0.055)
        tap = pitch_shift_linear(slice_window(fft_filter(wood_ui, hp=300, lp=4200), 0.04, 0.09, 0.002, 0.04), ratio)
        mix = mix_layers([(j, 0.0, 0.85), (tap, 0.0, 0.24)])
        out[f"jump_{i}"] = master(mix, max_s=0.20, fade_out=0.055, hp=140, lp=7000, deharsh_hz=3800, deharsh_db=-3.5, drive=1.06)

    # 7. pickup: Crisp quiver wood click + warm pentatonic marimba/koto note (zero 8-bit!)
    for i, (q_n, off, ratio) in enumerate([(1, 0.04, 1.0), (2, 0.04, 1.12), (3, 0.04, 1.25)], 1):
        q = trim_zero_latency(snd("stem_quiver_arrow", q_n), 0.16, 0.045)
        note = pitch_shift_linear(slice_window(fft_filter(wood_ui, hp=450, lp=7200), off, 0.15, 0.002, 0.06), ratio)
        mix = mix_layers([(q, 0.0, 0.75), (note, 0.014, 0.58)])
        out[f"pickup_{i}"] = master(mix, max_s=0.19, fade_out=0.055, hp=180, lp=7800, deharsh_hz=4000, deharsh_db=-3.2, drive=1.08)

    # 8. chest_open: Chest latch + radiant ElevenLabs Music koto & water-bell arpeggio!
    for i, (l_n, m_off) in enumerate([(1, 0.02), (2, 0.35)], 1):
        latch = trim_zero_latency(snd("stem_chest_latch", l_n), 0.22, 0.05)
        arp = slice_window(fft_filter(koto_chest, hp=260, lp=11000), m_off, 0.82, 0.008, 0.22)
        mix = mix_layers([(latch, 0.0, 0.75), (arp, 0.04, 0.95)])
        out[f"chest_open_{i}"] = master(mix, max_s=0.88, fade_out=0.20, hp=120, deharsh_hz=4800, deharsh_db=-2.2, drive=1.10)

    # 9. parry: Steel clash + bright shimmering bell ring
    for i, (p_n, m_off) in enumerate([(1, 0.10), (3, 0.55)], 1):
        steel = trim_zero_latency(snd("stem_parry_steel", p_n), 0.40, 0.10)
        bell = slice_window(fft_filter(koto_chest, hp=1600, lp=11000), m_off, 0.32, 0.003, 0.12)
        mix = mix_layers([(steel, 0.0, 0.90), (bell, 0.008, 0.45)])
        out[f"parry_{i}"] = master(mix, max_s=0.45, fade_out=0.12, hp=260, deharsh_hz=5000, deharsh_db=-2.8, drive=1.15)

    # 10. navigate: Sleek warm marimba/wood harmonic micro-tap
    for i, ratio in enumerate([1.0, 1.07], 1):
        w = trim_zero_latency(snd("stem_ui_wood", i), 0.08, 0.025)
        m = pitch_shift_linear(slice_window(fft_filter(wood_ui, hp=240, lp=6000), 0.04, 0.085, 0.0015, 0.035), ratio)
        mix = mix_layers([(w, 0.0, 0.65), (m, 0.0, 0.55)])
        out[f"navigate_{i}"] = master(mix, max_s=0.09, fade_out=0.028, hp=170, lp=6200, deharsh_hz=3800, deharsh_db=-2.8, drive=1.04)

    # 11. accept: Warm wooden koto harmonic chord bloom (pure Ionia UI!)
    for i, (c_n, ratio) in enumerate([(1, 1.0), (3, 1.06)], 1):
        click = trim_zero_latency(snd("stem_ui_confirm", c_n), 0.32, 0.09)
        chord = pitch_shift_linear(slice_window(fft_filter(wood_ui, hp=220, lp=9200), 0.03, 0.42, 0.004, 0.14), ratio)
        mix = mix_layers([(click, 0.0, 0.62), (chord, 0.006, 0.88)])
        out[f"accept_{i}"] = master(mix, max_s=0.44, fade_out=0.12, hp=150, deharsh_hz=4500, deharsh_db=-2.2, drive=1.06)

    return out


# ---------------------------------------------------------------------------
# KIT 4: flow_cinema — Google Flow Music (Lyria 4) Stems + Cinematic ElevenLabs Cores
# (Real Google Flow Music hyoshigi, taiko, koto, wind chimes & shakuhachi!)
# ---------------------------------------------------------------------------
def build_flow_cinema() -> dict[str, np.ndarray]:
    # Curated Google Flow Music (Lyria 4) isolated hits we audited by ear:
    f_hyoshigi_1 = trim_zero_latency(flw(1, 0), 0.32, 0.08)   # crisp Japanese wood clack
    f_hyoshigi_2 = trim_zero_latency(flw(1, 1), 0.26, 0.07)   # sharper wood clack
    f_chime_1    = trim_zero_latency(flw(1, 2), 0.65, 0.18)   # shimmering water chime
    f_koto_1     = trim_zero_latency(flw(1, 6), 0.95, 0.22)   # delicate koto water-drop arpeggio
    f_koto_2     = trim_zero_latency(flw(1, 8), 0.95, 0.22)   # second koto arpeggio
    f_taiko_1    = trim_zero_latency(flw(2, 3), 0.48, 0.14)   # deep studio taiko sub hit
    f_chime_2    = trim_zero_latency(flw(2, 5), 0.42, 0.12)   # crystalline chime sparkle
    f_windchime  = trim_zero_latency(flw(2, 1), 0.62, 0.16)   # shimmering wind chimes
    f_epic_ult   = trim_zero_latency(flw(2, 10), 1.25, 0.28)  # breathy shakuhachi + massive taiko boom!
    orig_shoot   = dec(ROOT / "game/audio/clips/mizu_shoot.wav")
    out: dict[str, np.ndarray] = {}

    # 1. mizu_melee: Cinematic razor katana + subtle Flow Music hyoshigi snap & steel chime edge
    for i, (m_n, hy) in enumerate([(2, f_hyoshigi_1), (4, f_hyoshigi_2)], 1):
        slash = trim_zero_latency(snd("foley_melee", m_n), 0.38, 0.09)
        wh = trim_zero_latency(snd("stem_katana_whoosh", 1 if i == 1 else 4), 0.34, 0.08)
        snap = fft_filter(hy, hp=600, lp=6500)
        mix = mix_layers([(slash, 0.0, 0.88), (wh, 0.008, 0.55), (snap, 0.0, 0.32)])
        out[f"mizu_melee_{i}"] = master(mix, max_s=0.42, fade_out=0.09, hp=120, deharsh_hz=4500, deharsh_db=-2.8, drive=1.22)

    # 2. mizu_ult: SHOWSTOPPER! Katana unsheathe + Google Flow Music shakuhachi/taiko boom + tidal water crash!
    for i, (sh_n, ws_n, ratio) in enumerate([(1, 1, 1.0), (2, 3, 1.05)], 1):
        draw = trim_zero_latency(snd("stem_katana_shing", sh_n), 0.25, 0.07)
        flow_boom = pitch_shift_linear(fft_filter(f_epic_ult, hp=40, lp=10500), ratio)
        surge = trim_zero_latency(fft_filter(snd("stem_water_surge", ws_n), hp=220, lp=10000), 0.92, 0.24)
        mix = mix_layers([(draw, 0.0, 0.80), (flow_boom, 0.06, 0.96), (surge, 0.14, 0.75)])
        out[f"mizu_ult_{i}"] = master(mix, max_s=1.25, fade_out=0.26, hp=40, deharsh_hz=4400, deharsh_db=-2.0, drive=1.22)

    # 3. echo: Spectral wet katana cut + Google Flow Music crystalline wind chimes!
    for i, (e_n, ch) in enumerate([(1, f_windchime), (2, f_chime_1)], 1):
        cut = trim_zero_latency(snd("foley_echo_clean", e_n), 0.42, 0.11)
        sparkle = fft_filter(ch, hp=1100, lp=11000)
        mix = mix_layers([(cut, 0.0, 0.85), (sparkle, 0.015, 0.52)])
        out[f"echo_{i}"] = master(mix, max_s=0.52, fade_out=0.14, hp=170, deharsh_hz=4800, deharsh_db=-2.8, drive=1.14)

    # 4. mizu_dash: Sweeping wind-water dash + subtle deep Flow taiko air-thump + mist chime
    for i, (d_n, ch) in enumerate([(2, f_chime_2), (3, f_chime_1)], 1):
        dash = trim_zero_latency(snd("foley_dash", d_n), 0.35, 0.09)
        thump = slice_window(fft_filter(f_taiko_1, hp=45, lp=260), 0.0, 0.14, 0.002, 0.06)
        shimmer = slice_window(fft_filter(ch, hp=1600, lp=9500), 0.0, 0.24, 0.005, 0.10)
        mix = mix_layers([(thump, 0.0, 0.38), (dash, 0.0, 0.92), (shimmer, 0.025, 0.24)])
        out[f"mizu_dash_{i}"] = master(mix, max_s=0.36, fade_out=0.09, hp=65, deharsh_hz=4300, deharsh_db=-2.5, drive=1.15)

    # 5. mizu_shoot: Crisp LoL bow release + tight Flow Music hyoshigi wooden transient bite!
    for i, (f_n, hy) in enumerate([(2, f_hyoshigi_2), (3, f_hyoshigi_1)], 1):
        base = trim_zero_latency(orig_shoot, 0.28, 0.06, thresh=0.02)
        bow = trim_zero_latency(snd("foley_shoot", f_n), 0.26, 0.06)
        wood = slice_window(fft_filter(hy, hp=500, lp=6000), 0.0, 0.09, 0.001, 0.03)
        mix = mix_layers([(base, 0.0, 0.78), (bow, 0.0, 0.45), (wood, 0.0, 0.26)])
        out[f"mizu_shoot_{i}"] = master(mix, max_s=0.28, fade_out=0.06, hp=140, deharsh_hz=4500, deharsh_db=-2.2, drive=1.18)

    # 6. jump: Agile cloth push-off + ultra-light Flow Music muted taiko body pulse
    for i, (j_n, ratio) in enumerate([(1, 1.15), (2, 1.25), (3, 1.08)], 1):
        j = trim_zero_latency(snd("foley_jump", j_n), 0.19, 0.055)
        pulse = pitch_shift_linear(slice_window(fft_filter(f_taiko_1, hp=85, lp=360), 0.0, 0.10, 0.002, 0.045), ratio)
        mix = mix_layers([(pulse, 0.0, 0.36), (j, 0.004, 0.86)])
        out[f"jump_{i}"] = master(mix, max_s=0.20, fade_out=0.055, hp=95, lp=7000, deharsh_hz=3800, deharsh_db=-3.5, drive=1.08)

    # 7. pickup: Tactile Flow Music hyoshigi bamboo-wood clack + arrow quiver + subtle chime glint!
    for i, (q_n, hy, ratio) in enumerate([(1, f_hyoshigi_2, 1.10), (2, f_hyoshigi_1, 1.18), (3, f_hyoshigi_2, 1.26)], 1):
        q = trim_zero_latency(snd("stem_quiver_arrow", q_n), 0.16, 0.045)
        wood = pitch_shift_linear(slice_window(fft_filter(hy, hp=320, lp=6800), 0.0, 0.11, 0.0015, 0.04), ratio)
        glint = slice_window(fft_filter(f_chime_2, hp=1800, lp=9000), 0.0, 0.12, 0.004, 0.05)
        mix = mix_layers([(wood, 0.0, 0.72), (q, 0.01, 0.62), (glint, 0.022, 0.28)])
        out[f"pickup_{i}"] = master(mix, max_s=0.19, fade_out=0.055, hp=180, lp=7800, deharsh_hz=4200, deharsh_db=-3.2, drive=1.08)

    # 8. chest_open: Chest latch + GORGEOUS Google Flow Music Koto water-drop arpeggio!
    for i, (l_n, koto) in enumerate([(1, f_koto_1), (2, f_koto_2)], 1):
        latch = trim_zero_latency(snd("stem_chest_latch", l_n), 0.22, 0.05)
        arp = fft_filter(koto, hp=180, lp=11000)
        mix = mix_layers([(latch, 0.0, 0.72), (arp, 0.04, 0.96)])
        out[f"chest_open_{i}"] = master(mix, max_s=0.92, fade_out=0.20, hp=110, deharsh_hz=4600, deharsh_db=-2.2, drive=1.10)

    # 9. parry: Razor katana steel deflection + Flow Music crystalline chime sparkle!
    for i, (p_n, ch) in enumerate([(1, f_chime_2), (2, f_windchime)], 1):
        steel = trim_zero_latency(snd("stem_parry_steel", p_n), 0.42, 0.11)
        chime = slice_window(fft_filter(ch, hp=1400, lp=11000), 0.0, 0.36, 0.004, 0.14)
        mix = mix_layers([(steel, 0.0, 0.90), (chime, 0.01, 0.46)])
        out[f"parry_{i}"] = master(mix, max_s=0.46, fade_out=0.12, hp=250, deharsh_hz=5000, deharsh_db=-2.8, drive=1.16)

    # 10. navigate: Crisp Google Flow Music Japanese hyoshigi wood tap (refined, tactile, short!)
    for i, (hy, ratio) in enumerate([(f_hyoshigi_1, 1.08), (f_hyoshigi_2, 1.0)], 1):
        tap = pitch_shift_linear(slice_window(fft_filter(hy, hp=220, lp=5800), 0.0, 0.09, 0.001, 0.032), ratio)
        out[f"navigate_{i}"] = master(tap, max_s=0.09, fade_out=0.028, hp=180, lp=5800, deharsh_hz=3600, deharsh_db=-3.0, drive=1.05)

    # 11. accept: Flow Music hyoshigi tap + shimmering Flow Music chime + warm sub pulse!
    for i, (hy, ch) in enumerate([(f_hyoshigi_1, f_chime_2), (f_hyoshigi_2, f_chime_1)], 1):
        tap = slice_window(fft_filter(hy, hp=240, lp=6200), 0.0, 0.10, 0.001, 0.035)
        chime = slice_window(fft_filter(ch, hp=600, lp=9800), 0.0, 0.38, 0.006, 0.14)
        sub = slice_window(fft_filter(f_taiko_1, hp=60, lp=320), 0.0, 0.14, 0.003, 0.07)
        mix = mix_layers([(tap, 0.0, 0.68), (sub, 0.0, 0.32), (chime, 0.012, 0.85)])
        out[f"accept_{i}"] = master(mix, max_s=0.40, fade_out=0.12, hp=80, deharsh_hz=4500, deharsh_db=-2.5, drive=1.08)

    return out


BUILDERS = {
    "camadas_lol": build_camadas_lol,
    "foley_puro": build_foley_puro,
    "ionia_musical": build_ionia_musical,
    "flow_cinema": build_flow_cinema,
}


def build() -> None:
    for kit_id, fn in BUILDERS.items():
        kit_dir = OUT_BASE / kit_id
        kit_dir.mkdir(parents=True, exist_ok=True)
        clips = fn()
        for name, sig in sorted(clips.items()):
            out_path = kit_dir / f"{name}.ogg"
            encode_ogg(out_path, sig)
        print(f"Kit {kit_id:14s}: {len(clips)} clips -> {kit_dir}")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "build"
    if cmd == "fetch":
        fetch()
    elif cmd == "build":
        build()
    else:
        sys.exit(__doc__)
