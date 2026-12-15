import os
import stat
import sys
import tempfile
from pathlib import Path


def retire(path):
    if path.is_symlink() or not path.is_file():
        return
    original = path.read_bytes()
    start = b"-- BEGIN nix-config REAPER MCP bridge"
    end = b"-- END nix-config REAPER MCP bridge"
    load = b'pcall(dofile, reaper.GetResourcePath() .. "/Scripts/reaper_mcp_bridge.lua")'
    lines = original.splitlines(keepends=True)
    markers = [i for i, line in enumerate(lines) if line.rstrip(b"\r\n") in (start, end)]
    if not markers:
        return
    first = markers[0]
    block = [line.rstrip(b"\r\n") for line in lines[first : first + 3]]
    if markers != [first, first + 2] or block != [start, load, end]:
        print(f"Leaving modified REAPER startup block untouched: {path}", file=sys.stderr)
        return

    mode = stat.S_IMODE(path.stat().st_mode)
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f"{path.name}.backup-", delete=False) as backup:
        os.fchmod(backup.fileno(), mode)
        backup.write(original)
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.", delete=False) as output:
        temporary = Path(output.name)
        try:
            os.fchmod(output.fileno(), mode)
            output.write(b"".join(lines[:first] + lines[first + 3:]))
            output.close()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    retire(Path(sys.argv[1]))
