#!/usr/bin/env python3
"""Official LoL · Lâmina & Vento Stereo SFX Engine for The Last Arrow.

Promotes the Lucas-approved `lol_yasuo` (LoL · Lâmina & Vento) kit to official
`game/audio/clips/sfx/` and generates matching full-spectrum 44.1 kHz STEREO
AAA MOBA SFX via ElevenLabs Sound Generation v2 (`tla-criar-sfx` skill) for:
  - Storm Dragon (shoot, dash, melee, ult)
  - Cavaleiro Negro / Guts (shoot, melee, dash, ult)
  - Base combat, surfaces, arena & match-flow cues
  - Modo Dev Protótipo Impacto cues (game/dev/impact/sfx/)

Usage:
  python3 tools/sfx_official_lol.py fetch    # fetch stereo v2 takes (3 takes/stem)
  python3 tools/sfx_official_lol.py audit    # measure spectra + build raw audit strips
  python3 tools/sfx_official_lol.py build    # master, promote lol_yasuo & encode all OGGs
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
STALE_V2 = Path("/home/lho/Projects/The-Last-Arrow/.local/sfx_dev_takes/v2")
LOCAL_V2 = ROOT / ".local/sfx_dev_takes/v2"
V2_BASE = LOCAL_V2 if LOCAL_V2.is_dir() else STALE_V2
TAKES_DIR = ROOT / ".local/sfx_official_v2"
AUDIT_DIR = TAKES_DIR / "audit"
OUT_SFX = ROOT / "game/audio/clips/sfx"
OUT_IMPACT = ROOT / "game/dev/impact/sfx"
YASUO_SRC = ROOT / "game/dev/sfx/lol_yasuo"
RATE = 44100

# All prompts strictly follow `tla-criar-sfx`: 1.0–2.6 s windows, stereo full-spectrum,
# rich low-mid body, clear negatives (no voice, no grunt, no 8-bit, no music).
JOBS: dict[str, tuple[str, float, float, int]] = {
    # --- STORM DRAGON (Lightning martial archer) ---
    "storm_shoot": (
        "powerful AAA MOBA lightning warbow arrow release, taut bowstring snap fused with a crisp high-voltage electric arc crack and swift ionized wind zip, weighty low-mid body, studio stereo, no voice, no grunt, no laser, no music",
        1.1, 0.55, 3,
    ),
    "storm_dash": (
        "explosive AAA MOBA thunder-step dash, punchy low-mid air compression burst layered with a tight rushing electric wind whoosh and sharp static lightning crackle tail, responsive action dodge SFX, studio stereo, no voice, no music",
        1.1, 0.55, 3,
    ),
    "storm_melee": (
        "heavy AAA MOBA martial arts thunder-strike palm and kick impact, deep punchy kinetic body thud fused with a sharp bursting electric storm shockwave and wind blast, weighty melee SFX, studio stereo, no voice, no grunt, no sword clang, no music",
        1.2, 0.55, 3,
    ),
    "storm_ult": (
        "colossal AAA MOBA storm dragon ultimate ability, dramatic sky lightning bolt strike slamming down with chest-rattling sub-bass thunder drop, crackling high-voltage discharge surge and wide storm shockwave roar, cinematic game ultimate SFX, studio stereo, no voice, no music",
        2.5, 0.50, 3,
    ),
    # --- CAVALEIRO NEGRO / GUTS (Colossal greatsword + mechanical crossbow + Berserker armor) ---
    "knight_shoot": (
        "weighty AAA dark fantasy mechanical iron repeating crossbow shot, crisp heavy steel latch snap launching a thick war bolt through air with solid low-mid mechanical thump, studio stereo, no gun, no voice, no music",
        1.1, 0.55, 3,
    ),
    "knight_melee": (
        "massive AAA dark fantasy colossal iron greatsword heavy cleave swinging through air, deep rumbling low-mid wind roar with weighty tempered steel iron ring and brutal kinetic momentum, Berserk style melee SFX, studio stereo, no voice, no grunt, no music",
        1.3, 0.55, 3,
    ),
    "knight_dash": (
        "heavy armored dark knight combat lunge dash, solid weighty iron plate leather shift and powerful grounded burst of displaced air with tight low-mid punch, responsive action game heavy dodge SFX, studio stereo, no voice, no grunt, no music",
        1.1, 0.55, 3,
    ),
    "knight_ult": (
        "menacing AAA dark fantasy berserker armor activation, heavy forged steel wolf-helm visor slamming shut with resonant metallic lock followed by a deep ominous crimson fury sub-bass surge and heavy iron power roar, cinematic game ultimate SFX, studio stereo, no voice, no scream, no music",
        2.3, 0.50, 3,
    ),
    # --- BASE COMBAT & ARENA ---
    "impact_stone": (
        "crisp weighty arrow hitting and embedding into solid stone masonry wall, tight dry granite chip crack with firm low-mid impact thud and brief wooden arrow shaft rattle, AAA action game SFX, studio stereo, no voice, no music",
        1.0, 0.55, 3,
    ),
    "impact_wood": (
        "satisfying crisp war arrow thudding solidly into heavy timber wood plank, firm warm wooden thunk impact with brief shaft vibration resonance, AAA action game SFX, studio stereo, no voice, no music",
        1.0, 0.55, 3,
    ),
    "impact_ice": (
        "sharp crisp arrow embedding into thick glacial ice wall, punchy frozen impact crunch with tight crystalline ice fracture sparkle and solid low-mid thud, AAA fantasy game SFX, studio stereo, no voice, no music",
        1.0, 0.55, 3,
    ),
    "land_stone": (
        "agile warrior leather boots landing firmly on heavy stone floor, tight warm low-mid grounded impact thud with subtle dry grit scuff, clean short AAA action platformer landing SFX, studio stereo, no voice, no grunt, no music",
        1.0, 0.58, 3,
    ),
    "land_wood": (
        "agile warrior boots landing firmly on hollow wooden timber bridge, warm resonant woody thump with clean quick decay, AAA action platformer landing SFX, studio stereo, no voice, no grunt, no music",
        1.0, 0.58, 3,
    ),
    "land_ice": (
        "agile warrior boots landing cleanly on solid frozen ice floor, firm low-mid thud blended with crisp tight frosted ice crunch, AAA action platformer landing SFX, studio stereo, no voice, no grunt, no music",
        1.0, 0.58, 3,
    ),
    "boost_wind": (
        "snappy agile warrior wall-kick air boost propulsion, tight punchy low-mid push-off thump with swift upward wind whoosh burst, crisp AAA action platformer movement SFX, studio stereo, no voice, no music",
        1.0, 0.55, 3,
    ),
    "catch_snatch": (
        "crisp heroic mid-air arrow catch deflection grab, tight tactile leather glove snatch snap fused with a clean defensive shimmering wind-steel lock resonance, distinct AAA MOBA defensive parry-catch SFX, studio stereo, no bell, no voice, no music",
        1.1, 0.55, 3,
    ),
    "clash_arrows": (
        "sharp mid-air steel arrowheads colliding and deflecting off each other, crisp metallic spark clink with tight kinetic snap and brief ringing steel glint, AAA combat clash SFX, studio stereo, no voice, no music",
        1.0, 0.55, 3,
    ),
    "explosion_bomb": (
        "punchy AAA MOBA fantasy bomb arrow detonation, immediate explosive kinetic concussion punch with chest-rattling low-end boom, fiery blast rush and crisp controlled debris decay, studio stereo, no voice, no music",
        1.6, 0.52, 3,
    ),
    "bolt_lightning": (
        "razor sharp high-voltage lightning bolt arrow crack snapping through air, tight electric whip zap with weighty thunder punch body, AAA MOBA electric projectile SFX, studio stereo, no sci-fi laser, no voice, no music",
        1.1, 0.55, 3,
    ),
    "crack_ice": (
        "tense glacial ice floor cracking and fracturing underfoot, crisp crystalline brittle stress fracture snaps with deep frozen groan undertone, AAA fantasy arena SFX, studio stereo, no voice, no music",
        1.1, 0.55, 3,
    ),
    "kill_takedown": (
        "visceral AAA MOBA elimination takedown strike impact, forceful dark steel pierce fused with a punchy chest-thump sub-bass knockout hit and brief decisive resonant tail, crisp PvP kill confirmation SFX, studio stereo, no voice, no scream, no music",
        1.3, 0.52, 3,
    ),
    # --- MATCH FLOW & TRANSITIONS (clean League esports aesthetic, no church bells) ---
    "match_count": (
        "authoritative AAA esports countdown pulse beat, deep resonant dark war drum and muted bronze strike with tight warm low-mid body and clean short decay, studio stereo, no church bell, no voice, no music",
        1.0, 0.58, 2,
    ),
    "match_start": (
        "epic AAA MOBA match start horn-free battle cue, powerful crisp double steel draw and deep war drum impact blooming into swift wind surge, clean esports duel start SFX, studio stereo, no voice, no church bell, no melody",
        1.5, 0.52, 2,
    ),
    "match_round": (
        "satisfying AAA MOBA round victory stamp, weighty dark bronze mechanical seal lock-in with warm low-end sub swell and crisp golden crystalline energy shimmer, League client round win SFX, studio stereo, no voice, no church bell",
        1.5, 0.52, 2,
    ),
    "match_victory": (
        "triumphant AAA fantasy MOBA match victory seal slam, massive resonant golden energy bloom and deep heroic low-end impact swelling cleanly with crisp steel shimmer, esports victory SFX, studio stereo, no voice, no church bell",
        2.2, 0.50, 2,
    ),
    "match_curtain": (
        "dramatic heavy dark velvet and iron arena curtain sweep closing in, deep ominous low-mid rushing wind pressure swell with subtle resonant metallic slide, AAA game hazard transition SFX, studio stereo, no voice, no music",
        1.6, 0.52, 2,
    ),
    # --- PROTOTIPO IMPACTO (dedicated crisp stereo impact & clutch feedback) ---
    "impact_arrow_hit": (
        "ultra crisp visceral AAA archer arrow piercing target on hit, sharp immediate kinetic fletching bite fused with tight woody-steel impact punch and clean chest thump, unmistakable hit confirmation SFX, studio stereo, no voice, no gore squish, no music",
        1.0, 0.58, 3,
    ),
    "impact_fatal_drop": (
        "brief dramatic cinematic AAA fighting game round-ending knockout bass drop, tight deep sub-bass time-slow compression pulse with subtle dark metallic ring, clean 0.6 second climax punctuation SFX, studio stereo, no voice, no music",
        1.2, 0.55, 3,
    ),
    "impact_catch_perfect": (
        "electrifying AAA MOBA perfect twitch-catch parry deflection, razor crisp snatch impact bursting into a radiant shimmering crystalline steel harmonic lock with tight warm low-end pop, studio stereo, no church bell, no voice, no music",
        1.2, 0.55, 3,
    ),
    "impact_unarmed_win": (
        "heroic clutch AAA MOBA comeback finisher stinger, crisp percussive double snap into a triumphant radiant golden steel chime swell with punchy low-end impact, studio stereo, no voice, no church bell",
        1.4, 0.52, 2,
    ),
}

# Hand-picked best take indices after listening + spectral audit (updated post-audit if needed)
PICKS: dict[str, list[int]] = {
    "storm_shoot": [1, 2],
    "storm_dash": [1, 2],
    "storm_melee": [1, 2],
    "storm_ult": [1, 2],
    "knight_shoot": [1, 2],
    "knight_melee": [1, 2],
    "knight_dash": [1, 2],
    "knight_ult": [1, 2],
    "impact_stone": [1, 2],
    "impact_wood": [1, 2],
    "impact_ice": [1, 2],
    "land_stone": [1, 2],
    "land_wood": [1, 2],
    "land_ice": [1, 2],
    "boost_wind": [1, 2],
    "catch_snatch": [2, 3],
    "clash_arrows": [1, 2, 3],
    "explosion_bomb": [1, 2],
    "bolt_lightning": [1, 2, 3],
    "crack_ice": [1, 2],
    "kill_takedown": [1, 2],
    "match_count": [1],
    "match_start": [1, 2],
    "match_round": [1, 2],
    "match_victory": [1, 2],
    "match_curtain": [1],
    "impact_arrow_hit": [1, 2],
    "impact_fatal_drop": [1],
    "impact_catch_perfect": [1],
    "impact_unarmed_win": [1],
}


def resolve_elevenlabs_key() -> str:
    env_key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    if env_key:
        return env_key
    for cmd in (
        ["secret-tool", "lookup", "servico", "elevenlabs", "usuario", "tts-agentes"],
        ["secret-tool", "lookup", "servico", "elevenlabs", "usuario", "sussurro-stt"],
    ):
        try:
            out = subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=20).strip()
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
    for name, (prompt, dur, infl, count) in JOBS.items():
        for n in range(1, count + 1):
            p = TAKES_DIR / f"{name}_{n}.mp3"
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
    print(f"Fetching {len(tasks)} stereo Sound v2 takes into {TAKES_DIR}...")
    fails = 0
    with ThreadPoolExecutor(6) as pool:
        for res in pool.map(lambda t: _post_audio(*t), tasks):
            if not res.startswith("skip"):
                print(" ", res)
            if res.startswith("FAIL"):
                fails += 1
    if fails:
        sys.exit(f"{fails} takes failed")
    print("Fetch complete.")


# --- Stereo Full-Spectrum DSP (matching sfx_dev_lab.py / tla-criar-sfx) ---

def dec_stereo(path: Path) -> np.ndarray:
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "2", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True, check=True,
    ).stdout
    x = np.frombuffer(raw, np.float32).astype(np.float64).reshape(-1, 2)
    return x - x.mean(axis=0, keepdims=True)


def stereo_eq(
    x: np.ndarray,
    hp: float | None = 40.0,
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


def widen_stereo(x: np.ndarray, width: float = 1.15, bass_mono_hz: float = 150.0) -> np.ndarray:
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


def trim_stereo(x: np.ndarray, max_s: float, fade_out: float = 0.08, thresh: float = 0.03, pre_ms: float = 3.0) -> np.ndarray:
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
    high_shelf_db: float = -2.2,
    width: float = 1.15,
    drive: float = 1.42,
    peak_db: float = -1.0,
) -> np.ndarray:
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

    pk = np.abs(x).max() or 1.0
    x = x / pk
    env = np.max(np.abs(x), axis=1)
    win = int(0.012 * RATE)
    smooth_env = np.sqrt(np.convolve(env * env, np.ones(win) / win, mode="same") + 1e-8)
    thresh, ratio = 0.22, 2.6
    over = np.maximum(smooth_env / thresh, 1.0)
    x = x * (over ** (1.0 / ratio - 1.0))[:, None]

    pk2 = np.abs(x).max() or 1.0
    x = np.tanh((x / pk2) * drive)

    fi = min(x.shape[0], max(1, int(0.0015 * RATE)))
    x[:fi] *= np.linspace(0.0, 1.0, fi)[:, None]
    pk3 = np.abs(x).max() or 1.0
    return x / pk3 * (10.0 ** (peak_db / 20.0))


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


def encode_mp3_stereo(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "2", "-i", "-",
            "-c:a", "libmp3lame", "-b:a", "192k", str(path),
        ],
        input=pcm, check=True,
    )


def spectrum_metrics(x: np.ndarray) -> dict[str, float]:
    mono = 0.5 * (x[:, 0] + x[:, 1])
    rms = float(np.sqrt(np.mean(mono * mono) + 1e-12))
    peak = float(np.max(np.abs(x)) + 1e-12)
    crest = 20.0 * np.log10(peak / rms)
    spec = np.abs(np.fft.rfft(mono)) ** 2
    freqs = np.fft.rfftfreq(len(mono), 1.0 / RATE)
    tot = float(spec.sum() + 1e-12)
    def pct(f0, f1):
        return 100.0 * float(spec[(freqs >= f0) & (freqs < f1)].sum()) / tot
    return {
        "dur": len(mono) / RATE,
        "sub_lo": pct(20, 400),
        "mid": pct(400, 1800),
        "pres": pct(1800, 5500),
        "air": pct(5500, 22050),
        "crest": crest,
    }


def load_sub(n: int = 1) -> np.ndarray:
    p = V2_BASE / f"sub_punch_{n}.mp3"
    if p.exists():
        return dec_stereo(p)
    # Fallback subtle low layer if cache absent
    return dec_stereo(TAKES_DIR / "impact_fatal_drop_1.mp3")


def take(name: str, n: int) -> np.ndarray:
    return dec_stereo(TAKES_DIR / f"{name}_{n}.mp3")


def load_v2(name: str, n: int) -> np.ndarray | None:
    p = V2_BASE / f"{name}_{n}.mp3"
    return dec_stereo(p) if p.exists() else None


def pitch_stereo(x: np.ndarray, ratio: float) -> np.ndarray:
    if abs(ratio - 1.0) < 1e-4:
        return x.copy()
    n_out = max(16, int(x.shape[0] / ratio))
    idx = np.linspace(0.0, x.shape[0] - 1.0, n_out)
    src_idx = np.arange(x.shape[0])
    return np.column_stack([np.interp(idx, src_idx, x[:, 0]), np.interp(idx, src_idx, x[:, 1])])


def build_all_masters() -> tuple[dict[str, np.ndarray], dict[str, np.ndarray]]:
    """Build official SFX masters (OUT_SFX) and Protótipo Impacto masters (OUT_IMPACT)."""
    sfx: dict[str, np.ndarray] = {}
    imp: dict[str, np.ndarray] = {}
    sub1 = trim_stereo(stereo_eq(load_sub(1), hp=36, lp=260), 0.24, 0.08)
    sub2 = trim_stereo(stereo_eq(load_sub(2), hp=36, lp=260), 0.24, 0.08)
    bow1 = load_v2("shoot_moba", 1)
    bow2 = load_v2("shoot_moba", 3)
    kat1 = load_v2("katana_yasuo", 2)
    kat2 = load_v2("katana_yasuo", 4)
    shd1 = load_v2("katana_shadow", 2)
    shd2 = load_v2("katana_shadow", 3)
    par1 = load_v2("parry_moba", 1)
    par2 = load_v2("parry_moba", 2)
    uic1 = load_v2("ui_confirm_clean", 1)
    uic2 = load_v2("ui_confirm_clean", 3)

    # --- STORM DRAGON ---
    for i, n in enumerate(PICKS["storm_shoot"], 1):
        elec = trim_stereo(take("storm_shoot", n), 0.44, 0.10)
        bow = trim_stereo(bow1 if i == 1 else bow2, 0.42, 0.09) if bow1 is not None else elec
        mix = mix_stereo([(bow, 0.0, 0.74), (elec, 0.0, 0.72), (sub1 if i == 1 else sub2, 0.0, 0.28)])
        sfx[f"storm_shoot_{i}"] = compress_and_master(mix, max_s=0.45, fade_out=0.10, hp=50, low_shelf_db=2.8, high_shelf_db=-3.2, width=1.18, drive=1.40)
    for i, n in enumerate(PICKS["storm_dash"], 1):
        s = trim_stereo(take("storm_dash", n), 0.52, 0.12)
        mix = mix_stereo([(s, 0.0, 0.96), (sub1 if i == 1 else sub2, 0.0, 0.34)])
        sfx[f"storm_dash_{i}"] = compress_and_master(mix, max_s=0.50, fade_out=0.11, hp=48, low_shelf_db=2.4, high_shelf_db=-2.4, width=1.22, drive=1.40)
    for i, n in enumerate(PICKS["storm_melee"], 1):
        s = trim_stereo(take("storm_melee", n), 0.60, 0.13)
        zap = trim_stereo(stereo_eq(take("bolt_lightning", i), hp=320, lp=8200), 0.38, 0.10)
        mix = mix_stereo([(s, 0.0, 0.92), (zap, 0.008, 0.42), (sub1 if i == 1 else sub2, 0.01, 0.38)])
        sfx[f"storm_melee_{i}"] = compress_and_master(mix, max_s=0.58, fade_out=0.12, hp=42, low_shelf_db=2.2, high_shelf_db=-2.2, width=1.20, drive=1.46)
    for i, n in enumerate(PICKS["storm_ult"], 1):
        s = trim_stereo(take("storm_ult", n), 2.25, 0.36, thresh=0.02)
        sfx[f"storm_ult_{i}"] = compress_and_master(s, max_s=2.20, fade_out=0.36, hp=34, low_shelf_hz=220, low_shelf_db=1.8, high_shelf_db=-1.8, width=1.26, drive=1.50)

    # --- CAVALEIRO NEGRO / GUTS ---
    for i, n in enumerate(PICKS["knight_shoot"], 1):
        s = trim_stereo(take("knight_shoot", n), 0.46, 0.09)
        mix = mix_stereo([(s, 0.0, 0.95), (sub1 if i == 1 else sub2, 0.0, 0.32)])
        sfx[f"knight_shoot_{i}"] = compress_and_master(mix, max_s=0.45, fade_out=0.09, hp=48, low_shelf_db=2.4, high_shelf_db=-2.0, width=1.14, drive=1.42)
    for i, n in enumerate(PICKS["knight_melee"], 1):
        s = trim_stereo(take("knight_melee", n), 0.68, 0.14)
        steel = trim_stereo(pitch_stereo(kat1 if i == 1 else kat2, 0.72), 0.62, 0.14) if kat1 is not None else s
        mix = mix_stereo([(s, 0.0, 0.78), (steel, 0.005, 0.76), (sub1 if i == 1 else sub2, 0.015, 0.42)])
        sfx[f"knight_melee_{i}"] = compress_and_master(mix, max_s=0.68, fade_out=0.14, hp=38, low_shelf_hz=240, low_shelf_db=2.4, high_shelf_db=-2.2, width=1.22, drive=1.48)
    for i, n in enumerate(PICKS["knight_dash"], 1):
        s = trim_stereo(take("knight_dash", n), 0.48, 0.11)
        mix = mix_stereo([(s, 0.0, 0.92), (sub1 if i == 1 else sub2, 0.0, 0.40)])
        sfx[f"knight_dash_{i}"] = compress_and_master(mix, max_s=0.48, fade_out=0.11, hp=44, low_shelf_db=2.5, high_shelf_db=-2.6, width=1.16, drive=1.40)
    for i, n in enumerate(PICKS["knight_ult"], 1):
        s = trim_stereo(take("knight_ult", n), 2.15, 0.35, thresh=0.02)
        sfx[f"knight_ult_{i}"] = compress_and_master(s, max_s=2.10, fade_out=0.35, hp=34, low_shelf_hz=210, low_shelf_db=2.0, high_shelf_db=-1.8, width=1.24, drive=1.52)

    # --- BASE COMBAT & SURFACES ---
    for mat in ("stone", "wood", "ice"):
        for i, n in enumerate(PICKS[f"impact_{mat}"], 1):
            s = trim_stereo(take(f"impact_{mat}", n), 0.34, 0.08)
            if mat == "stone":
                s = mix_stereo([(s, 0.0, 0.92), (sub1 if i == 1 else sub2, 0.0, 0.32)])
                sfx[f"impact_{mat}_{i}"] = compress_and_master(s, max_s=0.34, fade_out=0.08, hp=48, lp=8000, low_shelf_db=3.6, high_shelf_db=-2.8, width=1.10, drive=1.34)
            else:
                sfx[f"impact_{mat}_{i}"] = compress_and_master(s, max_s=0.34, fade_out=0.08, hp=52, lp=8500, low_shelf_db=2.2, high_shelf_db=-2.4, width=1.10, drive=1.32)
        for i, n in enumerate(PICKS[f"land_{mat}"], 1):
            s = trim_stereo(take(f"land_{mat}", n), 0.24, 0.06)
            sfx[f"land_{mat}_{i}"] = compress_and_master(s, max_s=0.24, fade_out=0.06, hp=52, lp=6200, low_shelf_db=2.0, high_shelf_db=-3.0, width=1.06, drive=1.24)

    for i, n in enumerate(PICKS["boost_wind"], 1):
        s = trim_stereo(take("boost_wind", n), 0.30, 0.08)
        sfx[f"boost_{i}"] = compress_and_master(s, max_s=0.30, fade_out=0.08, hp=56, lp=7200, low_shelf_db=2.0, high_shelf_db=-2.6, width=1.14, drive=1.30)
    for i, n in enumerate(PICKS["catch_snatch"], 1):
        s = trim_stereo(take("catch_snatch", n), 0.44, 0.10)
        thock = trim_stereo(stereo_eq(uic1 if i == 1 else uic2, hp=65, lp=2200), 0.18, 0.05) if uic1 is not None else sub1
        mix = mix_stereo([(s, 0.0, 0.92), (thock, 0.0, 0.45)])
        sfx[f"catch_{i}"] = compress_and_master(mix, max_s=0.44, fade_out=0.10, hp=50, low_shelf_db=2.6, high_shelf_db=-2.4, width=1.18, drive=1.38)
    for i, n in enumerate(PICKS["clash_arrows"], 1):
        s = trim_stereo(take("clash_arrows", n), 0.44, 0.11)
        body = trim_stereo(stereo_eq(par1 if i % 2 == 1 else par2, hp=60, lp=2400), 0.34, 0.10) if par1 is not None else sub1
        mix = mix_stereo([(s, 0.0, 0.78), (body, 0.0, 0.62)])
        sfx[f"clash_{i}"] = compress_and_master(mix, max_s=0.44, fade_out=0.11, hp=55, lp=9200, low_shelf_db=3.2, high_shelf_db=-4.5, width=1.18, drive=1.38)
    for i, n in enumerate(PICKS["explosion_bomb"], 1):
        s = trim_stereo(take("explosion_bomb", n), 1.25, 0.26, thresh=0.02)
        mix = mix_stereo([(s, 0.0, 0.96), (sub1 if i == 1 else sub2, 0.0, 0.48)])
        sfx[f"explosion_{i}"] = compress_and_master(mix, max_s=1.25, fade_out=0.26, hp=34, low_shelf_hz=220, low_shelf_db=2.2, high_shelf_db=-2.2, width=1.24, drive=1.50)
    for i, n in enumerate(PICKS["bolt_lightning"], 1):
        s = trim_stereo(take("bolt_lightning", n), 0.56, 0.13)
        sfx[f"bolt_{i}"] = compress_and_master(s, max_s=0.56, fade_out=0.13, hp=50, low_shelf_db=2.0, high_shelf_db=-2.2, width=1.22, drive=1.42)
    for i, n in enumerate(PICKS["crack_ice"], 1):
        s = trim_stereo(take("crack_ice", n), 0.52, 0.12)
        body = trim_stereo(stereo_eq(take("impact_ice", i), hp=48, lp=1800), 0.30, 0.09)
        mix = mix_stereo([(s, 0.0, 0.76), (body, 0.0, 0.58)])
        sfx[f"crack_{i}"] = compress_and_master(mix, max_s=0.52, fade_out=0.12, hp=48, lp=8800, low_shelf_db=3.0, high_shelf_db=-4.5, width=1.16, drive=1.34)
    for i, n in enumerate(PICKS["kill_takedown"], 1):
        s = trim_stereo(take("kill_takedown", n), 0.64, 0.16)
        bite = trim_stereo(take("impact_arrow_hit", i), 0.36, 0.09)
        slash = trim_stereo(stereo_eq(shd1 if i == 1 else shd2, hp=220, lp=8500), 0.42, 0.12) if shd1 is not None else bite
        mix = mix_stereo([(bite, 0.0, 0.72), (slash, 0.0, 0.56), (s, 0.0, 0.85)])
        sfx[f"kill_{i}"] = compress_and_master(mix, max_s=0.66, fade_out=0.16, hp=38, low_shelf_hz=240, low_shelf_db=1.8, high_shelf_db=-2.0, width=1.22, drive=1.46)

    # --- MATCH FLOW ---
    for i, n in enumerate(PICKS["match_count"], 1):
        s = trim_stereo(take("match_count", n), 0.40, 0.11)
        tick = trim_stereo(stereo_eq(uic2 if uic2 is not None else s, hp=140, lp=6200), 0.22, 0.07)
        mix = mix_stereo([(s, 0.0, 0.78), (tick, 0.0, 0.68)])
        sfx[f"count_{i}"] = compress_and_master(mix, max_s=0.40, fade_out=0.11, hp=44, lp=6500, low_shelf_db=1.6, high_shelf_db=-2.4, width=1.12, drive=1.30)
    for i, n in enumerate(PICKS["match_start"], 1):
        s = trim_stereo(take("match_start", n), 1.05, 0.22)
        sfx[f"start_{i}"] = compress_and_master(s, max_s=1.05, fade_out=0.22, hp=40, low_shelf_db=2.2, high_shelf_db=-2.2, width=1.22, drive=1.38)
    for i, n in enumerate(PICKS["match_round"], 1):
        s = trim_stereo(take("match_round", n), 1.15, 0.24)
        sfx[f"round_{i}"] = compress_and_master(s, max_s=1.15, fade_out=0.24, hp=40, low_shelf_db=2.0, high_shelf_db=-2.4, width=1.22, drive=1.35)
    for i, n in enumerate(PICKS["match_victory"], 1):
        s = trim_stereo(take("match_victory", n), 1.95, 0.34, thresh=0.02)
        sfx[f"victory_{i}"] = compress_and_master(s, max_s=1.95, fade_out=0.34, hp=36, low_shelf_db=2.0, high_shelf_db=-2.0, width=1.26, drive=1.38)
    for i, n in enumerate(PICKS["match_curtain"], 1):
        s = trim_stereo(take("match_curtain", n), 1.25, 0.28, thresh=0.02)
        sfx[f"curtain_{i}"] = compress_and_master(s, max_s=1.25, fade_out=0.28, hp=38, lp=7200, low_shelf_db=2.2, high_shelf_db=-2.8, width=1.24, drive=1.32)

    # --- PROTOTIPO IMPACTO STEREO CUES ---
    for i, n in enumerate(PICKS["impact_arrow_hit"], 1):
        s = trim_stereo(take("impact_arrow_hit", n), 0.36, 0.08)
        mix = mix_stereo([(s, 0.0, 0.96), (sub1 if i == 1 else sub2, 0.0, 0.42)])
        imp[f"arrow_hit_{i}"] = compress_and_master(mix, max_s=0.36, fade_out=0.08, hp=45, low_shelf_db=2.2, high_shelf_db=-1.8, width=1.16, drive=1.46)
    for i in (1, 2):
        sh = trim_stereo(shd1 if i == 1 else shd2, 0.32, 0.08) if shd1 is not None else trim_stereo(take("impact_arrow_hit", i), 0.32, 0.08)
        mix = mix_stereo([(sh, 0.0, 0.88), (sub1 if i == 1 else sub2, 0.0, 0.54)])
        imp[f"melee_hit_{i}"] = compress_and_master(mix, max_s=0.34, fade_out=0.08, hp=42, low_shelf_db=2.4, high_shelf_db=-2.2, width=1.18, drive=1.48)
    s_fat = trim_stereo(take("impact_fatal_drop", PICKS["impact_fatal_drop"][0]), 0.62, 0.22, thresh=0.02)
    ring = trim_stereo(pitch_stereo(par1 if par1 is not None else s_fat, 0.62), 0.58, 0.18)
    mix_fat = mix_stereo([(s_fat, 0.0, 0.86), (ring, 0.0, 0.48)])
    imp["fatal_accent"] = compress_and_master(mix_fat, max_s=0.62, fade_out=0.20, hp=34, low_shelf_hz=200, low_shelf_db=2.2, high_shelf_db=-2.6, width=1.24, drive=1.44)
    imp["catch_sig"] = sfx["catch_1"].copy()
    s_cp = trim_stereo(take("impact_catch_perfect", PICKS["impact_catch_perfect"][0]), 0.56, 0.14)
    imp["catch_perfect"] = compress_and_master(s_cp, max_s=0.56, fade_out=0.14, hp=52, low_shelf_db=2.0, high_shelf_db=-1.8, width=1.22, drive=1.40)
    s_uw = trim_stereo(take("impact_unarmed_win", PICKS["impact_unarmed_win"][0]), 0.85, 0.20)
    rd = trim_stereo(take("match_round", 2), 0.85, 0.20)
    mix_uw = mix_stereo([(rd, 0.0, 0.68), (s_uw, 0.0, 0.72)])
    imp["unarmed_victory"] = compress_and_master(mix_uw, max_s=0.90, fade_out=0.22, hp=40, lp=9000, low_shelf_db=2.8, high_shelf_db=-4.2, width=1.24, drive=1.38)

    return sfx, imp


def audit() -> None:
    """Measure spectral bands of every mastered cue and build listening strips."""
    AUDIT_DIR.mkdir(parents=True, exist_ok=True)
    sfx, imp = build_all_masters()
    all_clips = {**sfx, **{f"imp_{k}": v for k, v in imp.items()}}
    print(f"{'CUE':24s} {'DUR':>5s} {'SUB+LO':>7s} {'MID':>6s} {'PRES':>6s} {'AIR':>6s} {'CREST':>6s}  STATUS")
    issues = []
    for name, sig in sorted(all_clips.items()):
        m = spectrum_metrics(sig)
        air_ok = m["air"] <= 20.0
        lo_ok = m["sub_lo"] >= 15.0
        status = "OK" if (air_ok and lo_ok) else "CHECK"
        if status != "OK":
            issues.append(name)
        print(f"{name:24s} {m['dur']:4.2f}s {m['sub_lo']:6.1f}% {m['mid']:5.1f}% {m['pres']:5.1f}% {m['air']:5.1f}% {m['crest']:5.1f}dB  {status}")

    gap = np.zeros((int(0.35 * RATE), 2), dtype=np.float64)
    groups = {
        "audit_heroes": [k for k in sorted(sfx) if k.startswith(("storm_", "knight_")) and k.endswith("_1")],
        "audit_combat": [k for k in sorted(sfx) if k.startswith(("impact_", "catch_", "clash_", "explosion_", "bolt_", "kill_", "crack_", "boost_", "land_")) and k.endswith("_1")],
        "audit_flow_impact": [k for k in sorted(sfx) if k.startswith(("count_", "start_", "round_", "victory_", "curtain_")) and k.endswith("_1")]
                             + [f"imp_{k}" for k in ("arrow_hit_1", "melee_hit_1", "fatal_accent", "catch_perfect", "unarmed_victory")],
    }
    for gname, keys in groups.items():
        parts = []
        for k in keys:
            parts.append(all_clips[k])
            parts.append(gap)
        strip = np.vstack(parts)
        out_p = AUDIT_DIR / f"{gname}.mp3"
        encode_mp3_stereo(out_p, strip)
        print(f"Wrote audit strip {out_p} ({len(keys)} cues: {', '.join(keys)})")
    if issues:
        print("Spectral flags to double-check while listening:", issues)


def build() -> None:
    OUT_SFX.mkdir(parents=True, exist_ok=True)
    OUT_IMPACT.mkdir(parents=True, exist_ok=True)

    # 1. Promote Lucas-approved `lol_yasuo` (LoL · Lâmina & Vento) directly into official SFX!
    promoted = 0
    for src in sorted(YASUO_SRC.glob("*.ogg")):
        shutil.copy2(src, OUT_SFX / src.name)
        promoted += 1
    print(f"Promoted {promoted} stereo clips from {YASUO_SRC.name} -> {OUT_SFX}")

    # 2. Build & encode all expanded official base + Storm + Knight + Protótipo Impacto stereo cues
    sfx, imp = build_all_masters()
    for name, sig in sorted(sfx.items()):
        encode_ogg_stereo(OUT_SFX / f"{name}.ogg", sig)
    for name, sig in sorted(imp.items()):
        encode_ogg_stereo(OUT_IMPACT / f"{name}.ogg", sig)
    print(f"Encoded {len(sfx)} expanded official stereo SFX -> {OUT_SFX}")
    print(f"Encoded {len(imp)} Protótipo Impacto stereo SFX -> {OUT_IMPACT}")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "audit"
    if cmd == "fetch":
        fetch()
    elif cmd == "audit":
        audit()
    elif cmd == "build":
        build()
    else:
        sys.exit(__doc__)
