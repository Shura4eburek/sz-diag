#!/usr/bin/env python3
"""Достать x64 VC++ runtime (msvcp140.dll, vcruntime140.dll, vcruntime140_1.dll) из vc_redist.x64.exe
без Windows: для build-dist-mac.sh, где System32 взять неоткуда.

Зачем: libzt.dll импортирует VC++ runtime. На чистой винде без VC++ Redistributable она не грузится,
и агент вне LAN не находит hub (ZT — единственный путь). СЗ 170967, 2026-12-07, бэклог п.285.

Устройство vc_redist.x64.exe (WiX Burn): к PE приклеены CAB-контейнеры; внутри «вложение» — снова CAB'ы
пакетов MSI, и в одном из них лежат файлы с суффиксом `.dll_amd64` (рядом `.dll_arm64` — их не берём).
CAB режет этот скрипт, распаковывает bsdtar (есть в macOS из коробки).

    python3 -I tools/extract-vcredist.py <vc_redist.x64.exe> <каталог-назначения>
"""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

WANTED = ("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")
AMD64 = 0x8664


def carve_cabs(data: bytes, out: Path) -> list[Path]:
    """Вырезать CAB'ы по сигнатуре и полю cbCabinet из заголовка."""
    cabs, i = [], 0
    while (i := data.find(b"MSCF\0\0\0\0", i)) >= 0:
        size = struct.unpack_from("<I", data, i + 8)[0]
        if 0 < size <= len(data) - i:
            p = out / f"outer{len(cabs)}.cab"
            p.write_bytes(data[i:i + size])
            cabs.append(p)
            i += size
        else:
            i += 4
    return cabs


def listing(cab: Path) -> list[str]:
    r = subprocess.run(["bsdtar", "-tf", str(cab)], capture_output=True, text=True)
    return r.stdout.split() if r.returncode == 0 else []


def machine(dll: Path) -> int:
    d = dll.read_bytes()
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    return struct.unpack_from("<H", d, pe + 4)[0]


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    exe, dest = Path(sys.argv[1]), Path(sys.argv[2])
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as t:
        tmp = Path(t)
        inner = tmp / "inner"
        inner.mkdir()
        for cab in carve_cabs(exe.read_bytes(), tmp):
            subprocess.run(["bsdtar", "-xf", str(cab), "-C", str(inner)], check=False)
        names = {f"{w}_amd64" for w in WANTED}
        for cab in sorted(p for p in inner.iterdir() if p.is_file() and p.read_bytes()[:4] == b"MSCF"):
            if not names <= set(listing(cab)):
                continue
            out = tmp / "runtime"
            out.mkdir()
            subprocess.run(["bsdtar", "-xf", str(cab), "-C", str(out), *sorted(names)], check=True)
            for w in WANTED:
                src = out / f"{w}_amd64"
                if machine(src) != AMD64:
                    print(f"{w}: не x64 (machine {machine(src):#x})", file=sys.stderr)
                    return 1
                (dest / w).write_bytes(src.read_bytes())
                print(f"   {w} ({src.stat().st_size} байт)")
            return 0
    print(f"в {exe} не найден CAB с x64 VC++ runtime ({', '.join(WANTED)})", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
