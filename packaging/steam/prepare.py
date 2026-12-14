#!/usr/bin/env python3
"""Validate the Linux depot and write a local SteamPipe manifest. No network I/O."""

import argparse
import os
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CONTENT = ROOT / "build" / "linux"
OUTPUT = ROOT / "build" / "steam"
GAME = "TheLastArrow.x86_64"
PACK = "TheLastArrow.pck"
LICENSES = {
    "Godot-COPYRIGHT.txt",
    "Godot-LICENSE.txt",
    "ark-pixel-OFL.txt",
    "micro5-OFL.txt",
}


def check(content):
    expected = {GAME, PACK} | {f"licenses/{f}" for f in LICENSES}
    if not content.is_dir() or content.is_symlink():
        raise ValueError("Crie o pacote com tools/build-linux.sh")
    actual = set()
    for f in content.rglob("*"):
        if f.is_symlink():
            raise ValueError(f"Link simbólico no depot {f}")
        if f.is_dir():
            continue
        if not f.is_file() or not f.stat().st_size:
            raise ValueError(f"Arquivo inválido {f}")
        actual.add(f.relative_to(content).as_posix())
    if actual != expected:
        raise ValueError(f"Arquivos inesperados ou ausentes {sorted(actual ^ expected)}")
    with (content / GAME).open("rb") as game:
        header = game.read(20)
    if header[:6] != b"\x7fELF\x02\x01" or header[18:20] != b"\x3e\x00":
        raise ValueError("O executável precisa ser ELF x86-64")
    if not os.access(content / GAME, os.X_OK):
        raise ValueError("Executável sem permissão de execução")
    with (content / PACK).open("rb") as pack:
        if pack.read(4) != b"GDPC":
            raise ValueError("Pacote Godot inválido")
    for name in LICENSES:
        if (content / "licenses" / name).read_bytes() != (HERE.parent / "licenses" / name).read_bytes():
            raise ValueError(f"Licença divergente {name}")
    return sorted(actual)


def manifest(app, depot, *, preview=True):
    for value in (app, depot):
        if not re.fullmatch("[1-9][0-9]{0,9}", value or "") or int(value) >= 2**32:
            raise ValueError("Defina TLA_APP_ID e TLA_DEPOT_ID com os IDs numéricos do jogo")
    project = (ROOT / "game/project.godot").read_text(encoding="utf-8")
    version = re.search(r'^config/version="([0-9.]+)"$', project, re.MULTILINE).group(1)
    vdf = (HERE / "app_build.vdf.in").read_text(encoding="utf-8")
    return (vdf.replace("@APP_ID@", app).replace("@DEPOT_ID@", depot)
            .replace("@VERSION@", version).replace("@PREVIEW@", "1" if preview else "0"))


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    modes = cli.add_mutually_exclusive_group()
    modes.add_argument("--check", action="store_true", help="Verificar só os arquivos")
    modes.add_argument("--upload-manifest", action="store_true", help="Gerar VDF de envio, sem executá-lo")
    args = cli.parse_args()
    try:
        files = check(CONTENT)
        print("Depot Linux conferido com %d arquivos." % len(files))
        if args.check:
            return
        text = manifest(os.getenv("TLA_APP_ID"), os.getenv("TLA_DEPOT_ID"), preview=not args.upload_manifest)
        (OUTPUT / "output").mkdir(parents=True, exist_ok=True)
        target = OUTPUT / ("app_build_upload.vdf" if args.upload_manifest else "app_build_preview.vdf")
        target.write_text(text, encoding="utf-8")
        print(target)
    except (ValueError, OSError) as exc:
        cli.error(str(exc))


if __name__ == "__main__":
    main()
