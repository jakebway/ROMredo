"""Standard ROM patch formats: IPS, BPS, UPS, PPF, APS (N64 and GBA), VCDIFF/xdelta3.

Every function takes (source_path, patch_bytes, output_path). The source is
memory-mapped and never modified, so large disc images do not have to fit in RAM
for xdelta patches.
"""
import lzma
import mmap
import struct
import zlib


class PatchError(Exception):
    pass


WRONG_ROM = ("This patch was made for a different dump than the one you picked "
             "(checksum mismatch). Check the region and revision the patch asks for.")


def _source(path):
    f = open(path, "rb")
    try:
        return mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
    except ValueError:
        raise PatchError("The ROM file is empty.")
    finally:
        f.close()


def _crc(data):
    crc = 0
    view = memoryview(data)
    for i in range(0, len(view), 1 << 22):
        crc = zlib.crc32(view[i:i + (1 << 22)], crc)
    view.release()
    return crc


def _write(path, data):
    with open(path, "wb") as f:
        f.write(data)


def _resize(buf, size):
    if len(buf) < size:
        buf.extend(bytes(size - len(buf)))


# --- IPS / IPS32 ------------------------------------------------------------

def ips(src_path, patch, out_path):
    if patch[:5] == b"PATCH":
        width, eof = 3, b"EOF"
    elif patch[:5] == b"IPS32":
        width, eof = 4, b"EEOF"
    else:
        raise PatchError("Not an IPS patch.")
    out = bytearray(_source(src_path))
    p = 5
    while True:
        head = patch[p:p + width]
        if head == eof:
            p += width
            break
        if len(head) < width or p + width + 2 > len(patch):
            raise PatchError("The IPS patch is cut off.")
        off = int.from_bytes(head, "big")
        size = int.from_bytes(patch[p + width:p + width + 2], "big")
        p += width + 2
        if size:
            chunk = patch[p:p + size]
            p += size
        else:
            size = int.from_bytes(patch[p:p + 2], "big")
            chunk = patch[p + 2:p + 3] * size
            p += 3
        if len(chunk) != size:
            raise PatchError("The IPS patch is cut off.")
        _resize(out, off + size)
        out[off:off + size] = chunk
    # optional truncation extension (EBP files put JSON here instead)
    if len(patch) - p == width:
        del out[int.from_bytes(patch[p:], "big"):]
    _write(out_path, out)


# --- BPS / UPS --------------------------------------------------------------

def _number(patch, p):
    value, shift = 0, 1
    while True:
        x = patch[p]
        p += 1
        value += (x & 0x7F) * shift
        if x & 0x80:
            return value, p
        shift <<= 7
        value += shift


def _footer(patch):
    if len(patch) < 16 or zlib.crc32(patch[:-4]) != struct.unpack("<I", patch[-4:])[0]:
        raise PatchError("The patch file is damaged (its own checksum is wrong).")
    return struct.unpack("<III", patch[-12:])


def bps(src_path, patch, out_path):
    if patch[:4] != b"BPS1":
        raise PatchError("Not a BPS patch.")
    src_crc, dst_crc, _ = _footer(patch)
    src = _source(src_path)
    p = 4
    src_size, p = _number(patch, p)
    dst_size, p = _number(patch, p)
    meta, p = _number(patch, p)
    p += meta
    if len(src) != src_size or _crc(src) != src_crc:
        raise PatchError(WRONG_ROM)
    out = bytearray(dst_size)
    o = src_rel = dst_rel = 0
    end = len(patch) - 12
    while p < end:
        data, p = _number(patch, p)
        action, length = data & 3, (data >> 2) + 1
        if o + length > dst_size:
            raise PatchError("The BPS patch writes past the end of the game.")
        if action == 0:
            out[o:o + length] = src[o:o + length]
        elif action == 1:
            out[o:o + length] = patch[p:p + length]
            p += length
        else:
            data, p = _number(patch, p)
            step = -(data >> 1) if data & 1 else data >> 1
            if action == 2:
                src_rel += step
                out[o:o + length] = src[src_rel:src_rel + length]
                src_rel += length
            else:
                dst_rel += step
                if not 0 <= dst_rel < o:
                    raise PatchError("The BPS patch is damaged.")
                _copy_within(out, dst_rel, o, length)
                dst_rel += length
        o += length
    if len(out) != dst_size or zlib.crc32(out) != dst_crc:
        raise PatchError("Patching produced the wrong result (checksum mismatch).")
    _write(out_path, out)


def _copy_within(buf, frm, to, length):
    """Byte-by-byte copy semantics (overlap repeats the pattern), done in runs."""
    gap = to - frm
    if gap >= length:
        buf[to:to + length] = buf[frm:frm + length]
    else:
        pattern = bytes(buf[frm:to])
        buf[to:to + length] = (pattern * (length // gap + 1))[:length]


def ups(src_path, patch, out_path):
    if patch[:4] != b"UPS1":
        raise PatchError("Not a UPS patch.")
    src_crc, dst_crc, _ = _footer(patch)
    src = _source(src_path)
    p = 4
    in_size, p = _number(patch, p)
    out_size, p = _number(patch, p)
    crc = _crc(src)
    if crc == src_crc and len(src) == in_size:
        size, want = out_size, dst_crc
    elif crc == dst_crc and len(src) == out_size:
        size, want = in_size, src_crc  # UPS patches also undo themselves
    else:
        raise PatchError(WRONG_ROM)
    out = bytearray(src[:size])
    _resize(out, size)
    o = 0
    end = len(patch) - 12
    while p < end:
        skip, p = _number(patch, p)
        o += skip
        stop = patch.index(0, p)
        length = stop - p
        n = max(0, min(length, size - o))
        if n:
            mixed = int.from_bytes(out[o:o + n], "little") ^ int.from_bytes(patch[p:p + n], "little")
            out[o:o + n] = mixed.to_bytes(n, "little")
        o += length + 1
        p = stop + 1
    if zlib.crc32(out) != want:
        raise PatchError("Patching produced the wrong result (checksum mismatch).")
    _write(out_path, out)


# --- PPF --------------------------------------------------------------------

def ppf(src_path, patch, out_path):
    magic = patch[:5]
    if magic not in (b"PPF10", b"PPF20", b"PPF30"):
        raise PatchError("Not a PPF patch.")
    out = bytearray(_source(src_path))
    version = magic[3] - 48
    end, p, width, undo = len(patch), 56, 4, False
    if version == 2:
        if len(out) != struct.unpack_from("<I", patch, 56)[0]:
            raise PatchError(WRONG_ROM)
        if out[0x9320:0x9720] != patch[60:1084]:
            raise PatchError(WRONG_ROM)
        p = 1084
    elif version == 3:
        image_type, block, undo = patch[56], patch[57], bool(patch[58])
        width, p = 8, 60
        if block:
            start = 0x80A0 if image_type else 0x9320
            if out[start:start + 1024] != patch[60:1084]:
                raise PatchError(WRONG_ROM)
            p = 1084
    # drop the optional FILE_ID.DIZ trailer
    tail = patch.rfind(b"@END_FILE_ID.DIZ")
    if version > 1 and tail != -1:
        begin = patch.rfind(b"@BEGIN_FILE_ID.DIZ")
        if begin != -1:
            end = begin
    while p + width + 1 <= end:
        off = int.from_bytes(patch[p:p + width], "little")
        n = patch[p + width]
        p += width + 1
        _resize(out, off + n)
        out[off:off + n] = patch[p:p + n]
        p += n * (2 if undo else 1)
    _write(out_path, out)


# --- APS --------------------------------------------------------------------

def aps(src_path, patch, out_path):
    if patch[:5] == b"APS10":
        return _aps_n64(src_path, patch, out_path)
    if patch[:4] == b"APS1":
        return _aps_gba(src_path, patch, out_path)
    raise PatchError("Not an APS patch.")


def _aps_n64(src_path, patch, out_path):
    src = _source(src_path)
    kind = patch[5]
    p = 57
    if kind == 1:
        cart, crc = patch[58:61], patch[61:69]
        if src[0x3C:0x3F] != cart or src[0x10:0x18] != crc:
            raise PatchError(WRONG_ROM + " N64 APS patches need a .z64 (big-endian) dump.")
        p = 74
    size = struct.unpack_from("<I", patch, p)[0]
    p += 4
    out = bytearray(src[:size])
    _resize(out, size)
    while p + 5 <= len(patch):
        off = struct.unpack_from("<I", patch, p)[0]
        n = patch[p + 4]
        p += 5
        if n:
            chunk = patch[p:p + n]
            p += n
        else:
            chunk = patch[p:p + 1] * patch[p + 1]
            p += 2
        out[off:off + len(chunk)] = chunk
    _write(out_path, out)


def _crc16(data):
    crc = 0xFFFF
    for b in data:
        x = (crc >> 8) ^ b
        x ^= x >> 4
        crc = ((crc << 8) ^ (x << 12) ^ (x << 5) ^ x) & 0xFFFF
    return crc


def _aps_gba(src_path, patch, out_path):
    src = _source(src_path)
    in_size, out_size = struct.unpack_from("<II", patch, 4)
    if len(src) != in_size:
        raise PatchError(WRONG_ROM)
    out = bytearray(src[:out_size])
    _resize(out, out_size)
    p, block = 12, 0x10000
    while p + 8 + block <= len(patch):
        off, src_crc, _dst_crc = struct.unpack_from("<IHH", patch, p)
        p += 8
        have = bytes(src[off:off + block]).ljust(block, b"\0")
        if _crc16(have) != src_crc:
            raise PatchError(WRONG_ROM)
        mixed = int.from_bytes(have, "little") ^ int.from_bytes(patch[p:p + block], "little")
        n = min(block, out_size - off)
        out[off:off + n] = mixed.to_bytes(block, "little")[:n]
        p += block
    _write(out_path, out)


# --- VCDIFF (RFC 3284) as written by xdelta3 --------------------------------

def _default_table():
    NOOP, ADD, RUN, COPY = 0, 1, 2, 3
    none = (NOOP, 0, 0)
    t = [((RUN, 0, 0), none)]
    t += [((ADD, s, 0), none) for s in range(18)]
    for mode in range(9):
        t.append(((COPY, 0, mode), none))
        t += [((COPY, s, mode), none) for s in range(4, 19)]
    for mode in range(6):
        for add in range(1, 5):
            for size in range(4, 7):
                t.append(((ADD, add, 0), (COPY, size, mode)))
    for mode in range(6, 9):
        for add in range(1, 5):
            t.append(((ADD, add, 0), (COPY, 4, mode)))
    for mode in range(9):
        t.append(((COPY, 4, mode), (ADD, 1, 0)))
    assert len(t) == 256
    return t


class _Reader:
    def __init__(self, data, pos=0):
        self.d, self.p = data, pos

    def byte(self):
        x = self.d[self.p]
        self.p += 1
        return x

    def take(self, n):
        chunk = self.d[self.p:self.p + n]
        if len(chunk) != n:
            raise PatchError("The xdelta patch is cut off.")
        self.p += n
        return chunk

    def number(self):
        value = 0
        while True:
            x = self.byte()
            value = (value << 7) | (x & 0x7F)
            if not x & 0x80:
                return value


def vcdiff(src_path, patch, out_path):
    r = _Reader(patch)
    if r.take(3) != b"\xd6\xc3\xc4":
        raise PatchError("Not an xdelta (VCDIFF) patch.")
    r.byte()
    flags = r.byte()
    secondary = r.byte() if flags & 1 else 0
    if secondary not in (0, 2):
        raise PatchError("This xdelta patch uses DJW/FGK compression, which is not supported. "
                         "Ask the author for a BPS or a standard xdelta.")
    if flags & 2:
        raise PatchError("This xdelta patch uses a custom code table, which is not supported.")
    if flags & 4:
        r.take(r.number())  # application header
    # xdelta3 keeps one compressed stream per section type across all windows
    streams = [lzma.LZMADecompressor(format=lzma.FORMAT_XZ) for _ in range(3)]
    table = _default_table()
    src = _source(src_path)

    with open(out_path, "w+b") as out:
        written = 0
        while r.p < len(patch):
            win = r.byte()
            seg = b""
            if win & 3:
                seg_len, seg_pos = r.number(), r.number()
                if win & 1:
                    if seg_pos + seg_len > len(src):
                        raise PatchError(WRONG_ROM)
                    seg = memoryview(src)[seg_pos:seg_pos + seg_len]
                else:
                    out.seek(seg_pos)
                    seg = out.read(seg_len)
            r.number()  # delta encoding length
            target_len = r.number()
            if target_len > 1 << 28:
                raise PatchError("The xdelta patch has an implausibly large window.")
            indicator = r.byte()
            lens = [r.number(), r.number(), r.number()]
            checksum = struct.unpack(">I", r.take(4))[0] if win & 4 else None
            sections = []
            for i in range(3):
                raw = r.take(lens[i])
                if indicator & (1 << i):
                    if secondary != 2:
                        raise PatchError("The xdelta patch is damaged.")
                    inner = _Reader(raw)
                    size = inner.number()
                    stream = streams[i]
                    plain = stream.decompress(raw[inner.p:], max_length=size)
                    while len(plain) < size:
                        more = stream.decompress(b"", max_length=size - len(plain))
                        if not more:
                            raise PatchError("The xdelta patch is damaged.")
                        plain += more
                    raw = plain
                sections.append(raw)
            target = _window(table, seg, target_len, *sections)
            if checksum is not None and zlib.adler32(target) != checksum:
                raise PatchError(WRONG_ROM)
            if isinstance(seg, memoryview):
                seg.release()
            out.seek(written)
            out.write(target)
            written += target_len


def _window(table, seg, target_len, data, inst, addr):
    out = bytearray()
    data_r, inst_r, addr_r = _Reader(data), _Reader(inst), _Reader(addr)
    near, same, slot = [0] * 4, [0] * 768, 0
    seg_len = len(seg)
    while inst_r.p < len(inst):
        for kind, size, mode in table[inst_r.byte()]:
            if kind == 0:
                continue
            if size == 0:
                size = inst_r.number()
            if kind == 1:
                out += data_r.take(size)
            elif kind == 2:
                out += data_r.take(1) * size
            else:
                here = seg_len + len(out)
                if mode == 0:
                    a = addr_r.number()
                elif mode == 1:
                    a = here - addr_r.number()
                elif mode < 6:
                    a = near[mode - 2] + addr_r.number()
                else:
                    a = same[(mode - 6) * 256 + addr_r.byte()]
                near[slot] = a
                slot = (slot + 1) % 4
                same[a % 768] = a
                if not 0 <= a < here:
                    raise PatchError("The xdelta patch is damaged.")
                if a < seg_len:
                    n = min(size, seg_len - a)
                    out += seg[a:a + n]
                    size -= n
                    a += n
                if size:
                    start = a - seg_len
                    end = len(out)
                    out.extend(bytes(size))
                    _copy_within(out, start, end, size)
    if len(out) != target_len:
        raise PatchError("The xdelta patch is damaged (window size mismatch).")
    return out


MAGIC = [(b"PATCH", ips), (b"IPS32", ips), (b"BPS1", bps), (b"UPS1", ups), (b"PPF", ppf),
         (b"APS1", aps), (b"\xd6\xc3\xc4", vcdiff)]


def apply(src_path, patch_bytes, out_path):
    for magic, function in MAGIC:
        if patch_bytes.startswith(magic):
            try:
                return function(src_path, patch_bytes, out_path)
            except (IndexError, ValueError, struct.error, lzma.LZMAError):
                raise PatchError("The patch file is damaged or cut off.")
    raise PatchError("Unrecognised patch format. Supported: xdelta, BPS, IPS, UPS, PPF, APS.")
