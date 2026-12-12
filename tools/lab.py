#!/usr/bin/env python3
"""A local, synchronous adapter for The Last Arrow's original PlayerInputFrame."""

import argparse
from collections import Counter
import json
import math
import os
from pathlib import Path
import select
import struct
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]


class Arena:
    """Drive a dedicated Godot simulation through pipes, without a broker."""

    def __init__(self, *, package=False):
        src = (["--main-pack", str(ROOT / "build/linux/TheLastArrow.pck")] if package
               else ["--path", str(ROOT / "game")])
        command = [os.getenv("GODOT", "godot"), "--headless", *src, "--script", str(ROOT / "tools/lab.gd")]
        self.proc = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self._pending = b""

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=4)
        except (BrokenPipeError, subprocess.TimeoutExpired):
            self.proc.kill()
            self.proc.wait()
        finally:
            self.proc.stdout.close()

    def _request(self, payload):
        body = json.dumps(payload, allow_nan=False, separators=(",", ":")).encode()
        if len(body) > 16384:
            raise ValueError("Mensagem acima de 16 KiB")
        self.proc.stdin.write(struct.pack("<I", len(body)) + body)
        self.proc.stdin.flush()
        deadline = time.monotonic() + 30
        stream = self.proc.stdout.fileno()
        while True:
            if b"\n" not in self._pending:
                left = deadline - time.monotonic()
                if left <= 0 or not select.select([stream], [], [], left)[0]:
                    self.close()
                    raise TimeoutError("A simulação não respondeu")
                data = os.read(stream, 65536)
                if not data:
                    raise RuntimeError("Godot encerrou antes de responder")
                self._pending += data
                continue
            line, _, self._pending = self._pending.partition(b"\n")
            if not line.startswith(b"TLA1 "):
                continue
            response = json.loads(line[5:])
            if response.get("version") != 1:
                raise RuntimeError("Protocolo incompatível")
            if "error" in response:
                raise ValueError(response["error"])
            return response

    def start(self, **config):
        return self._request({"op": "start", "config": config})["state"]

    def step(self, frames=(), *, ticks=1):
        result = self._request({"op": "step", "frames": frames, "ticks": ticks})
        return result["state"], result["events"]


def play(state, index=0):
    """A small example policy that only sees the public match state."""
    player = state["fighters"][index]
    rivals = [f for f in state["fighters"] if f["alive"] and f["id"] != index]
    if not player["alive"] or not rivals or state["phase"] != "playing":
        return {}
    x, y = player["pos"]
    offsets = [((foe["pos"][0] - x + 800) % 1600 - 800,
                (foe["pos"][1] - y + 450) % 900 - 450) for foe in rivals]
    dx, dy = min(offsets, key=lambda p: math.hypot(*p))
    length = max(1, math.hypot(dx, dy))
    tick = state["tick"]
    return {
        "axis": (1 if dx > 0 else -1) if abs(dx) > 42 else 0,
        "aim": {"x": dx / length, "y": -dy / length},
        "jumpPressed": player["grounded"] and (dy < -45 or tick % 180 < 10),
        "jumpHeld": dy < -32,
        "shootPressed": bool(player["ammo"]) and 90 < length < 520 and tick % 48 < 8,
        "meleePressed": length < 84,
        "ultimatePressed": 85 < length < 160 and player["ult_cd"] <= 0,
        "dashPrimaryPressed": length > 450 and tick % 180 < 8,
    }


def demo(package=False):
    with Arena(package=package) as game:
        state = game.start(map="moss", mode="versus", agents=1, bots=1, seed=27, target=3)
        counts = Counter()
        while state["phase"] != "matchover":
            n = 8 if state["phase"] == "playing" else 60
            state, events = game.step([play(state)], ticks=n)
            counts.update(e["type"] for e in events)
            if state["tick"] > 120 * 600:
                raise TimeoutError("A partida ultrapassou dez minutos de simulação")
        result = {"winner": state["winner"], "score": [f["score"] for f in state["fighters"]],
                  "rounds": state["round"], "ticks": state["tick"], "events": counts}
        print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--package", action="store_true", help="Usar o PCK exportado")
    demo(cli.parse_args().package)
