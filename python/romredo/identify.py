"""Work out which Nintendo system a dump belongs to, from its header."""
import os
import zlib
import hashlib

GB_LOGO = bytes.fromhex("ceed6666cc0d000b")
# The same Nintendo logo is on GBA and DS carts: at 0x04 on a GBA, at 0xC0 on a DS.
GBA_LOGO = bytes.fromhex("24ffae51699aa221")


def _text(raw):
    return raw.split(b"\0")[0].decode("ascii", "replace").strip()


def console_of(head, ext, size):
    """Return (console, title, game code)."""
    if head[0x1C:0x20] == b"\xc2\x33\x9f\x3d":
        return "GameCube", _text(head[0x20:0x60]), _text(head[:6])
    if head[0x18:0x1C] == b"\x5d\x1c\x9e\xa3":
        return "Wii", _text(head[0x20:0x60]), _text(head[:6])
    if head[:4] == b"WBFS":
        return "Wii", _text(head[0x220:0x260]), _text(head[0x200:0x206])
    if head[:4] in (b"RVZ\x01", b"WIA\x01"):
        return ("Wii" if head[0x4B] == 2 else "GameCube"), _text(head[0x78:0xB8]), _text(head[0x58:0x5E])
    if head[0x100:0x104] == b"NCSD" or ext in (".3ds", ".cci", ".cia"):
        return "Nintendo 3DS", "", ""
    if head[:4] == b"PFS0" or head[0x100:0x104] == b"HEAD" or ext in (".nsp", ".xci"):
        return "Nintendo Switch", "", ""
    if head[:4] in (b"\x80\x37\x12\x40", b"\x37\x80\x40\x12", b"\x40\x12\x37\x80"):
        h = bytearray(head[:0x40])
        if h[0] == 0x37:
            h[0::2], h[1::2] = h[1::2], h[0::2]
        elif h[0] == 0x40:
            h = bytearray(b"".join(bytes(h[i:i + 4][::-1]) for i in range(0, 0x40, 4)))
        return "Nintendo 64", _text(bytes(h[0x20:0x34])), _text(bytes(h[0x3B:0x3F]))
    if head[4:12] == GBA_LOGO:
        return "Game Boy Advance", _text(head[0xA0:0xAC]), _text(head[0xAC:0xB0])
    if head[0x104:0x10C] == GB_LOGO:
        color = head[0x143] in (0x80, 0xC0)
        return ("Game Boy Color" if color else "Game Boy"), _text(head[0x134:0x143]), ""
    if head[:4] == b"NES\x1a":
        return "NES", "", ""
    if head[0xC0:0xC8] == GBA_LOGO or ext in (".nds", ".dsi", ".srl"):
        return "Nintendo DS", _text(head[0:12]), _text(head[12:16])
    for base in (0x7FC0, 0xFFC0, 0x81C0, 0x101C0):
        if base + 0x20 <= len(head):
            total = int.from_bytes(head[base + 0x1C:base + 0x1E], "little") + \
                int.from_bytes(head[base + 0x1E:base + 0x20], "little")
            if total == 0xFFFF:
                return "SNES", _text(head[base:base + 21]), ""
    by_ext = {".sfc": "SNES", ".smc": "SNES", ".nes": "NES", ".gb": "Game Boy",
              ".gbc": "Game Boy Color", ".gba": "Game Boy Advance", ".z64": "Nintendo 64",
              ".n64": "Nintendo 64", ".v64": "Nintendo 64", ".iso": "GameCube", ".vb": "Virtual Boy"}
    return by_ext.get(ext, "Unknown"), "", ""


def identify(path):
    size = os.path.getsize(path)
    ext = os.path.splitext(path)[1].lower()
    crc, sha1 = 0, hashlib.sha1()
    with open(path, "rb") as f:
        head = f.read(0x10400)
        f.seek(0)
        while block := f.read(1 << 22):
            crc = zlib.crc32(block, crc)
            sha1.update(block)
    console, title, code = console_of(head, ext, size)
    return {"console": console, "title": title, "code": code, "size": size,
            "crc32": f"{crc:08x}", "sha1": sha1.hexdigest()}
