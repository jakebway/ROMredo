"""Patch engine tests. Reference patches come from xdelta3 and RomPatcher.js when present
(set ROMPATCHER_DIR); small hand-built patches always run."""
import pathlib
import json
import os
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "python"), os.path.join(ROOT, "app_packages")]
from romredo import engine, identify, patchers  # noqa: E402

RPJS = os.environ.get("ROMPATCHER_DIR")


def roms(size=700_000, seed=1):
    r = random.Random(seed)
    base = bytearray(r.randbytes(size))
    base[1000:60000] = bytes(59000)
    new = bytearray(base)
    for _ in range(300):
        at = r.randrange(0, size - 300)
        new[at:at + r.randrange(1, 200)] = r.randbytes(r.randrange(1, 200))
    new[2000:2000] = b"inserted text " * 500          # shifts everything after it
    new += new[100_000:220_000] + b"\x42" * 5000       # copies and a run
    return bytes(base), bytes(new)


class Base(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)

    def file(self, name, data):
        path = os.path.join(self.dir, name)
        with open(path, "wb") as f:
            f.write(data)
        return path

    def run_patch(self, rom, patch):
        out = os.path.join(self.dir, "out.bin")
        engine.apply_patch(self.file("rom.bin", rom), self.file("p", patch), out)
        with open(out, "rb") as f:
            return f.read()


@unittest.skipUnless(shutil.which("xdelta3"), "xdelta3 not installed")
class XDelta(Base):
    def make(self, a, b, *flags):
        out = os.path.join(self.dir, "d.xdelta")
        subprocess.run(["xdelta3", "-e", "-f", *flags, "-s", self.file("a", a), self.file("b", b), out], check=True)
        with open(out, "rb") as f:
            return f.read()

    def test_variants(self):
        a, b = roms()
        for flags in ([], ["-S", "none"], ["-S", "lzma"], ["-9"], ["-S", "lzma", "-W", "16384"],
                      ["-n", "-A"], ["-B", "524288"]):
            with self.subTest(flags=flags):
                self.assertEqual(self.run_patch(a, self.make(a, b, *flags)), b)

    def test_wrong_rom(self):
        a, b = roms()
        patch = self.make(a, b)
        with self.assertRaises(patchers.PatchError):
            self.run_patch(roms(seed=2)[0], patch)

    def test_truncated(self):
        a, b = roms()
        with self.assertRaises(patchers.PatchError):
            self.run_patch(a, self.make(a, b)[:-50])


@unittest.skipUnless(RPJS, "RomPatcher.js not available")
class AgainstRomPatcher(Base):
    def make(self, fmt, a, b):
        script = """
const RP=require(process.argv[1]+'/rom-patcher-js/RomPatcher');
const fs=require('fs');
const p=RP.createPatch(new BinFile(process.argv[2]),new BinFile(process.argv[3]),process.argv[4]);
fs.writeFileSync(process.argv[5],Buffer.from(p.export()._u8array));
"""
        out = os.path.join(self.dir, "patch." + fmt)
        subprocess.run(["node", "-e", script, RPJS, self.file("a", a), self.file("b", b), fmt, out],
                       check=True, stdout=subprocess.DEVNULL)
        with open(out, "rb") as f:
            return f.read()

    def test_formats(self):
        a, b = roms(150_000)
        for fmt in ("ips", "ebp", "bps", "ups", "ppf", "aps", "apsgba"):
            with self.subTest(fmt=fmt):
                try:
                    patch = self.make(fmt, a, b)
                except subprocess.CalledProcessError:
                    self.skipTest(f"reference tool cannot create {fmt}")
                got = self.run_patch(a, patch)
                self.assertEqual(len(got), len(b))
                self.assertTrue(got == b, f"{fmt} output differs")


class HandMade(Base):
    def test_ips_rle_and_extend(self):
        patch = b"PATCH" + b"\0\0\2" + b"\0\2" + b"hi" + b"\0\0\x0a" + b"\0\0" + b"\0\3" + b"z" + b"EOF"
        self.assertEqual(self.run_patch(b"abcdefgh", patch), b"abhiefgh\0\0zzz")

    def test_bps_overlapping_copy_and_bad_source(self):
        def n(v):
            out = bytearray()
            while True:
                x, v = v & 0x7F, v >> 7
                if not v:
                    return bytes(out + bytes([x | 0x80]))
                out.append(x)
                v -= 1
        src, dst = b"abcd", b"XYXYXYXY"
        body = b"BPS1" + n(4) + n(8) + n(0) + n(((2 - 1) << 2) | 1) + b"XY" + n(((6 - 1) << 2) | 3) + n(0)
        body += struct.pack("<II", zlib.crc32(src), zlib.crc32(dst))
        patch = body + struct.pack("<I", zlib.crc32(body))
        self.assertEqual(self.run_patch(src, patch), dst)
        with self.assertRaises(patchers.PatchError):
            self.run_patch(b"nope", patch)

    def test_unknown_format_leaves_no_output(self):
        with self.assertRaises(patchers.PatchError):
            self.run_patch(b"abc", b"garbage")
        self.assertFalse(os.path.exists(os.path.join(self.dir, "out.bin")))

    def test_zip_cannot_escape(self):
        zpath = os.path.join(self.dir, "z.zip")
        with zipfile.ZipFile(zpath, "w") as z:
            z.writestr("../../evil.ips", "PATCHEOF")
            z.writestr("notes.txt", "x")
        files = engine.unpack(zpath, os.path.join(self.dir, "u"), [".ips"])
        self.assertEqual(len(files), 1)
        self.assertTrue(files[0]["path"].startswith(os.path.join(self.dir, "u") + os.sep))

    def test_identify(self):
        nds = bytearray(0x200)
        nds[0:11] = b"POKEMON HG\0"
        nds[12:16] = b"IPKE"
        nds[0xC0:0xC8] = identify.GBA_LOGO          # real DS carts carry the logo here
        self.assertEqual(identify.identify(self.file("a.nds", bytes(nds)))["console"], "Nintendo DS")
        for name in ("a.nds", "renamed.bin"):
            info = identify.identify(self.file(name, bytes(nds)))
            self.assertEqual((info["console"], info["code"]), ("Nintendo DS", "IPKE"))
        gba = bytearray(0x200)
        gba[4:12] = identify.GBA_LOGO
        gba[0xAC:0xB0] = b"BPEE"
        info = identify.identify(self.file("a.gba", bytes(gba)))
        self.assertEqual((info["console"], info["code"]), ("Game Boy Advance", "BPEE"))
        # the extension wins, even over a header that looks like something else
        for ext, console in identify.EXTENSIONS.items():
            self.assertEqual(identify.console_of(bytes(gba), ext)[0], console, ext)
        self.assertEqual(identify.console_of(b"", ".iso")[0], "Unknown")
        swift = pathlib.Path(__file__).resolve().parents[1].joinpath("Sources", "Model.swift").read_text()
        for ext in list(identify.EXTENSIONS) + ["." + e for e in identify.SHARED_EXTS if e != "bin"]:
            self.assertIn(f'"{ext[1:]}"', swift)
        n64 = bytearray(0x40)
        n64[:4] = b"\x80\x37\x12\x40"
        n64[0x3B:0x3F] = b"CZLE"
        swapped = bytearray(n64)
        swapped[0::2], swapped[1::2] = n64[1::2], n64[0::2]
        for name, data in (("a.z64", n64), ("a.v64", swapped)):
            info = identify.identify(self.file(name, bytes(data)))
            self.assertEqual((info["console"], info["code"]), ("Nintendo 64", "CZLE"))

    def test_hgss_rejects_other_games_without_crashing(self):
        reply = json.loads(engine.handle(json.dumps(
            {"op": "hgss", "rom": self.file("x.nds", bytes(0x200)), "out": os.path.join(self.dir, "o")})))
        self.assertFalse(reply["ok"])
        self.assertIn("HeartGold", reply["error"])

    def test_hgss_patcher_imports(self):
        from onescreen import rom, themes
        self.assertTrue(callable(rom.patch))
        self.assertIn("heartgold", themes.THEMES)


if __name__ == "__main__":
    unittest.main()
