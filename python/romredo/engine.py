"""The one entry point the app calls: handle(json) -> json."""
import json
import os
import shutil
import traceback
import zipfile

from . import identify as ident
from . import patchers

PATCH_EXTS = (".xdelta", ".xdelta3", ".vcdiff", ".bps", ".ips", ".ups", ".ppf", ".aps", ".ebp")


def _member_path(folder, name):
    """Flat, safe destination for a zip member (never outside `folder`)."""
    base = os.path.basename(name.replace("\\", "/"))
    if base in ("", ".", ".."):
        raise patchers.PatchError("The zip holds an unusable file name.")
    return os.path.join(folder, base)


def unpack(path, folder, exts):
    """Extract members with the given extensions; return [{name, path}]."""
    os.makedirs(folder, exist_ok=True)
    found = []
    with zipfile.ZipFile(path) as z:
        for index, info in enumerate(z.infolist()):
            if info.is_dir() or not info.filename.lower().endswith(tuple(exts)):
                continue
            sub = os.path.join(folder, str(index))  # same names in two folders stay apart
            os.makedirs(sub, exist_ok=True)
            dest = _member_path(sub, info.filename)
            with z.open(info) as a, open(dest, "wb") as b:
                shutil.copyfileobj(a, b, 1 << 20)
            found.append({"name": info.filename, "path": dest})
    return found


def apply_patch(rom, patch, out):
    with open(patch, "rb") as f:
        data = f.read()
    part = out + ".part"
    try:
        patchers.apply(rom, data, part)
        os.replace(part, out)
    finally:
        if os.path.exists(part):
            os.remove(part)


def one_screen_hgss(rom, out, theme):
    from onescreen import rom as hgss  # vendored from yabi4/1ScreenHGSS
    log = []
    with open(rom, "rb") as f:
        data = f.read()
    if data[12:15] not in (b"IPK", b"IPG"):
        raise patchers.PatchError("1ScreenHGSS only works on Pokemon HeartGold or SoulSilver.")
    try:
        result = hgss.patch(data, log=log.append, theme=theme)
    except SystemExit as exc:
        raise patchers.PatchError(str(exc))
    with open(out, "wb") as f:
        f.write(result)
    return "\n".join(log)


def handle(request):
    try:
        q = json.loads(request)
        op = q["op"]
        if op == "identify":
            result = ident.identify(q["path"])
        elif op == "apply":
            apply_patch(q["rom"], q["patch"], q["out"])
            result = {"log": ""}
        elif op == "hgss":
            result = {"log": one_screen_hgss(q["rom"], q["out"], q.get("theme", "classic"))}
        elif op == "unpack":
            result = {"files": unpack(q["path"], q["folder"], q.get("exts") or PATCH_EXTS)}
        else:
            raise ValueError(f"unknown op {op}")
        return json.dumps({"ok": True, **result})
    except patchers.PatchError as exc:
        return json.dumps({"ok": False, "error": str(exc)})
    except BaseException as exc:  # an exception must never take the app down
        return json.dumps({"ok": False, "error": f"{type(exc).__name__}: {exc}",
                           "log": traceback.format_exc()})
