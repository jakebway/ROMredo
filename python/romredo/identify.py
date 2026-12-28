"""Work out which Nintendo system a dump belongs to, from its file extension."""
import os
import zlib
import hashlib

GB_LOGO = bytes.fromhex("ceed6666cc0d000b")
# The same Nintendo logo is on GBA and DS carts: at 0x04 on a GBA, at 0xC0 on a DS.
GBA_LOGO = bytes.fromhex("24ffae51699aa221")


def _text(raw):
    return raw.split(b"\0")[0].decode("ascii", "replace").strip()


# The file extension decides the system. Emulators pick files the same way
# (libretro core docs and the Emulation General "File type" list).
BY_EXT = {
    "Nintendo DS": "nds dsi srl ids",
    "Game Boy Advance": "gba",
    "Game Boy Color": "gbc",
    "Game Boy": "gb",
    "NES": "nes fds unf unif",
    "SNES": "sfc smc fig swc",
    "Nintendo 64": "z64 n64 v64 ndd",
    "Virtual Boy": "vb vboy",
    "GameCube": "gcm tgc",
    "Wii": "wbfs wad",
    "Nintendo 3DS": "3ds 3dz cci cxi cia",
    "Nintendo Switch": "nsp xci nro nca nso",
}
EXTENSIONS = {"." + e: console for console, exts in BY_EXT.items() for e in exts.split()}
# Used by both GameCube and Wii, or by anything at all: the header has to settle it.
SHARED_EXTS = "iso rvz wia gcz ciso bin".split()


def sniff(head):
    """Console from the header alone, for extensions that do not name one."""
    if head[0x1C:0x20] == b"\xc2\x33\x9f\x3d":
        return "GameCube"
    if head[0x18:0x1C] == b"\x5d\x1c\x9e\xa3" or head[:4] == b"WBFS":
        return "Wii"
    if head[:4] in (b"RVZ\x01", b"WIA\x01"):
        return "Wii" if head[0x4B:0x4C] == b"\x02" else "GameCube"
    if head[:4] == b"\x01\xc0\x0b\xb1":                      # GCZ; sub-type 1 is Wii
        return "Wii" if head[4:8] == b"\x01\0\0\0" else "GameCube"
    if head[:4] == b"CISO" and len(head) > 0x8020:           # disc starts after the block map
        return sniff(head[0x8000:])
    if head[:4] in (b"\x80\x37\x12\x40", b"\x37\x80\x40\x12", b"\x40\x12\x37\x80"):
        return "Nintendo 64"
    if head[4:12] == GBA_LOGO:
        return "Game Boy Advance"
    if head[0xC0:0xC8] == GBA_LOGO:
        return "Nintendo DS"
    if head[0x104:0x10C] == GB_LOGO:
        return "Game Boy Color" if head[0x143:0x144] in (b"\x80", b"\xc0") else "Game Boy"
    if head[:4] == b"NES\x1a":
        return "NES"
    if head[0x100:0x104] == b"NCSD":
        return "Nintendo 3DS"
    if head[:4] == b"PFS0" or head[0x100:0x104] == b"HEAD":
        return "Nintendo Switch"
    return "Unknown"


def details(console, head):
    """Title and game code from the header, where this console keeps them."""
    if console in ("GameCube", "Wii"):
        if head[:4] == b"WBFS":
            return _text(head[0x220:0x260]), _text(head[0x200:0x206])
        if head[:4] in (b"RVZ\x01", b"WIA\x01"):
            return _text(head[0x78:0xB8]), _text(head[0x58:0x5E])
        if head[:4] == b"CISO":
            head = head[0x8000:]
        if head[0x1C:0x20] == b"\xc2\x33\x9f\x3d" or head[0x18:0x1C] == b"\x5d\x1c\x9e\xa3":
            return _text(head[0x20:0x60]), _text(head[:6])
    if console == "Nintendo DS":
        return _text(head[0:12]), _text(head[12:16])
    if console == "Game Boy Advance":
        return _text(head[0xA0:0xAC]), _text(head[0xAC:0xB0])
    if console in ("Game Boy", "Game Boy Color"):
        return _text(head[0x134:0x143]), ""
    if console == "Nintendo 64" and len(head) >= 0x40:
        h = bytearray(head[:0x40])
        if h[0] == 0x37:
            h[0::2], h[1::2] = h[1::2], h[0::2]
        elif h[0] == 0x40:
            h = bytearray(b"".join(bytes(h[i:i + 4][::-1]) for i in range(0, 0x40, 4)))
        return _text(bytes(h[0x20:0x34])), _text(bytes(h[0x3B:0x3F]))
    if console == "SNES":
        for base in (0x7FC0, 0xFFC0, 0x81C0, 0x101C0):
            if base + 0x20 <= len(head):
                total = int.from_bytes(head[base + 0x1C:base + 0x1E], "little") + \
                    int.from_bytes(head[base + 0x1E:base + 0x20], "little")
                if total == 0xFFFF:
                    return _text(head[base:base + 21]), ""
    return "", ""


def console_of(head, ext):
    """Return (console, title, game code)."""
    console = EXTENSIONS.get(ext) or sniff(head)
    return (console, *details(console, head))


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
    console, title, code = console_of(head, ext)
    return {"console": console, "title": title, "code": code, "size": size,
            "crc32": f"{crc:08x}", "sha1": sha1.hexdigest()}
