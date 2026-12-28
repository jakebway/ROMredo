#!/usr/bin/env python3
"""Fetch the pinned third-party Python the app ships: 1ScreenHGSS, ndspy, crcmod.
Also builds catalog/padmint.json from the pinned PadMint checkout."""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEST = ROOT / "app_packages"
HGSS = ("https://github.com/yabi4/1ScreenHGSS", "0f48156b1b1614246b94d2dd9ed4c9429048413c")
PADMINT = ("https://github.com/chrissotraidis/padmint", (ROOT / "padmint.ref").read_text().strip())


def checkout(url, sha, folder):
    for args in (["init", "-q"], ["fetch", "-q", "--depth", "1", url, sha], ["checkout", "-q", "FETCH_HEAD"]):
        subprocess.run(["git", "-C", str(folder), *args], check=True)


def main():
    shutil.rmtree(DEST, ignore_errors=True)
    DEST.mkdir()
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        (tmp / "hgss").mkdir()
        checkout(*HGSS, tmp / "hgss")
        shutil.copytree(tmp / "hgss/onescreen", DEST / "onescreen")
        shutil.copy(tmp / "hgss/LICENSE", DEST / "onescreen/LICENSE")
        # pure-Python sources only: nothing compiled for the build machine may slip in
        subprocess.run([sys.executable, "-m", "pip", "download", "-q", "--no-deps", "--no-binary=:all:",
                        "-d", str(tmp / "src"), "ndspy==4.2.0", "crcmod==1.7"], check=True)
        for archive in (tmp / "src").iterdir():
            shutil.unpack_archive(archive, tmp / "un")
        shutil.copytree(next((tmp / "un").glob("ndspy-*")) / "ndspy", DEST / "ndspy")
        shutil.copytree(next((tmp / "un").glob("crcmod-*")) / "python3/crcmod", DEST / "crcmod",
                        ignore=shutil.ignore_patterns("*.c", "*.so"))
        (tmp / "pm").mkdir()
        checkout(*PADMINT, tmp / "pm")
        games = []
        for f in sorted((tmp / "pm/catalog").glob("*.json")):
            if "repo_url" not in json.loads(f.read_text()):
                continue
            d = json.loads(f.read_text())
            games.append({"id": d["id"], "name": d.get("name") or (d.get("manifest") or {}).get("name", d["id"]),
                          "game": d.get("game") or (d.get("manifest") or {}).get("game", ""), "repo": d.get("repo_url", ""),
                          "ios": "ios" in d.get("player_targets", []),
                          "github": bool(d.get("github_build")),
                          "private": bool(d.get("github_build_private")),
                          "codes": d.get("game_ids") or [], "help": d.get("player_help") or d["repo_url"]})
        (ROOT / "catalog/padmint.json").write_text(json.dumps(games, indent=1) + "\n")
    print(f"vendored into {DEST}; {len(games)} PadMint games")


if __name__ == "__main__":
    main()
