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

# Deterministic synthesized signature cues for heroes built purely in Python/NumPy
# (no external API needed; bit-exact output alongside PICKS).
SYNTH_COUNTS: dict[str, int] = {
	"kazan_ult": 2,
	"nyx_ult": 2,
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
	synth_fns = {"kazan_ult": synth_kazan_ult, "nyx_ult": synth_nyx_ult}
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
