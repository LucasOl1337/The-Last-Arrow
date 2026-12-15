#!/usr/bin/env python3
"""Sound effects of The Last Arrow: prompts, chosen takes and the final mix.

Three steps, from the repository root:

  python3 tools/sfx.py fetch [cue ...]   # asks ElevenLabs for new takes
  python3 tools/sfx.py pick              # copies the chosen takes to tools/sfx_src
  python3 tools/sfx.py build             # writes game/audio/clips/sfx/*.ogg

`fetch` needs ELEVENLABS_API_KEY and writes every take to .local/sfx_takes,
outside git. The takes listed in PICKS are copied by `pick` to tools/sfx_src,
which is versioned, so `build` works offline and always gives the same files:
it decodes each take, trims the silence, removes DC, shapes the attack and the
tail, adds the procedural layers below (sub thump, sparkle, air), normalizes
the peak and encodes mono Ogg Vorbis with bit-exact flags.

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
RATE = 44100

STYLE = ", crisp punchy video game sound effect, close and dry, no music, no voice"

# cue: (prompt, seconds, takes to fetch)
CUES: dict[str, tuple[str, float, int]] = {
	"shoot": ("bow string release twang with a wooden arrow whooshing away fast, short", 0.7, 5),
	"impact_stone": ("arrow striking and sticking into a stone wall, sharp wooden thunk with a small stone chip", 0.6, 5),
	"impact_wood": ("arrow thudding into a thick wooden plank, deep solid thunk with a short shaft vibration", 0.6, 5),
	"impact_ice": ("arrow striking a block of ice, glassy crack and tiny ice shards tinkling", 0.7, 5),
	"jump": ("quick light jump, leather boots pushing off the ground with a cloth swish", 0.5, 5),
	"boost": ("powerful leap, boots kick off the ground with a strong rising air whoosh", 0.7, 4),
	"land_stone": ("light landing of boots on a stone floor, soft thud with gravel scuff", 0.5, 5),
	"land_wood": ("light landing of boots on wooden planks, hollow thud", 0.5, 4),
	"land_ice": ("light landing of boots on ice, crisp crunch and a short slide", 0.5, 4),
	"dash": ("very fast dodge, sharp cloth and air whoosh passing by", 0.6, 5),
	"melee": ("quick katana blade slash cutting the air, sharp metallic swish", 0.6, 5),
	"catch": ("catching a flying arrow by hand mid-air, quick leather glove snatch on a wooden shaft with a bright accent", 0.6, 5),
	"clash": ("two wooden arrows colliding mid-air, sharp clack and splinter crack, ricochet", 0.6, 5),
	"parry": ("sword blade parrying an arrow, bright metallic ting and the arrow snapping away", 0.6, 4),
	"pickup": ("picking up an arrow and sliding it into a leather quiver, wooden rattle", 0.6, 5),
	"chest_spawn": ("magical item appearing, soft shimmering sparkle chime rising", 1.0, 4),
	"chest_open": ("opening a wooden treasure chest, latch click and creak followed by a bright magical sparkle reward chime", 1.3, 5),
	"explosion": ("bomb explosion, punchy close blast with deep boom and debris, short", 1.4, 5),
	"bolt": ("lightning arrow fired, crackling electric zap and sizzle", 0.8, 5),
	"echo": ("ethereal water blade slash echo, rushing water whoosh with a shimmering ring", 0.9, 4),
	"mizu_ult": ("water spirit power charging up, swirling water rush rising into a sharp splash", 1.2, 4),
	"kill": ("brutal fatal hit, arrow piercing body with a heavy punchy bass thump and impact crunch", 0.9, 6),
	"crack": ("ice floor cracking and shattering, crunch then falling ice shards", 1.2, 5),
	"count": ("single deep taiko drum hit, punchy", 0.7, 4),
	"start": ("big taiko drum hit with a cymbal crash and a sharp whoosh, battle start", 1.4, 5),
	"round": ("short triumphant shakuhachi flute and taiko sting, round won", 2.0, 4),
	"victory": ("short heroic victory fanfare, japanese taiko drums and brass, triumphant ending", 3.5, 4),
	"navigate": ("soft wooden menu tick, very short", 0.5, 4),
	"accept": ("menu confirm, bright wooden knock with a light chime", 0.5, 4),
	"curtain": ("deep ominous rumble of stone walls closing in, grinding", 2.0, 3),
}

# Deterministic synthesized signature cues built purely in Python/NumPy
# (no external API needed; bit-exact output alongside PICKS).
SYNTH_COUNTS: dict[str, int] = {
	"kazan_ult": 2,
	"nyx_ult": 2,
	"laser_shot": 2,
	"laser_bounce": 2,
	"bramble_grow": 2,
	"prism_lock": 2,
	"prism_shatter": 2,
	"trigger_beep": 2,
	"trigger_boom": 2,
	"wings_flap": 2,
	"orb_time": 2,
	"orb_dark": 2,
	"orb_lava": 2,
	"orb_space": 2,
	"orb_chaos": 2,
	"jump_pad": 2,
	"icicle_fall": 2,
	"switch_toggle": 2,
	"revive_chime": 2,
	"trial_target": 2,
	"medal_win": 2,
	"boss_roar": 2,
}

# Chosen takes after acoustic screening (fast onset, clean envelope, no double hits).
PICKS: dict[str, list[int]] = {
	"shoot": [1, 3, 5],
	"impact_stone": [2, 1],
	"impact_wood": [5, 2],
	"impact_ice": [1, 4],
	"jump": [1, 3, 5],
	"boost": [1, 4],
	"land_stone": [4, 1],
	"land_wood": [1, 4],
	"land_ice": [3, 4],
	"dash": [2, 3],
	"melee": [3, 5],
	"catch": [5, 2],
	"clash": [1, 4, 5],
	"parry": [1, 3],
	"pickup": [5, 1],
	"chest_spawn": [4, 2],
	"chest_open": [1, 5],
	"explosion": [2, 4],
	"bolt": [1, 2, 3],
	"echo": [4, 1],
	"mizu_ult": [2, 1],
	"kill": [1, 2],
	"crack": [2, 5],
	"count": [2],
	"start": [1, 5],
	"round": [4, 1],
	"victory": [2, 1],
	"navigate": [4, 2],
	"accept": [3],
	"curtain": [3],
}

# Final shaping. trim: max seconds kept; fade: tail fade seconds;
# hp/lp: one-pole filters in Hz; layers: procedural additions.
SHAPE: dict[str, dict] = {
	"shoot": {"trim": 0.35, "fade": 0.06, "hp": 120.0},
	"impact_stone": {"trim": 0.28, "fade": 0.05, "hp": 90.0},
	"impact_wood": {"trim": 0.32, "fade": 0.06, "hp": 70.0},
	"impact_ice": {"trim": 0.38, "fade": 0.08, "hp": 180.0},
	"jump": {"trim": 0.22, "fade": 0.05, "hp": 110.0},
	"boost": {"trim": 0.40, "fade": 0.08, "hp": 80.0},
	"land_stone": {"trim": 0.20, "fade": 0.05, "hp": 70.0},
	"land_wood": {"trim": 0.22, "fade": 0.05, "hp": 70.0},
	"land_ice": {"trim": 0.24, "fade": 0.06, "hp": 180.0},
	"dash": {"trim": 0.32, "fade": 0.07, "hp": 120.0},
	"melee": {"trim": 0.32, "fade": 0.06, "hp": 150.0},
	"catch": {"trim": 0.28, "fade": 0.06, "hp": 140.0, "layers": [("sparkle", 0.22, 0.22, 0.02)]},
	"clash": {"trim": 0.32, "fade": 0.07, "hp": 220.0},
	"parry": {"trim": 0.35, "fade": 0.07, "hp": 240.0},
	"pickup": {"trim": 0.28, "fade": 0.06, "hp": 180.0},
	"chest_spawn": {"trim": 0.75, "fade": 0.14, "hp": 220.0, "layers": [("sparkle", 0.25, 0.55, 0.04)]},
	"chest_open": {"trim": 0.75, "fade": 0.14, "hp": 120.0, "layers": [("sparkle", 0.28, 0.50, 0.08)]},
	"explosion": {"trim": 0.90, "fade": 0.18, "layers": [("thump", 0.40, 0.35, 130.0, 38.0, 0.11)]},
	"bolt": {"trim": 0.45, "fade": 0.09, "hp": 180.0},
	"echo": {"trim": 0.48, "fade": 0.10, "hp": 150.0},
	"mizu_ult": {"trim": 0.95, "fade": 0.16, "hp": 100.0},
	"kill": {"trim": 0.58, "fade": 0.12, "layers": [("thump", 0.38, 0.28, 150.0, 42.0, 0.085)]},
	"crack": {"trim": 0.65, "fade": 0.14, "hp": 150.0},
	"count": {"trim": 0.45, "fade": 0.10, "layers": [("thump", 0.25, 0.22, 135.0, 58.0, 0.07)]},
	"start": {"trim": 1.05, "fade": 0.18, "layers": [("thump", 0.22, 0.28, 135.0, 52.0, 0.09)]},
	"round": {"trim": 1.25, "fade": 0.22, "hp": 70.0},
	"victory": {"trim": 2.10, "fade": 0.30, "hp": 60.0},
	"navigate": {"trim": 0.10, "fade": 0.025, "hp": 250.0},
	"accept": {"trim": 0.30, "fade": 0.07, "hp": 180.0},
	"curtain": {"trim": 1.55, "fade": 0.28},
}


def fetch(names: list[str]) -> None:
	key = os.environ["ELEVENLABS_API_KEY"]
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


def encode(path: Path, x: np.ndarray) -> None:
	pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
	subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
			"-c:a", "libvorbis", "-q:a", "6", "-fflags", "+bitexact", "-flags:a", "+bitexact",
			"-map_metadata", "-1", str(path)], input=pcm, check=True)


def synth_kazan_ult(seed: int) -> np.ndarray:
	"""Phoenix ignition roar: sweeping flame whoosh, ember crackle and warm solar boom."""
	rng = np.random.default_rng(1000 + seed * 37)
	dur = 0.88
	n = int(dur * RATE)
	t = np.arange(n) / RATE

	# 1. Roaring flame body: swept band-limited noise + rising/falling whoosh
	noise = rng.standard_normal(n)
	roar_lo = lowpass(noise, 420.0 + seed * 40.0)
	roar_hi = highpass(lowpass(noise, 2600.0), 650.0)
	env_whoosh = np.minimum(1.0, t / 0.045) * np.exp(-np.maximum(0.0, t - 0.14) * 3.8)
	whoosh = (roar_lo * 1.45 + roar_hi * 0.55) * env_whoosh

	# 2. Fiery sub-ignition thump at launch (~0.07s)
	boom = layer(np.zeros(n), thump(0.42, 165.0 + seed * 12.0, 44.0, 0.14), 0.72, 0.05)

	# 3. Rising phoenix cry overtone (warm brassy fifth sweep)
	f0 = 260.0 + seed * 18.0
	freq = f0 * (1.0 + 0.75 * np.exp(-((t - 0.12) / 0.14) ** 2)) * (1.0 - 0.25 * t)
	phase = 2.0 * np.pi * np.cumsum(freq) / RATE
	cry = (np.sin(phase) * 0.55 + np.sin(phase * 1.5) * 0.25 + np.sin(phase * 2.02) * 0.15)
	cry *= np.minimum(1.0, t / 0.03) * np.exp(-t * 4.4) * 0.32

	# 4. Crisp crackling ember sparks scattered across the tail
	crackle = np.zeros(n)
	for _ in range(28):
		pos = int(rng.uniform(0.03, 0.72) * RATE)
		L = min(n - pos, int(0.014 * RATE))
		if L <= 4:
			continue
		tt = np.arange(L) / RATE
		hz = rng.uniform(1800.0, 5200.0)
		pop = (np.sin(2 * np.pi * hz * tt) + 0.6 * rng.standard_normal(L)) * np.exp(-tt * 280.0)
		crackle[pos:pos + L] += pop * rng.uniform(0.18, 0.42)

	x = boom[:n] + whoosh * 0.85 + cry + crackle * 0.55
	x = highpass(x - x.mean(), 45.0)
	x = np.tanh(x * 1.35)
	tail = int(0.14 * RATE)
	x[-tail:] *= np.linspace(1.0, 0.0, tail) ** 2
	return x / (np.abs(x).max() or 1.0) * 10 ** (-1.0 / 20)


def synth_nyx_ult(seed: int) -> np.ndarray:
	"""Astral rift blink: crystalline lunar bell resonance + spatial warp tear + stardust."""
	rng = np.random.default_rng(2000 + seed * 53)
	dur = 0.82
	n = int(dur * RATE)
	t = np.arange(n) / RATE

	# 1. Spatial warp vacuum tear (down-then-up phase-modulated sweep)
	warp_hz = 180.0 + 780.0 * np.exp(-((t - 0.075) / 0.038) ** 2) + 95.0 * np.sin(2 * np.pi * 14.0 * t)
	warp_ph = 2.0 * np.pi * np.cumsum(warp_hz) / RATE
	warp = np.sin(warp_ph + 1.4 * np.sin(warp_ph * 0.5)) * np.minimum(1.0, t / 0.015) * np.exp(-t * 6.2)

	# 2. Crisp air-tear noise burst right at blink snap (0.065s)
	noise = highpass(lowpass(rng.standard_normal(n), 5800.0), 1100.0)
	tear_env = np.exp(-((t - 0.068) / 0.035) ** 2) * 0.65
	tear = noise * tear_env

	# 3. Crystalline lunar bell chord (shimmering glass partials!)
	chord = np.zeros(n)
	base = 659.25 if seed == 1 else 698.46  # E5 / F5 mystical root
	for ratio, gain, onset, decay in [
		(1.0, 0.52, 0.01, 4.2),
		(1.5, 0.42, 0.04, 4.6),
		(2.0, 0.34, 0.065, 5.2),
		(2.756, 0.28, 0.068, 7.5),  # glass bell inharmonic overtone
		(3.0, 0.22, 0.085, 6.2),
	]:
		st = int(onset * RATE)
		tt = t[:n - st]
		hz = base * ratio
		partial = (np.sin(2 * np.pi * hz * tt) + 0.25 * np.sin(2 * np.pi * hz * 1.004 * tt))
		chord[st:] += partial * np.minimum(1.0, tt / 0.008) * np.exp(-tt * decay) * gain

	# 4. Shimmering stardust tail
	dust = layer(np.zeros(n), sparkle(0.55, 70 + seed), 0.48, 0.06)[:n]

	x = warp * 0.65 + tear * 0.72 + chord * 0.78 + dust
	x = highpass(x - x.mean(), 75.0)
	x = np.tanh(x * 1.18)
	tail = int(0.15 * RATE)
	x[-tail:] *= np.linspace(1.0, 0.0, tail) ** 2
	return x / (np.abs(x).max() or 1.0) * 10 ** (-1.0 / 20)


def _finish_synth(x: np.ndarray, hp_hz: float = 50.0, drive: float = 1.15,
		attack_s: float = 0.002, tail_s: float = 0.06) -> np.ndarray:
	x = highpass(x - x.mean(), hp_hz)
	if drive != 1.0:
		x = np.tanh(x * drive)
	att = min(len(x), max(1, int(attack_s * RATE)))
	x[:att] *= np.linspace(0.0, 1.0, att)
	tail = min(len(x), max(1, int(tail_s * RATE)))
	x[-tail:] *= np.linspace(1.0, 0.0, tail) ** 2
	return x / (np.abs(x).max() or 1.0) * 10 ** (-1.0 / 20)


def synth_laser_shot(seed: int) -> np.ndarray:
	"""Focused arcane laser beam discharge: crisp high-to-mid chirp + plasma snap."""
	rng = np.random.default_rng(3100 + seed * 41)
	dur = 0.30
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	f0 = 2650.0 + seed * 140.0
	f1 = 420.0 + seed * 25.0
	freq = f1 + (f0 - f1) * np.exp(-t * 22.0)
	ph = 2.0 * np.pi * np.cumsum(freq) / RATE
	beam = (np.sin(ph) * 0.65 + np.sin(ph * 2.0) * 0.25 + np.sin(ph * 3.01) * 0.14)
	beam *= np.exp(-t * 10.5)
	snap = highpass(lowpass(rng.standard_normal(n), 7200.0), 1600.0) * np.exp(-t * 62.0) * 0.45
	pulse = np.sin(2.0 * np.pi * (880.0 + seed * 40.0) * t) * np.exp(-t * 18.0) * 0.24
	return _finish_synth(beam + snap + pulse, hp_hz=120.0, drive=1.28, tail_s=0.055)


def synth_laser_bounce(seed: int) -> np.ndarray:
	"""Mirror-ricochet ping: tight crystalline reflection chirp with bright metallic ring."""
	rng = np.random.default_rng(3200 + seed * 37)
	dur = 0.22
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	base = 1240.0 + seed * 115.0
	freq = base * (1.0 + 0.68 * np.exp(-t * 36.0))
	ph = 2.0 * np.pi * np.cumsum(freq) / RATE
	ping = (np.sin(ph) * 0.62 + np.sin(ph * 2.41) * 0.28 + np.sin(ph * 3.87) * 0.14) * np.exp(-t * 17.0)
	click = highpass(lowpass(rng.standard_normal(n), 8200.0), 2200.0) * np.exp(-t * 110.0) * 0.38
	return _finish_synth(ping + click, hp_hz=220.0, drive=1.18, tail_s=0.045)


def synth_bramble_grow(seed: int) -> np.ndarray:
	"""Rapid thorny vine sprouting: woody cracking snaps + bristling organic rush."""
	rng = np.random.default_rng(3300 + seed * 47)
	dur = 0.46
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	noise = rng.standard_normal(n)
	rustle = highpass(lowpass(noise, 3400.0), 520.0) * np.minimum(1.0, t / 0.03) * np.exp(-t * 5.8) * 0.52
	snaps = np.zeros(n)
	for k in range(11):
		pos = int((0.015 + k * 0.031 + rng.uniform(0.0, 0.012)) * RATE)
		L = min(n - pos, int(0.022 * RATE))
		if L <= 8:
			continue
		tt = np.arange(L) / RATE
		hz = (340.0 + k * 42.0 + seed * 28.0) * np.exp(-tt * 28.0)
		ph = 2.0 * np.pi * np.cumsum(hz) / RATE
		twig = (np.sin(ph) * 0.72 + np.sin(ph * 2.65) * 0.30 + 0.35 * rng.standard_normal(L)) * np.exp(-tt * 150.0)
		snaps[pos:pos + L] += twig * rng.uniform(0.45, 0.95)
	creak_hz = 190.0 + 130.0 * t / dur + 22.0 * np.sin(2.0 * np.pi * 24.0 * t)
	creak = np.sin(2.0 * np.pi * np.cumsum(creak_hz) / RATE) * np.exp(-t * 6.5) * 0.30
	return _finish_synth(rustle + snaps + creak, hp_hz=95.0, drive=1.32, tail_s=0.08)


def synth_prism_lock(seed: int) -> np.ndarray:
	"""Crystalline prism encasement: resonant quartz chord snapping shut."""
	rng = np.random.default_rng(3400 + seed * 59)
	dur = 0.48
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	root = 783.99 if seed == 1 else 880.0  # G5 / A5
	chord = np.zeros(n)
	for ratio, gain, onset, decay in [
		(1.0, 0.56, 0.0, 6.2),
		(1.25, 0.42, 0.022, 6.8),
		(1.5, 0.44, 0.044, 7.2),
		(2.0, 0.34, 0.064, 8.0),
		(2.94, 0.24, 0.012, 11.5),
	]:
		st = int(onset * RATE)
		tt = t[:n - st]
		hz = root * ratio
		chord[st:] += (np.sin(2.0 * np.pi * hz * tt) + 0.22 * np.sin(2.0 * np.pi * hz * 1.003 * tt)) * np.exp(-tt * decay) * gain
	latch = highpass(lowpass(rng.standard_normal(n), 6400.0), 1800.0) * np.exp(-t * 70.0) * 0.30
	shimmer = layer(np.zeros(n), sparkle(0.32, 340 + seed), 0.38, 0.04)[:n]
	return _finish_synth(chord + latch + shimmer, hp_hz=140.0, drive=1.12, tail_s=0.09)


def synth_prism_shatter(seed: int) -> np.ndarray:
	"""Crystal prism shattering: crisp glass burst + cascading shard tinkles + low punch."""
	rng = np.random.default_rng(3500 + seed * 61)
	dur = 0.54
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	burst = highpass(lowpass(rng.standard_normal(n), 9500.0), 1400.0) * np.exp(-t * 28.0) * 0.72
	punch = layer(np.zeros(n), thump(0.20, 175.0, 52.0, 0.065), 0.46, 0.0)[:n]
	shards = np.zeros(n)
	for k in range(18):
		pos = int(rng.uniform(0.0, 0.26) * RATE)
		L = min(n - pos, int(0.14 * RATE))
		if L <= 8:
			continue
		tt = np.arange(L) / RATE
		hz = rng.uniform(1900.0, 5600.0)
		tone = (np.sin(2.0 * np.pi * hz * tt) + 0.4 * np.sin(2.0 * np.pi * hz * 2.31 * tt)) * np.exp(-tt * rng.uniform(22.0, 42.0))
		shards[pos:pos + L] += tone * rng.uniform(0.16, 0.36)
	return _finish_synth(burst + punch + shards, hp_hz=65.0, drive=1.22, tail_s=0.10)


def synth_trigger_beep(seed: int) -> np.ndarray:
	"""Remote mine arming chirp: crisp metallic double-beep."""
	dur = 0.24
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	f1 = 1520.0 + seed * 70.0
	f2 = 2040.0 + seed * 85.0
	p1 = np.exp(-((t - 0.028) / 0.014) ** 2) * (np.sin(2.0 * np.pi * f1 * t) + 0.22 * np.sin(2.0 * np.pi * f1 * 2.0 * t))
	p2 = np.exp(-((t - 0.115) / 0.018) ** 2) * (np.sin(2.0 * np.pi * f2 * t) + 0.24 * np.sin(2.0 * np.pi * f2 * 2.0 * t))
	click = np.exp(-t * 140.0) * np.sin(2.0 * np.pi * 680.0 * t) * 0.35
	return _finish_synth(p1 * 0.72 + p2 * 0.90 + click, hp_hz=260.0, drive=1.10, tail_s=0.04)


def synth_trigger_boom(seed: int) -> np.ndarray:
	"""Focused remote trigger detonation: quick relay snap into heavy concussive blast."""
	rng = np.random.default_rng(3600 + seed * 43)
	dur = 0.68
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	relay = np.exp(-((t - 0.012) / 0.007) ** 2) * np.sin(2.0 * np.pi * (2250.0 + seed * 90.0) * t) * 0.45
	sub = layer(np.zeros(n), thump(0.45, 160.0 + seed * 10.0, 36.0, 0.13), 0.92, 0.018)[:n]
	noise = rng.standard_normal(n)
	blast_lo = lowpass(noise, 520.0) * np.exp(-np.maximum(0.0, t - 0.02) * 5.8) * (t >= 0.018)
	blast_hi = highpass(lowpass(noise, 4600.0), 850.0) * np.exp(-np.maximum(0.0, t - 0.02) * 14.0) * (t >= 0.018)
	return _finish_synth(relay + sub + blast_lo * 0.95 + blast_hi * 0.62, hp_hz=35.0, drive=1.42, tail_s=0.14)


def synth_wings_flap(seed: int) -> np.ndarray:
	"""Feathery wingbeat burst: warm airy cloth/feather sweep with soft lift thump."""
	rng = np.random.default_rng(3700 + seed * 31)
	dur = 0.24
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	noise = rng.standard_normal(n)
	air = highpass(lowpass(noise, 2100.0 + seed * 180.0), 260.0)
	env = np.sin(np.pi * np.clip(t / 0.18, 0.0, 1.0)) ** 1.4 * np.exp(-t * 4.5)
	lift_hz = 135.0 + 75.0 * np.exp(-t * 14.0) + seed * 10.0
	lift = np.sin(2.0 * np.pi * np.cumsum(lift_hz) / RATE) * np.exp(-t * 18.0) * 0.34
	return _finish_synth(air * env * 0.95 + lift, hp_hz=75.0, drive=1.12, tail_s=0.05)


def synth_orb_time(seed: int) -> np.ndarray:
	"""Time Orb dilation: sweeping pitch drop + resonant hourglass chimes."""
	dur = 0.95
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	freq = 160.0 + 540.0 * np.exp(-t * 4.2) + seed * 18.0
	ph = 2.0 * np.pi * np.cumsum(freq) / RATE
	warp = (np.sin(ph) * 0.58 + np.sin(ph * 1.5) * 0.28 + np.sin(ph * 2.0) * 0.18) * np.exp(-t * 2.6)
	ticks = np.zeros(n)
	for k, onset in enumerate([0.04, 0.17, 0.34, 0.56]):
		st = int(onset * RATE)
		tt = t[:n - st]
		hz = (1318.5 if k % 2 == 0 else 987.77) * (1.0 - 0.08 * k)
		ticks[st:] += (np.sin(2.0 * np.pi * hz * tt) + 0.3 * np.sin(2.0 * np.pi * hz * 2.75 * tt)) * np.exp(-tt * 14.0) * 0.34
	sub = layer(np.zeros(n), thump(0.45, 110.0, 42.0, 0.18), 0.45, 0.0)[:n]
	return _finish_synth(warp + ticks + sub, hp_hz=40.0, drive=1.16, tail_s=0.18)


def synth_orb_dark(seed: int) -> np.ndarray:
	"""Dark Orb eclipse: ominous hollow swell + ghostly whisper + muted low toll."""
	rng = np.random.default_rng(3800 + seed * 53)
	dur = 0.96
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	breath = highpass(lowpass(rng.standard_normal(n), 1450.0), 220.0)
	swell = np.exp(-((t - 0.28) / 0.22) ** 2) * 0.65
	f0 = 110.0 if seed == 1 else 103.83  # A2 / Ab2
	drone = (np.sin(2.0 * np.pi * f0 * t) * 0.55 + np.sin(2.0 * np.pi * f0 * 1.498 * t) * 0.30
			+ np.sin(2.0 * np.pi * f0 * 1.012 * t) * 0.28) * np.minimum(1.0, t / 0.08) * np.exp(-t * 2.4)
	toll_hz = f0 * 3.0
	toll = (np.sin(2.0 * np.pi * toll_hz * t) + 0.35 * np.sin(2.0 * np.pi * toll_hz * 2.42 * t)) * np.exp(-t * 4.5) * 0.34
	return _finish_synth(breath * swell + drone + toll, hp_hz=38.0, drive=1.22, tail_s=0.20)


def synth_orb_lava(seed: int) -> np.ndarray:
	"""Lava Orb tide: deep volcanic surge + molten hiss + fiery boom."""
	rng = np.random.default_rng(3900 + seed * 67)
	dur = 0.96
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	noise = rng.standard_normal(n)
	rumble = lowpass(noise, 260.0 + seed * 20.0) * np.minimum(1.0, t / 0.08) * np.exp(-t * 2.2) * 1.35
	hiss = highpass(lowpass(noise, 4200.0), 900.0) * np.minimum(1.0, t / 0.05) * np.exp(-t * 3.8) * 0.48
	surge = layer(np.zeros(n), thump(0.55, 130.0, 34.0, 0.22), 0.78, 0.02)[:n]
	bubbles = np.zeros(n)
	for k in range(10):
		pos = int(rng.uniform(0.08, 0.68) * RATE)
		L = min(n - pos, int(0.05 * RATE))
		if L <= 8:
			continue
		tt = np.arange(L) / RATE
		hz = rng.uniform(160.0, 320.0) * (1.0 + 1.4 * tt / 0.05)
		bubbles[pos:pos + L] += np.sin(2.0 * np.pi * np.cumsum(hz) / RATE) * np.exp(-tt * 42.0) * 0.28
	return _finish_synth(rumble + hiss + surge + bubbles, hp_hz=32.0, drive=1.36, tail_s=0.18)


def synth_orb_space(seed: int) -> np.ndarray:
	"""Space Orb void shift: cosmic phase-modulated sweep + shimmering stellar fifths."""
	rng = np.random.default_rng(4000 + seed * 71)
	dur = 0.92
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	carrier = 280.0 + 460.0 * np.sin(np.pi * np.clip(t / 0.65, 0.0, 1.0)) ** 1.2 + seed * 24.0
	ph = 2.0 * np.pi * np.cumsum(carrier) / RATE
	void_sweep = np.sin(ph + 1.8 * np.sin(ph * 0.5 + 2.0 * np.pi * 6.0 * t)) * np.exp(-t * 3.0) * 0.65
	whoosh = highpass(lowpass(rng.standard_normal(n), 3600.0), 420.0) * np.exp(-((t - 0.22) / 0.16) ** 2) * 0.42
	stars = layer(np.zeros(n), sparkle(0.68, 400 + seed), 0.52, 0.06)[:n]
	return _finish_synth(void_sweep + whoosh + stars, hp_hz=55.0, drive=1.18, tail_s=0.18)


def synth_orb_chaos(seed: int) -> np.ndarray:
	"""Chaos Orb cataclysm: stacked sub drop + frantic harmonic burst + electric crackle."""
	rng = np.random.default_rng(4100 + seed * 79)
	dur = 1.08
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	drop = layer(np.zeros(n), thump(0.60, 190.0, 32.0, 0.24), 0.85, 0.0)[:n]
	fm_hz = 220.0 + 720.0 * np.exp(-t * 4.5) + 180.0 * np.sin(2.0 * np.pi * (22.0 + seed * 4.0) * t)
	ph = 2.0 * np.pi * np.cumsum(fm_hz) / RATE
	surge = (np.sin(ph + 2.1 * np.sin(ph * 1.5)) * 0.60 + np.sin(ph * 2.0) * 0.25) * np.exp(-t * 2.6)
	crackle = highpass(lowpass(rng.standard_normal(n), 6800.0), 900.0) * np.exp(-t * 4.2) * 0.48
	shimmer = layer(np.zeros(n), sparkle(0.75, 410 + seed), 0.48, 0.08)[:n]
	return _finish_synth(drop + surge + crackle + shimmer, hp_hz=35.0, drive=1.35, tail_s=0.20)


def synth_jump_pad(seed: int) -> np.ndarray:
	"""Spring/arcane jump pad: crisp pneumatic bounce thump + swift rising whoosh."""
	rng = np.random.default_rng(4200 + seed * 29)
	dur = 0.34
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	f0 = 150.0 + seed * 14.0
	freq = f0 * (1.0 + 2.6 * (1.0 - np.exp(-t * 14.0)))
	ph = 2.0 * np.pi * np.cumsum(freq) / RATE
	boing = (np.sin(ph) * 0.72 + np.sin(ph * 2.0) * 0.24) * np.exp(-t * 10.0)
	air = highpass(lowpass(rng.standard_normal(n), 3200.0), 480.0) * np.minimum(1.0, t / 0.025) * np.exp(-t * 11.0) * 0.42
	kick = layer(np.zeros(n), thump(0.14, 155.0, 62.0, 0.05), 0.55, 0.0)[:n]
	return _finish_synth(boing + air + kick, hp_hz=55.0, drive=1.20, tail_s=0.06)


def synth_icicle_fall(seed: int) -> np.ndarray:
	"""Icicle snapping loose and falling: glassy crack onset + descending frosty whistle."""
	rng = np.random.default_rng(4300 + seed * 37)
	dur = 0.40
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	crack = highpass(lowpass(rng.standard_normal(n), 8800.0), 1900.0) * np.exp(-t * 58.0) * 0.65
	ping_hz = 2900.0 + seed * 190.0
	ping = (np.sin(2.0 * np.pi * ping_hz * t) + 0.4 * np.sin(2.0 * np.pi * ping_hz * 1.62 * t)) * np.exp(-t * 28.0) * 0.48
	whistle_hz = (1450.0 + seed * 90.0) * np.exp(-t * 3.2)
	whistle = np.sin(2.0 * np.pi * np.cumsum(whistle_hz) / RATE) * np.minimum(1.0, t / 0.03) * np.exp(-t * 6.5) * 0.40
	return _finish_synth(crack + ping + whistle, hp_hz=180.0, drive=1.15, tail_s=0.08)


def synth_switch_toggle(seed: int) -> np.ndarray:
	"""Temple stone/crystal switch toggle: mechanical clack + bright confirming chime."""
	rng = np.random.default_rng(4400 + seed * 41)
	dur = 0.30
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	clack = highpass(lowpass(rng.standard_normal(n), 2800.0), 320.0) * np.exp(-t * 85.0) * 0.62
	thud = layer(np.zeros(n), thump(0.10, 210.0, 88.0, 0.035), 0.50, 0.0)[:n]
	base = 587.33 if seed == 1 else 659.25  # D5 / E5
	c1 = np.sin(2.0 * np.pi * base * t) * np.exp(-t * 16.0) * 0.45
	st = int(0.055 * RATE)
	c2 = np.zeros(n)
	tt = t[:n - st]
	c2[st:] = (np.sin(2.0 * np.pi * base * 1.5 * tt) + 0.3 * np.sin(2.0 * np.pi * base * 3.0 * tt)) * np.exp(-tt * 12.0) * 0.56
	return _finish_synth(clack + thud + c1 + c2, hp_hz=75.0, drive=1.16, tail_s=0.06)


def synth_revive_chime(seed: int) -> np.ndarray:
	"""Co-op revival burst: warm ascending pentatonic chime + gentle shockwave swell."""
	dur = 0.78
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	notes = [523.25, 659.25, 783.99, 1046.50, 1318.51] if seed == 1 else [587.33, 739.99, 880.0, 1174.66, 1479.98]
	arp = np.zeros(n)
	for k, hz in enumerate(notes):
		st = int((k * 0.055) * RATE)
		tt = t[:n - st]
		tone = (np.sin(2.0 * np.pi * hz * tt) * 0.65 + np.sin(2.0 * np.pi * hz * 2.0 * tt) * 0.25
				+ np.sin(2.0 * np.pi * hz * 2.99 * tt) * 0.12)
		arp[st:] += tone * np.minimum(1.0, tt / 0.008) * np.exp(-tt * 5.2) * (0.44 + 0.04 * k)
	shock = layer(np.zeros(n), thump(0.26, 145.0, 58.0, 0.09), 0.36, 0.0)[:n]
	shimmer = layer(np.zeros(n), sparkle(0.55, 450 + seed), 0.36, 0.08)[:n]
	return _finish_synth(arp + shock + shimmer, hp_hz=55.0, drive=1.12, tail_s=0.14)


def synth_trial_target(seed: int) -> np.ndarray:
	"""Archery trial target bullseye shatter: crisp wood/ceramic pop + bright ding."""
	rng = np.random.default_rng(4500 + seed * 31)
	dur = 0.28
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	crack = highpass(lowpass(rng.standard_normal(n), 5400.0), 750.0) * np.exp(-t * 54.0) * 0.65
	wood = np.sin(2.0 * np.pi * (420.0 + seed * 35.0) * t * np.exp(-t * 8.0)) * np.exp(-t * 42.0) * 0.55
	ding_hz = 1174.66 if seed == 1 else 1318.51  # D6 / E6
	ding = (np.sin(2.0 * np.pi * ding_hz * t) + 0.32 * np.sin(2.0 * np.pi * ding_hz * 2.5 * t)) * np.exp(-t * 14.0) * 0.52
	return _finish_synth(crack + wood + ding, hp_hz=120.0, drive=1.18, tail_s=0.055)


def synth_medal_win(seed: int) -> np.ndarray:
	"""Celebratory Trials medal fanfare: heroic brassy triad + crystalline sparkle."""
	dur = 1.25
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	root = 523.25 if seed == 1 else 587.33  # C5 / D5
	fanfare = np.zeros(n)
	for ratio, onset, length, gain in [
		(1.0, 0.0, 0.28, 0.48),
		(1.25, 0.11, 0.30, 0.50),
		(1.5, 0.22, 0.38, 0.55),
		(2.0, 0.34, 0.85, 0.68),
		(1.5, 0.34, 0.82, 0.38),
		(1.0, 0.34, 0.80, 0.34),
	]:
		st = int(onset * RATE)
		L = min(n - st, int(length * RATE))
		tt = np.arange(L) / RATE
		hz = root * ratio
		brass = (np.sin(2.0 * np.pi * hz * tt) * 0.62 + np.sin(2.0 * np.pi * hz * 2.0 * tt) * 0.26
				+ np.sin(2.0 * np.pi * hz * 3.0 * tt) * 0.14)
		env = np.minimum(1.0, tt / 0.015) * np.exp(-tt * (2.6 if length > 0.5 else 6.5))
		fanfare[st:st + L] += brass * env * gain
	hit = layer(np.zeros(n), thump(0.28, 150.0, 58.0, 0.09), 0.34, 0.34)[:n]
	shimmer = layer(np.zeros(n), sparkle(0.75, 460 + seed), 0.45, 0.34)[:n]
	return _finish_synth(fanfare + hit + shimmer, hp_hz=55.0, drive=1.16, tail_s=0.22)


def synth_boss_roar(seed: int) -> np.ndarray:
	"""Monumental multi-phase boss roar: deep growling brass sweep + menacing overtone."""
	rng = np.random.default_rng(4700 + seed * 61)
	dur = 1.15
	n = int(dur * RATE)
	t = np.arange(n) / RATE
	f0 = 96.0 if seed == 1 else 88.0
	freq = f0 * (1.28 - 0.42 * (t / dur)) + 9.0 * np.sin(2.0 * np.pi * 17.0 * t)
	ph = 2.0 * np.pi * np.cumsum(freq) / RATE
	growl = (np.sin(ph) * 0.58 + np.sin(ph * 2.0) * 0.32 + np.sin(ph * 3.01) * 0.26
			+ np.sin(ph * 5.02) * 0.14 + np.sin(ph * 1.032) * 0.35)
	env = np.minimum(1.0, t / 0.07) * np.exp(-np.maximum(0.0, t - 0.32) * 2.8)
	noise = rng.standard_normal(n)
	grit = highpass(lowpass(noise, 1800.0), 280.0) * env * 0.45
	sub = layer(np.zeros(n), thump(0.55, 118.0, 34.0, 0.22), 0.65, 0.03)[:n]
	shriek_hz = (380.0 + seed * 24.0) * (1.0 - 0.32 * t / dur)
	shriek = np.sin(2.0 * np.pi * np.cumsum(shriek_hz) / RATE) * np.exp(-((t - 0.24) / 0.20) ** 2) * 0.28
	return _finish_synth(growl * env + grit + sub + shriek, hp_hz=32.0, drive=1.42, tail_s=0.22)


def build() -> None:
	OUT.mkdir(parents=True, exist_ok=True)
	wanted = {f"{name}_{i + 1}.ogg" for name, takes in PICKS.items() for i in range(len(takes))}
	wanted |= {f"{name}_{i + 1}.ogg" for name, count in SYNTH_COUNTS.items() for i in range(count)}
	for old in OUT.glob("*.ogg"):
		if old.name not in wanted:
			old.unlink()
	for name, takes in PICKS.items():
		for i, n in enumerate(takes):
			_, x = build_one(name, n)
			encode(OUT / f"{name}_{i + 1}.ogg", x)
			print(f"{name}_{i + 1}.ogg  {len(x) / RATE:.2f} s")
	synth_fns = {
		"kazan_ult": synth_kazan_ult,
		"nyx_ult": synth_nyx_ult,
		"laser_shot": synth_laser_shot,
		"laser_bounce": synth_laser_bounce,
		"bramble_grow": synth_bramble_grow,
		"prism_lock": synth_prism_lock,
		"prism_shatter": synth_prism_shatter,
		"trigger_beep": synth_trigger_beep,
		"trigger_boom": synth_trigger_boom,
		"wings_flap": synth_wings_flap,
		"orb_time": synth_orb_time,
		"orb_dark": synth_orb_dark,
		"orb_lava": synth_orb_lava,
		"orb_space": synth_orb_space,
		"orb_chaos": synth_orb_chaos,
		"jump_pad": synth_jump_pad,
		"icicle_fall": synth_icicle_fall,
		"switch_toggle": synth_switch_toggle,
		"revive_chime": synth_revive_chime,
		"trial_target": synth_trial_target,
		"medal_win": synth_medal_win,
		"boss_roar": synth_boss_roar,
	}
	for name, count in SYNTH_COUNTS.items():
		for i in range(count):
			x = synth_fns[name](i + 1)
			encode(OUT / f"{name}_{i + 1}.ogg", x)
			print(f"{name}_{i + 1}.ogg  {len(x) / RATE:.2f} s (synth)")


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
