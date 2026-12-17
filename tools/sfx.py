#!/usr/bin/env python3
"""Sound effects of The Last Arrow: procedural retro-arcade match SFX and preserved cues.

Usage, from the repository root:

  python3 tools/sfx.py build             # writes game/audio/clips/sfx/*.ogg (100% offline)
  python3 tools/sfx.py fetch [cue ...]   # optional: fetches ElevenLabs takes for sample cues
  python3 tools/sfx.py pick              # copies chosen sample takes to tools/sfx_src

Active match cues (movement, surface impacts, arrows, combat, ice, chests, Mizu's Echo)
are synthesized deterministically in NumPy with crisp, tactile retro-arcade layering
(wood, wind, steel, crystal ice, tight transients — zero accidental vocalizations).
Preserved sample cues (approved `kill`, UI and round/victory stings) are decoded from
`tools/sfx_src/` with the exact original shaping pipeline, keeping bit-exact output.

Needs Python 3 with NumPy and ffmpeg with libvorbis.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
TAKES = Path(os.environ.get("TLA_SFX_TAKES", str(ROOT / ".local/sfx_takes")))
SRC = ROOT / "tools/sfx_src"
OUT = ROOT / "game/audio/clips/sfx"
CLIPS_OUT = ROOT / "game/audio/clips"
RATE = 44100

STYLE = ", crisp punchy video game sound effect, close and dry, no music, no voice"

# Preserved & ElevenLabs sample cues (prompt, seconds, takes to fetch).
CUES: dict[str, tuple[str, float, int]] = {
	"kill": ("brutal fatal hit, arrow piercing body with a heavy punchy bass thump and impact crunch", 0.9, 6),
	"jump": ("short light leather boot footstep push-off on stone floor with subtle swift cloth tunic rustle, agile leap foley, dry realistic foley, no human voice, no grunt, no sigh, no synth, no cartoon boing, no music", 0.5, 6),
	"mizu_melee": ("iconic Japanese katana samurai sword unsheathing and slicing sharply through air, bright high-pitched keen steel blade shing and swift razor air slash, crisp metallic samurai sword cut, close dry foley, no voice, no bow, no music", 0.6, 5),
	"storm_melee": ("fast martial arts palm strike and spinning kick snapping through air with sharp electric lightning crackle and thunder pop, kinetic storm punch foley, no metal sword, no voice, no music", 0.6, 5),
	"vyra_melee": ("fast agile twin crystal jade dagger flick slash cutting through air with delicate bright emerald chime ring and swift blade swish, light assassin knife cut foley, no heavy sword, no voice, no music", 0.5, 5),
	"vyra_ult": ("mystical emerald wind cyclone erupting into a cascading flurry of sharp crystalline jade spirit daggers slicing rapidly through air, shimmering magical blade tempest, punchy arcade foley, no voice, no music", 1.1, 5),
	"knight_melee": ("massive colossal heavy iron greatsword slab cleaving furiously through air, deep heavy bass whoosh with thick dark steel resonance and brutal iron blade drag, weighty dark fantasy greatsword swing, no voice, no music", 0.7, 5),
	"knight_shoot": ("crisp mechanical gauntlet repeating steel crossbow trigger click and taut heavy iron bowstring bolt release snap, dry mechanical weapon foley, no voice, no music", 0.5, 4),
	"knight_ult": ("heavy iron armored wolf helmet visor slamming shut with fierce dark metallic clank and ominous deep berserker energy surge, dramatic dark fantasy armor activation, no voice, no music", 0.9, 4),
	"count": ("single deep taiko drum hit, punchy", 0.7, 4),
	"start": ("big taiko drum hit with a cymbal crash and a sharp whoosh, battle start", 1.4, 5),
	"round": ("short triumphant shakuhachi flute and taiko sting, round won", 2.0, 4),
	"victory": ("short heroic victory fanfare, japanese taiko drums and brass, triumphant ending", 3.5, 4),
	"navigate": ("soft wooden menu tick, very short", 0.5, 4),
	"accept": ("menu confirm, bright wooden knock with a light chime", 0.5, 4),
	"curtain": ("deep ominous rumble of stone walls closing in, grinding", 2.0, 3),
}

# Chosen takes for sample SFX banks in game/audio/clips/sfx (bit-exact with tools/sfx_src).
PICKS: dict[str, list[int]] = {
	"kill": [1, 2],
	"jump": [2, 3, 5],
	"count": [2],
	"start": [1, 5],
	"round": [4, 1],
	"victory": [2, 1],
	"navigate": [4, 2],
	"accept": [3],
	"curtain": [3],
}

# Chosen ElevenLabs takes for authored hero combat clips in game/audio/clips/.
HERO_CLIP_PICKS: dict[str, tuple[int, str]] = {
	"mizu_melee": (2, "wav"),
	"storm_melee": (2, "ogg"),
	"vyra_melee": (3, "ogg"),
	"vyra_ult": (2, "ogg"),
	"knight_melee": (3, "ogg"),
	"knight_shoot": (1, "ogg"),
	"knight_ult": (1, "ogg"),
}

# Final shaping for sample cues.
SHAPE: dict[str, dict] = {
	"kill": {"trim": 0.58, "fade": 0.12, "layers": [("thump", 0.38, 0.28, 150.0, 42.0, 0.085)]},
	"jump": {"trim": 0.24, "fade": 0.06, "hp": 110.0},
	"mizu_melee": {"trim": 0.42, "fade": 0.08, "hp": 220.0},
	"storm_melee": {"trim": 0.42, "fade": 0.08, "hp": 70.0},
	"vyra_melee": {"trim": 0.34, "fade": 0.06, "hp": 260.0},
	"vyra_ult": {"trim": 0.95, "fade": 0.16, "hp": 140.0},
	"knight_melee": {"trim": 0.56, "fade": 0.10, "hp": 45.0, "layers": [("thump", 0.22, 0.20, 120.0, 44.0, 0.075)]},
	"knight_shoot": {"trim": 0.30, "fade": 0.05, "hp": 120.0},
	"knight_ult": {"trim": 0.80, "fade": 0.15, "hp": 50.0, "layers": [("thump", 0.32, 0.25, 110.0, 38.0, 0.09)]},
	"count": {"trim": 0.45, "fade": 0.10, "layers": [("thump", 0.25, 0.22, 135.0, 58.0, 0.07)]},
	"start": {"trim": 1.05, "fade": 0.18, "layers": [("thump", 0.22, 0.28, 135.0, 52.0, 0.09)]},
	"round": {"trim": 1.25, "fade": 0.22, "hp": 70.0},
	"victory": {"trim": 2.10, "fade": 0.30, "hp": 60.0},
	"navigate": {"trim": 0.10, "fade": 0.025, "hp": 250.0},
	"accept": {"trim": 0.30, "fade": 0.07, "hp": 180.0},
	"curtain": {"trim": 1.55, "fade": 0.28},
}

# Procedural retro-arcade match cues: cue -> number of variations.
SYNTH_COUNTS: dict[str, int] = {
	"boost": 2,
	"land_stone": 2,
	"land_wood": 2,
	"land_ice": 2,
	"impact_stone": 2,
	"impact_wood": 2,
	"impact_ice": 2,
	"pickup": 2,
	"catch": 2,
	"clash": 3,
	"parry": 2,
	"chest_open": 2,
	"explosion": 2,
	"bolt": 3,
	"echo": 2,
	"mizu_ult": 2,
	"crack": 2,
}


def _elevenlabs_key() -> str:
	key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
	if key:
		return key
	helper = Path.home() / ".agents/skills/elevenlabs-voz/scripts"
	if helper.is_dir():
		sys.path.insert(0, str(helper))
		import elevenlabs_tts  # type: ignore
		return elevenlabs_tts.api_key()
	raise KeyError("ELEVENLABS_API_KEY")


def fetch(names: list[str]) -> None:
	key = _elevenlabs_key()
	jobs = []
	for name in names or CUES:
		prompt, seconds, count = CUES[name]
		for n in range(1, count + 1):
			path = TAKES / f"{name}_{n}.mp3"
			if not path.exists():
				jobs.append((name, prompt + STYLE, seconds, path))
	TAKES.mkdir(parents=True, exist_ok=True)

	def one(job):
		name, text, seconds, path = job
		body = json.dumps({"text": text, "duration_seconds": max(0.5, seconds),
				"prompt_influence": 0.55, "model_id": "eleven_text_to_sound_v2"}).encode()
		req = urllib.request.Request(
				"https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_192", body,
				{"xi-api-key": key, "Content-Type": "application/json"})
		for _attempt in range(3):
			try:
				path.write_bytes(urllib.request.urlopen(req, timeout=120).read())
				return f"{path.name} ok"
			except Exception as error:  # network hiccups or rate limits
				last = error
		return f"{path.name} falhou: {last}"

	with ThreadPoolExecutor(6) as pool:
		for line in pool.map(one, jobs):
			print(line)


def pick() -> None:
	SRC.mkdir(parents=True, exist_ok=True)
	for old in SRC.glob("*.mp3"):
		old.unlink()
	for name, takes in PICKS.items():
		for n in takes:
			shutil.copyfile(TAKES / f"{name}_{n}.mp3", SRC / f"{name}_{n}.mp3")
	for name, (n, _ext) in HERO_CLIP_PICKS.items():
		shutil.copyfile(TAKES / f"{name}_{n}.mp3", SRC / f"{name}_{n}.mp3")


def decode(path: Path) -> np.ndarray:
	raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(RATE),
			"-f", "f32le", "-"], capture_output=True, check=True).stdout
	return np.frombuffer(raw, np.float32).astype(np.float64)


def lowpass(x: np.ndarray, hz: float) -> np.ndarray:
	a = 1.0 - np.exp(-2.0 * np.pi * hz / RATE)
	y = np.empty_like(x)
	acc = 0.0
	for i, v in enumerate(x):
		acc += a * (v - acc)
		y[i] = acc
	return y


def highpass(x: np.ndarray, hz: float) -> np.ndarray:
	return x - lowpass(x, hz)


def trim(x: np.ndarray, keep: float, fade: float) -> np.ndarray:
	"""Start just before the attack and end when the tail is gone."""
	env = np.abs(x)
	peak = env.max() or 1.0
	loud = np.nonzero(env > peak * 0.02)[0]
	start = max(0, loud[0] - int(0.004 * RATE)) if len(loud) else 0
	quiet = np.nonzero(env > peak * 0.004)[0]
	end = quiet[-1] + int(0.03 * RATE) if len(quiet) else len(x)
	x = x[start:min(end, start + int(keep * RATE))].copy()
	attack = min(len(x), int(0.002 * RATE))
	x[:attack] *= np.linspace(0.0, 1.0, attack)
	tail = min(len(x), int(fade * RATE))
	x[len(x) - tail:] *= np.linspace(1.0, 0.0, tail) ** 2
	return x


def thump(seconds: float, hz0: float, hz1: float, decay: float) -> np.ndarray:
	"""A pitched-down sine kick with a click, used under impacts and deaths."""
	t = np.arange(int(seconds * RATE)) / RATE
	freq = hz1 + (hz0 - hz1) * np.exp(-t * 28.0)
	phase = 2.0 * np.pi * np.cumsum(freq) / RATE
	body = np.sin(phase) * np.exp(-t / decay)
	return np.tanh(body * 1.6)


def sparkle(seconds: float, seed: int) -> np.ndarray:
	"""Short bell partials scattered over a rising line, for rewards."""
	rng = np.random.default_rng(seed)
	n = int(seconds * RATE)
	out = np.zeros(n)
	t = np.arange(n) / RATE
	for k in range(9):
		at = int(k * n / 14)
		hz = 1568.0 * 2 ** (rng.integers(0, 8) * 2 / 12)
		tt = t[: n - at]
		tone = (np.sin(2 * np.pi * hz * tt) + 0.35 * np.sin(2 * np.pi * hz * 2.76 * tt)) * np.exp(-tt * 9.0)
		out[at:] += tone * (0.55 + 0.45 * rng.random())
	return out / 9.0


def layer(x: np.ndarray, extra: np.ndarray, gain: float, at: float = 0.0) -> np.ndarray:
	start = int(at * RATE)
	size = max(len(x), start + len(extra))
	y = np.zeros(size)
	y[: len(x)] += x
	y[start:start + len(extra)] += extra * gain
	return y


def build_one(name: str, n: int) -> tuple[str, np.ndarray]:
	shape = SHAPE.get(name, {})
	x = decode(SRC / f"{name}_{n}.mp3")
	x = x - x.mean()
	if shape.get("hp"):
		x = highpass(x, shape["hp"])
	if shape.get("lp"):
		x = lowpass(x, shape["lp"])
	x = trim(x, shape.get("trim", 1.5), shape.get("fade", 0.08))
	x /= np.abs(x).max() or 1.0
	for kind, gain, *rest in shape.get("layers", []):
		if kind == "thump":
			x = layer(x, thump(*rest), gain)
		elif kind == "sparkle":
			x = layer(x, sparkle(rest[0], n), gain, rest[1] if len(rest) > 1 else 0.0)
	# Peaks at -1 dBFS; the mixer sets the balance between cues.
	x = x / (np.abs(x).max() or 1.0) * 10 ** (-1.0 / 20)
	return f"{name}_{n}", x


# ---------------------------------------------------------------------------
# Procedural DSP primitives for retro-arcade match SFX
# ---------------------------------------------------------------------------

def _t(dur: float) -> np.ndarray:
	return np.arange(int(dur * RATE)) / RATE


def _env(t: np.ndarray, attack: float, decay: float, power: float = 1.0) -> np.ndarray:
	a = np.minimum(1.0, t / max(attack, 1e-4))
	return a * np.exp(-((t / max(decay, 1e-4)) ** power))


def _fft_band(x: np.ndarray, f_lo: float | None = None, f_hi: float | None = None, order: int = 3) -> np.ndarray:
	"""Smooth Butterworth-like magnitude filter in frequency domain."""
	n = len(x)
	spec = np.fft.rfft(x)
	freqs = np.fft.rfftfreq(n, 1.0 / RATE)
	gain = np.ones_like(freqs)
	if f_lo and f_lo > 0.0:
		ratio = f_lo / np.maximum(freqs, 1e-6)
		gain /= np.sqrt(1.0 + ratio ** (2 * order))
		gain[0] = 0.0
	if f_hi and f_hi > 0.0:
		ratio = freqs / f_hi
		gain /= np.sqrt(1.0 + ratio ** (2 * order))
	return np.fft.irfft(spec * gain, n=n)


def _swept_noise(t: np.ndarray, f0: float, f1: float, bw: float, rng: np.random.Generator,
		curve: float = 1.0) -> np.ndarray:
	"""Silky resonant swept bandpass noise via quadrature carrier modulation."""
	n = len(t)
	u = (t / max(t[-1], 1e-4)) ** curve
	freq = f0 * (f1 / max(f0, 1.0)) ** u
	phase = 2.0 * np.pi * np.cumsum(freq) / RATE
	n1 = _fft_band(rng.standard_normal(n), None, bw * 0.5, order=2)
	n2 = _fft_band(rng.standard_normal(n), None, bw * 0.5, order=2)
	out = n1 * np.cos(phase) + n2 * np.sin(phase)
	return out / (np.abs(out).max() or 1.0)


def _sweep(t: np.ndarray, f0: float, f1: float, curve: float = 1.0, wave: str = "sine") -> np.ndarray:
	u = (t / max(t[-1], 1e-4)) ** curve
	freq = f0 * (f1 / max(f0, 1.0)) ** u
	phase = 2.0 * np.pi * np.cumsum(freq) / RATE
	if wave == "tri":
		return (2.0 / np.pi) * np.arcsin(np.sin(phase))
	if wave == "soft_sq":
		return np.tanh(np.sin(phase) * 2.2)
	return np.sin(phase)


def _modes(t: np.ndarray, freqs: list[float], decays: list[float], amps: list[float],
		pitch_drop: float = 0.0) -> np.ndarray:
	out = np.zeros_like(t)
	for f, d, a in zip(freqs, decays, amps):
		if pitch_drop:
			f_inst = f * (1.0 + pitch_drop * np.exp(-t * 45.0))
			ph = 2.0 * np.pi * np.cumsum(f_inst) / RATE
		else:
			ph = 2.0 * np.pi * f * t
		out += a * np.sin(ph) * np.exp(-t / d)
	return out


def _place(buf: np.ndarray, sig: np.ndarray, at_s: float, gain: float = 1.0) -> None:
	i0 = int(at_s * RATE)
	if i0 >= len(buf):
		return
	end = min(len(buf), i0 + len(sig))
	buf[i0:end] += sig[:end - i0] * gain


def _finalize(x: np.ndarray, fade_in: float = 0.0015, fade_out: float = 0.025,
		hp: float = 45.0, drive: float = 1.0) -> np.ndarray:
	x = x - x.mean()
	if hp > 0.0:
		x = _fft_band(x, hp, None, order=2)
	if drive > 1.0:
		peak = np.abs(x).max() or 1.0
		x = np.tanh((x / peak) * drive)
	fi = min(len(x), max(1, int(fade_in * RATE)))
	x[:fi] *= np.linspace(0.0, 1.0, fi)
	fo = min(len(x), max(1, int(fade_out * RATE)))
	x[-fo:] *= np.linspace(1.0, 0.0, fo) ** 2
	x = x / (np.abs(x).max() or 1.0) * 10 ** (-1.0 / 20)
	return x


# ---------------------------------------------------------------------------
# Individual procedural cue recipes (retro-arcade / TowerFall aesthetic)
# ---------------------------------------------------------------------------

def _synth_boost(idx: int) -> np.ndarray:
	"""Energetic super-jump / wall-boost leap: punchy kick + wide upward air surge."""
	rng = np.random.default_rng(1101 + idx * 83)
	scale = [0.98, 1.04][idx]
	t = _t(0.27)
	kick = _sweep(t, 175 * scale, 68 * scale, curve=0.45) * _env(t, 0.001, 0.032)
	lift = (0.65 * _sweep(t, 230 * scale, 740 * scale, curve=0.60, wave="sine")
			+ 0.35 * _sweep(t, 345 * scale, 1110 * scale, curve=0.65, wave="tri"))
	lift = _fft_band(lift, 160.0, 2100.0, order=2) * _env(t, 0.004, 0.095, 1.2)
	whoosh = _swept_noise(t, 520 * scale, 3400 * scale, 650.0, rng, curve=0.75) * _env(t, 0.008, 0.11)
	out = 0.48 * kick + 0.65 * lift + 0.45 * whoosh
	return _finalize(out, fade_in=0.0015, fade_out=0.045, hp=80.0, drive=1.25)


def _synth_land_stone(idx: int) -> np.ndarray:
	"""Tight dry stone landing: muted low-mid thud + tiny gravel grit."""
	rng = np.random.default_rng(1201 + idx * 71)
	scale = [0.97, 1.04][idx]
	t = _t(0.13)
	thud = _sweep(t, 155 * scale, 62 * scale, curve=0.45) * _env(t, 0.001, 0.024)
	grit = _fft_band(rng.standard_normal(len(t)), 1100.0, 4200.0, order=2) * _env(t, 0.001, 0.026)
	tap = _modes(t, [340 * scale, 620 * scale], [0.016, 0.010], [0.6, 0.35])
	out = 0.72 * thud + 0.32 * grit + 0.25 * tap
	return _finalize(out, fade_in=0.0008, fade_out=0.025, hp=70.0, drive=1.15)


def _synth_land_wood(idx: int) -> np.ndarray:
	"""Hollow wooden plank landing: warm resonant knock + light scuff."""
	rng = np.random.default_rng(1301 + idx * 67)
	scale = [0.96, 1.04][idx]
	t = _t(0.14)
	wood = _modes(t, [175 * scale, 305 * scale, 540 * scale], [0.042, 0.028, 0.014],
			[0.85, 0.55, 0.28], pitch_drop=0.14)
	scuff = _fft_band(rng.standard_normal(len(t)), 650.0, 2400.0, order=2) * _env(t, 0.001, 0.024)
	out = 0.78 * wood + 0.26 * scuff
	return _finalize(out, fade_in=0.0008, fade_out=0.028, hp=70.0, drive=1.15)


def _synth_land_ice(idx: int) -> np.ndarray:
	"""Crisp frozen-floor landing (Fortaleza de Gelo): cold tap + icy crunch."""
	rng = np.random.default_rng(1401 + idx * 59)
	scale = [0.97, 1.04][idx]
	t = _t(0.15)
	tap = _sweep(t, 225 * scale, 92 * scale, curve=0.5) * _env(t, 0.001, 0.020)
	crunch = _fft_band(rng.standard_normal(len(t)), 2200.0, 6800.0, order=2) * _env(t, 0.002, 0.036)
	# Micro-grain modulation gives frozen snow/ice scrape texture
	grain = 0.65 + 0.35 * np.sin(2.0 * np.pi * (85 * scale) * t + rng.uniform(0, 6.28))
	frost = _modes(t, [3450 * scale, 5180 * scale], [0.025, 0.018], [0.22, 0.14])
	out = 0.56 * tap + 0.58 * crunch * grain + 0.30 * frost
	return _finalize(out, fade_in=0.0008, fade_out=0.030, hp=130.0, drive=1.1)


def _synth_impact_stone(idx: int) -> np.ndarray:
	"""Arrow striking stone: crisp wood shaft stop + hard stone chip."""
	rng = np.random.default_rng(1501 + idx * 73)
	scale = [0.97, 1.04][idx]
	t = _t(0.18)
	thump_part = _sweep(t, 195 * scale, 78 * scale, curve=0.4) * _env(t, 0.0008, 0.025)
	shaft = _modes(t, [440 * scale, 815 * scale, 1340 * scale], [0.028, 0.020, 0.011],
			[0.7, 0.48, 0.25], pitch_drop=0.10)
	chip = _fft_band(rng.standard_normal(len(t)), 1900.0, 6400.0, order=2) * _env(t, 0.0006, 0.022)
	out = 0.60 * thump_part + 0.58 * shaft + 0.55 * chip
	return _finalize(out, fade_in=0.0006, fade_out=0.032, hp=90.0, drive=1.35)


def _synth_impact_wood(idx: int) -> np.ndarray:
	"""Classic archery wooden thunk + brief vibrating arrow shaft."""
	rng = np.random.default_rng(1601 + idx * 61)
	scale = [0.96, 1.04][idx]
	t = _t(0.21)
	body = _sweep(t, 275 * scale, 108 * scale, curve=0.42) * _env(t, 0.0008, 0.038)
	wood = _modes(t, [330 * scale, 575 * scale, 960 * scale], [0.052, 0.034, 0.018],
			[0.82, 0.50, 0.24], pitch_drop=0.16)
	# Subtle arrow shaft buzz right after embedding
	wobble = np.sin(2.0 * np.pi * (680 * scale) * t) * (0.7 + 0.3 * np.sin(2.0 * np.pi * 42 * t))
	wobble *= _env(t, 0.005, 0.055)
	snap = _fft_band(rng.standard_normal(len(t)), 900.0, 3200.0, order=2) * _env(t, 0.0006, 0.014)
	out = 0.65 * body + 0.68 * wood + 0.16 * wobble + 0.38 * snap
	return _finalize(out, fade_in=0.0006, fade_out=0.036, hp=70.0, drive=1.3)


def _synth_impact_ice(idx: int) -> np.ndarray:
	"""Arrow piercing ice: sharp crystalline bite + cascading ice pings."""
	rng = np.random.default_rng(1701 + idx * 53)
	scale = [0.97, 1.04][idx]
	t = _t(0.24)
	out = np.zeros_like(t)
	# Sharp frozen bite transient
	bite = _fft_band(rng.standard_normal(len(t)), 2800.0, 8400.0, order=2) * _env(t, 0.0006, 0.022)
	shaft = _modes(t, [390 * scale, 740 * scale], [0.022, 0.014], [0.45, 0.25])
	ping = _modes(t, [2380 * scale, 3810 * scale, 5540 * scale], [0.075, 0.055, 0.038],
			[0.52, 0.38, 0.24])
	out += 0.62 * bite + 0.35 * shaft + 0.58 * ping
	# 3 tiny ice shard tinkles following impact
	for k, delay in enumerate([0.026, 0.058, 0.092]):
		tt = _t(0.08)
		f = (3100.0 + k * 780.0 + rng.uniform(-180, 180)) * scale
		shard = _modes(tt, [f, f * 1.63], [0.028, 0.018], [0.22, 0.12])
		_place(out, shard, delay, 0.65 - k * 0.14)
	return _finalize(out, fade_in=0.0006, fade_out=0.045, hp=160.0, drive=1.2)


def _synth_pickup(idx: int) -> np.ndarray:
	"""Arrow sliding into quiver: crisp double wooden clack + quick bright ammo glint."""
	rng = np.random.default_rng(1801 + idx * 89)
	scale = [0.98, 1.04][idx]
	t = _t(0.16)
	out = np.zeros_like(t)
	# Two tight wooden shaft ticks (quiver rattle)
	for delay, mult, amp in [(0.0, 1.0, 0.65), (0.028, 1.28, 0.52)]:
		tt = _t(0.06)
		tick = _modes(tt, [920 * scale * mult, 1540 * scale * mult], [0.016, 0.010], [0.8, 0.45])
		grit = _fft_band(rng.standard_normal(len(tt)), 1800.0, 5200.0, order=2) * _env(tt, 0.0006, 0.010)
		_place(out, 0.65 * tick + 0.35 * grit, delay, amp)
	# Short crisp retro upward glint signaling ammo recovered
	tg = _t(0.11)
	glint = (_sweep(tg, 784 * scale, 1175 * scale, curve=0.55)
			+ 0.30 * _sweep(tg, 1568 * scale, 2350 * scale, curve=0.55)) * _env(tg, 0.002, 0.042, 1.2)
	_place(out, glint, 0.020, 0.50)
	return _finalize(out, fade_in=0.0008, fade_out=0.032, hp=180.0, drive=1.15)


def _synth_catch(idx: int) -> np.ndarray:
	"""Mid-air arrow catch: decisive leather snatch + heroic two-note crystalline chime."""
	rng = np.random.default_rng(1901 + idx * 47)
	scale = [1.0, 1.04][idx]
	t = _t(0.26)
	out = np.zeros_like(t)
	# Decisive glove slap + shaft grab
	slap = _fft_band(rng.standard_normal(len(t)), 700.0, 3400.0, order=2) * _env(t, 0.0008, 0.022)
	grab = _modes(t, [480 * scale, 920 * scale], [0.024, 0.015], [0.7, 0.4], pitch_drop=0.18)
	out += 0.60 * slap + 0.52 * grab
	# Heroic two-note arcade chime (D6 -> A6)
	for delay, base_hz, amp in [(0.012, 1174.66 * scale, 0.58), (0.062, 1760.0 * scale, 0.62)]:
		tc = _t(0.18)
		bell = _modes(tc, [base_hz, base_hz * 2.0, base_hz * 2.756],
				[0.085, 0.048, 0.030], [0.75, 0.30, 0.16])
		_place(out, bell, delay, amp)
	return _finalize(out, fade_in=0.0008, fade_out=0.048, hp=140.0, drive=1.2)


def _synth_clash(idx: int) -> np.ndarray:
	"""Arrow-vs-arrow mid-air ricochet: crisp wood/steel clack + bright spark zing."""
	rng = np.random.default_rng(2001 + idx * 79)
	scale = [0.95, 1.00, 1.06][idx]
	t = _t(0.22)
	# Sharp wood-tip clack
	clack = _modes(t, [1180 * scale, 1940 * scale, 3120 * scale], [0.022, 0.016, 0.011],
			[0.75, 0.52, 0.35], pitch_drop=0.12)
	crack = _fft_band(rng.standard_normal(len(t)), 2200.0, 8200.0, order=2) * _env(t, 0.0005, 0.018)
	# Quick upward-then-down ricochet ping
	zing = (_sweep(t, 2400 * scale, 1520 * scale, curve=0.55)
			+ 0.42 * _sweep(t, 3850 * scale, 2600 * scale, curve=0.6)) * _env(t, 0.002, 0.062)
	out = 0.65 * clack + 0.58 * crack + 0.46 * zing
	return _finalize(out, fade_in=0.0006, fade_out=0.040, hp=220.0, drive=1.35)


def _synth_parry(idx: int) -> np.ndarray:
	"""Steel blade parrying an arrow: unmistakable katana SHING-TING."""
	rng = np.random.default_rng(2101 + idx * 43)
	scale = [0.98, 1.04][idx]
	t = _t(0.30)
	# Razor metallic impact transient
	spark = _fft_band(rng.standard_normal(len(t)), 2800.0, 9600.0, order=2) * _env(t, 0.0005, 0.016)
	# Resonant steel blade partials (inharmonic ring with shimmering slight beat)
	ring = _modes(t,
			[1680 * scale, 1696 * scale, 2840 * scale, 4420 * scale, 6280 * scale],
			[0.140, 0.130, 0.095, 0.065, 0.042],
			[0.52, 0.38, 0.44, 0.30, 0.18])
	# Crisp arrow deflection flick
	flick = _sweep(t, 950 * scale, 2200 * scale, curve=0.45) * _env(t, 0.001, 0.025)
	out = 0.58 * spark + 0.78 * ring + 0.32 * flick
	return _finalize(out, fade_in=0.0006, fade_out=0.060, hp=240.0, drive=1.25)


def _synth_chest_open(idx: int) -> np.ndarray:
	"""Opening a chest: wooden latch click followed by crisp arcade treasure arpeggio."""
	rng = np.random.default_rng(2201 + idx * 67)
	scale = [1.0, 1.03][idx]
	t = _t(0.52)
	out = np.zeros_like(t)
	# Wooden lid latch click-pop
	tl = _t(0.08)
	latch = (_modes(tl, [480 * scale, 1120 * scale, 2350 * scale], [0.024, 0.014, 0.010],
			[0.65, 0.42, 0.30], pitch_drop=0.14)
			+ 0.35 * _fft_band(rng.standard_normal(len(tl)), 1200.0, 4800.0, order=2) * _env(tl, 0.0008, 0.015))
	_place(out, latch, 0.0, 0.78)
	# Crisp bright arcade reward arpeggio (D5 - F#5 - A5 - D6)
	notes = [587.33, 739.99, 880.00, 1174.66]
	for k, hz in enumerate(notes):
		f = hz * scale
		tn = _t(0.32)
		tone = _modes(tn, [f, f * 2.0, f * 3.0, f * 4.02],
				[0.14, 0.075, 0.045, 0.025], [0.72, 0.34, 0.16, 0.09])
		_place(out, tone, 0.045 + k * 0.052, 0.52 + k * 0.06)
	return _finalize(out, fade_in=0.001, fade_out=0.090, hp=120.0, drive=1.15)


def _synth_explosion(idx: int) -> np.ndarray:
	"""Tight punchy arcade bomb blast: ignition crack + deep sub-thump + roaring debris."""
	rng = np.random.default_rng(2301 + idx * 91)
	scale = [0.97, 1.04][idx]
	t = _t(0.64)
	# Sharp initial detonation crack
	snap = _fft_band(rng.standard_normal(len(t)), 900.0, 7500.0, order=2) * _env(t, 0.0008, 0.032)
	# Deep punchy sub boom
	boom = _sweep(t, 145 * scale, 36 * scale, curve=0.35) * _env(t, 0.002, 0.175)
	# Sweeping roaring fireball body
	roar = _swept_noise(t, 1500 * scale, 175 * scale, 850.0, rng, curve=0.55) * _env(t, 0.004, 0.22)
	low_rumble = _fft_band(rng.standard_normal(len(t)), 45.0, 320.0, order=2) * _env(t, 0.008, 0.25)
	out = 0.62 * snap + 0.85 * boom + 0.65 * roar + 0.45 * low_rumble
	return _finalize(out, fade_in=0.001, fade_out=0.12, hp=35.0, drive=1.85)


def _synth_bolt(idx: int) -> np.ndarray:
	"""Lightning arrow: crisp high-voltage snap + electric FM sizzle."""
	rng = np.random.default_rng(2401 + idx * 57)
	scale = [0.95, 1.00, 1.06][idx]
	t = _t(0.32)
	# Fast electric FM buzz sweeping downward
	mod = np.sin(2.0 * np.pi * (115 * scale) * t) * 2.6 * _env(t, 0.002, 0.14)
	carrier_f = 1550 * scale * (0.24 ** ((t / t[-1]) ** 0.55))
	ph = 2.0 * np.pi * np.cumsum(carrier_f) / RATE
	zap = np.tanh(np.sin(ph + mod) * 2.0) * _env(t, 0.001, 0.095)
	# Crackling high-voltage arc impulses
	pulses = (rng.random(len(t)) > 0.992).astype(np.float64) * rng.choice([-1.0, 1.0], len(t))
	crackle = _fft_band(pulses, 2000.0, 9000.0, order=2)
	crackle = crackle / (np.abs(crackle).max() or 1.0) * _env(t, 0.001, 0.15)
	air = _swept_noise(t, 4200 * scale, 1200 * scale, 1200.0, rng, curve=0.6) * _env(t, 0.001, 0.085)
	out = 0.62 * zap + 0.55 * crackle + 0.42 * air
	return _finalize(out, fade_in=0.0008, fade_out=0.065, hp=180.0, drive=1.4)


def _synth_echo(idx: int) -> np.ndarray:
	"""Mizu's shadow echo slash: crisp steel-water blade cut + glassy spectral chime."""
	rng = np.random.default_rng(2501 + idx * 63)
	scale = [0.98, 1.04][idx]
	t = _t(0.34)
	# Wide silky blade-air + water spray (broadband, zero narrow formant)
	cut = _fft_band(rng.standard_normal(len(t)), 2200.0, 9500.0, order=2) * _env(t, 0.001, 0.026)
	spray = _fft_band(rng.standard_normal(len(t)), 900.0, 5200.0, order=2) * _env(t, 0.006, 0.095)
	# Crisp spectral steel-and-water harmonic ring (clean crystalline partials)
	shimmer = 0.80 + 0.20 * np.sin(2.0 * np.pi * 24.0 * t)
	ring = _modes(t, [1318.5 * scale, 1975.5 * scale, 2637.0 * scale, 3951.0 * scale],
			[0.145, 0.115, 0.085, 0.055], [0.44, 0.36, 0.28, 0.16]) * shimmer
	# Tiny water-drop glints in the tail
	out = 0.56 * cut + 0.42 * spray + 0.62 * ring
	for k, delay in enumerate([0.045, 0.095]):
		td = _t(0.08)
		drop = _sweep(td, (1400 + k * 420) * scale, (2400 + k * 520) * scale, curve=0.5) * _env(td, 0.001, 0.022)
		_place(out, drop, delay, 0.22)
	return _finalize(out, fade_in=0.0012, fade_out=0.075, hp=180.0, drive=1.18)


def _synth_mizu_ult(idx: int) -> np.ndarray:
	"""Mizu activating Corte do Eco: crisp water-bell unsheathe -> razor hydro-katana cut."""
	rng = np.random.default_rng(2601 + idx * 77)
	scale = [0.98, 1.03][idx]
	t = _t(0.64)
	out = np.zeros_like(t)
	# Phase 1 (0..0.15s): quick sparkling water-spirit unsheathe (pentatonic bell flash + crisp mist)
	for k, hz in enumerate([587.33, 880.0, 1174.66]):
		tn = _t(0.22)
		f = hz * scale
		bell = _modes(tn, [f, f * 2.0, f * 2.756], [0.11, 0.06, 0.035], [0.55, 0.28, 0.14])
		_place(out, bell, k * 0.038, 0.52)
	t1 = _t(0.18)
	mist_in = _fft_band(rng.standard_normal(len(t1)), 1400.0, 6800.0, order=2) * (t1 / 0.18) ** 1.5
	_place(out, mist_in, 0.0, 0.35)
	# Phase 2 (0.14s..0.64s): decisive razor katana slice + sub punch + wide water splash + crystalline tail
	t2 = _t(0.50)
	blade = _fft_band(rng.standard_normal(len(t2)), 2600.0, 10500.0, order=2) * _env(t2, 0.0008, 0.030)
	sub = _sweep(t2, 165 * scale, 52 * scale, curve=0.38) * _env(t2, 0.0015, 0.085)
	splash = _fft_band(rng.standard_normal(len(t2)), 750.0, 4800.0, order=2) * _env(t2, 0.004, 0.18)
	steel = _modes(t2, [1568 * scale, 2349 * scale, 3136 * scale, 4700 * scale],
			[0.22, 0.16, 0.12, 0.075], [0.46, 0.36, 0.24, 0.14])
	_place(out, 0.68 * blade + 0.52 * sub + 0.48 * splash + 0.58 * steel, 0.14, 1.0)
	return _finalize(out, fade_in=0.0015, fade_out=0.12, hp=90.0, drive=1.25)


def _synth_crack(idx: int) -> np.ndarray:
	"""Cracked ice platform shattering: sharp dry fracture + tumbling crystal shards."""
	rng = np.random.default_rng(2701 + idx * 81)
	scale = [0.97, 1.04][idx]
	t = _t(0.46)
	out = np.zeros_like(t)
	# Main dry ice fracture snap
	fracture = _fft_band(rng.standard_normal(len(t)), 1400.0, 8600.0, order=2) * _env(t, 0.0006, 0.035)
	split = _modes(t, [620 * scale, 1380 * scale, 2890 * scale], [0.032, 0.024, 0.018],
			[0.65, 0.52, 0.40], pitch_drop=0.15)
	out += 0.72 * fracture + 0.58 * split
	# Cascading tumbling ice shards over 320 ms
	for k in range(7):
		delay = 0.025 + k * 0.040 + rng.uniform(-0.008, 0.008)
		ts = _t(0.11)
		f = rng.uniform(2200.0, 5800.0) * scale
		shard = _modes(ts, [f, f * 1.57, f * 2.31], [0.036, 0.022, 0.014], [0.32, 0.20, 0.11])
		grit = _fft_band(rng.standard_normal(len(ts)), 2600.0, 7800.0, order=2) * _env(ts, 0.0008, 0.014)
		_place(out, shard + 0.25 * grit, max(0.0, delay), 0.75 * (0.86 ** k))
	return _finalize(out, fade_in=0.0008, fade_out=0.095, hp=150.0, drive=1.3)


SYNTH_RECIPES = {
	"boost": _synth_boost,
	"land_stone": _synth_land_stone,
	"land_wood": _synth_land_wood,
	"land_ice": _synth_land_ice,
	"impact_stone": _synth_impact_stone,
	"impact_wood": _synth_impact_wood,
	"impact_ice": _synth_impact_ice,
	"pickup": _synth_pickup,
	"catch": _synth_catch,
	"clash": _synth_clash,
	"parry": _synth_parry,
	"chest_open": _synth_chest_open,
	"explosion": _synth_explosion,
	"bolt": _synth_bolt,
	"echo": _synth_echo,
	"mizu_ult": _synth_mizu_ult,
	"crack": _synth_crack,
}


def encode(path: Path, x: np.ndarray) -> None:
	pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
	subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
			"-c:a", "libvorbis", "-q:a", "6", "-fflags", "+bitexact", "-flags:a", "+bitexact",
			"-map_metadata", "-1", str(path)], input=pcm, check=True)


def encode_wav(path: Path, x: np.ndarray) -> None:
	pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
	subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
			"-c:a", "pcm_s16le", "-fflags", "+bitexact", "-flags:a", "+bitexact",
			"-map_metadata", "-1", str(path)], input=pcm, check=True)


def build() -> None:
	OUT.mkdir(parents=True, exist_ok=True)
	wanted = {f"{name}_{i + 1}.ogg" for name, takes in PICKS.items() for i in range(len(takes))}
	wanted |= {f"{name}_{i + 1}.ogg" for name, count in SYNTH_COUNTS.items() for i in range(count)}
	for old in OUT.glob("*.ogg"):
		if old.name not in wanted:
			old.unlink()
			imp = old.with_suffix(".ogg.import")
			if imp.exists():
				imp.unlink()
	for name, takes in PICKS.items():
		for i, n in enumerate(takes):
			_, x = build_one(name, n)
			encode(OUT / f"{name}_{i + 1}.ogg", x)
			print(f"{name}_{i + 1}.ogg  {len(x) / RATE:.2f} s  [sample]")
	for name, (n, ext) in HERO_CLIP_PICKS.items():
		_, x = build_one(name, n)
		target = CLIPS_OUT / f"{name}.{ext}"
		if ext == "wav":
			encode_wav(target, x)
		else:
			encode(target, x)
		print(f"{target.name}  {len(x) / RATE:.2f} s  [hero-sample]")
	for name, count in SYNTH_COUNTS.items():
		recipe = SYNTH_RECIPES[name]
		for i in range(count):
			x = recipe(i)
			encode(OUT / f"{name}_{i + 1}.ogg", x)
			print(f"{name}_{i + 1}.ogg  {len(x) / RATE:.2f} s  [synth]")


if __name__ == "__main__":
	command = sys.argv[1] if len(sys.argv) > 1 else "build"
	if command == "fetch":
		fetch(sys.argv[2:])
	elif command == "pick":
		pick()
	elif command == "build":
		build()
	else:
		sys.exit(__doc__)
