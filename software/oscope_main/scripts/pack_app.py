#!/usr/bin/env python3
"""Pack an app ELF into a QSPI boot slot image (format v1: apps/qspi_boot/src/boot_image.h).

  pack_app.py app.elf -o slot.bin [--name NAME] [--set SYM=VALUE ...]   build a slot image
  pack_app.py --dump slot.bin                                           print a parsed image

One segment per PT_LOAD with p_filesz > 0 (load address = p_paddr). --set patches a 32-bit
little-endian word of a symbol that lives in file-backed (initialised) data, e.g.
`--set g_run_mode=0x4D4F4401` (MODE=real of oscope_main_app: no JTAG writes it at flash boot).
Pure stdlib (ELF32 little-endian only).
"""
import argparse
import os
import struct
import sys
import zlib

MAGIC = 0x4942534F
VERSION = 1
HDR = 64
SEG = 16
MAX_IMAGE = 0x100000
MAX_SEGS = 8
DDR_BASE, DDR_SIZE = 0x80000000, 0x10000000


def die(msg):
    sys.exit(f"ERROR [pack_app] {msg}")


def read_elf(path):
    with open(path, "rb") as f:
        d = f.read()
    if len(d) < 52 or d[:4] != b"\x7fELF":
        die(f"{path}: not an ELF file")
    if d[4] != 1 or d[5] != 1:
        die(f"{path}: need ELF32 little-endian (class {d[4]}, data {d[5]})")
    (_, _, _, entry, phoff, shoff, _, _, phentsize, phnum, shentsize, shnum, shstrndx) = \
        struct.unpack_from("<HHIIIIIHHHHHH", d, 16)
    segs = []
    for i in range(phnum):
        p_type, p_off, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, _ = \
            struct.unpack_from("<IIIIIIII", d, phoff + i * phentsize)
        if p_type == 1:  # PT_LOAD
            if p_off + p_filesz > len(d):
                die(f"{path}: segment {i} extends past end of file")
            segs.append(dict(vaddr=p_vaddr, paddr=p_paddr, filesz=p_filesz, memsz=p_memsz,
                             off=p_off, flags=p_flags))
    syms = {}
    for i in range(shnum):
        (sh_name, sh_type, _, _, sh_off, sh_size, sh_link, _, _, sh_entsize) = \
            struct.unpack_from("<IIIIIIIIII", d, shoff + i * shentsize)
        if sh_type == 2:  # SHT_SYMTAB
            str_off = struct.unpack_from("<IIIIIIIIII", d, shoff + sh_link * shentsize)[4]
            for j in range(sh_size // (sh_entsize or 16)):
                st_name, st_value, _, _, _, _ = struct.unpack_from("<IIIBBH", d, sh_off + j * 16)
                if st_name:
                    end = d.index(b"\0", str_off + st_name)
                    syms[d[str_off + st_name:end].decode()] = st_value
    return d, entry, segs, syms


def build(elf_path, name, sets):
    d, entry, segs, syms = read_elf(elf_path)
    segs = [s for s in segs if s["filesz"] > 0]
    if not segs:
        die(f"{elf_path}: no loadable segments with file data")
    if len(segs) > MAX_SEGS:
        die(f"{elf_path}: {len(segs)} loadable segments > {MAX_SEGS}")
    blobs = [bytearray(d[s["off"]:s["off"] + s["filesz"]]) for s in segs]

    for item in sets:
        sym, _, val = item.partition("=")
        if not val:
            die(f"--set {item!r}: expected SYM=VALUE")
        try:
            value = int(val, 0)
        except ValueError:
            die(f"--set {item!r}: bad value")
        if not 0 <= value <= 0xFFFFFFFF:
            die(f"--set {item!r}: value does not fit 32 bits")
        if sym not in syms:
            die(f"--set: symbol {sym!r} not found in {elf_path}")
        addr = syms[sym]
        for s, b in zip(segs, blobs):
            if s["vaddr"] <= addr and addr + 4 <= s["vaddr"] + s["filesz"]:
                struct.pack_into("<I", b, addr - s["vaddr"], value)
                break
        else:
            die(f"--set: {sym} @ {addr:#x} is not in a file-backed segment (.bss / outside the image)")

    table_end = HDR + SEG * len(segs)
    off = table_end
    table, data = b"", b""
    for s, b in zip(segs, blobs):
        off = (off + 3) & ~3
        data += b"\0" * (off - table_end - len(data))
        table += struct.pack("<IIII", s["paddr"], s["filesz"], s["memsz"], off)
        data += bytes(b)
        off += len(b)
    total = table_end + len(data)
    if total > MAX_IMAGE:
        die(f"image is {total} bytes > slot size {MAX_IMAGE}")
    nm = name.encode()[:31]
    hdr = struct.pack("<IIIIIIII32s", MAGIC, VERSION, HDR, len(segs), entry, total,
                      zlib.crc32(table + data), 0, nm)
    hdr = hdr[:28] + struct.pack("<I", zlib.crc32(hdr)) + hdr[32:]
    for s in segs:
        if not (DDR_BASE <= s["paddr"] and s["paddr"] + s["memsz"] <= DDR_BASE + DDR_SIZE):
            print(f"WARN [pack_app] segment {s['paddr']:#010x}+{s['memsz']:#x} is outside DDR: "
                  "the bootloader will reject this image", file=sys.stderr)
    return hdr + table + data


def dump(path):
    with open(path, "rb") as f:
        d = f.read()
    if len(d) < HDR:
        die(f"{path}: shorter than a header")
    magic, ver, hsz, n, entry, total, dcrc, hcrc = struct.unpack_from("<8I", d, 0)
    name = d[32:64].split(b"\0")[0].decode(errors="replace")
    h = bytearray(d[:HDR])
    h[28:32] = b"\0\0\0\0"
    print(f"{path}: {len(d)} bytes, magic {magic:#010x}{'' if magic == MAGIC else ' (BAD)'}, version {ver}, "
          f"header {hsz}, name '{name}'")
    print(f"  entry {entry:#010x}  total_size {total}{'' if total == len(d) else f' (file {len(d)})'}  "
          f"segments {n}")
    print(f"  hdr_crc {hcrc:#010x} {'ok' if zlib.crc32(bytes(h)) == hcrc else 'BAD'}  "
          f"data_crc {dcrc:#010x} {'ok' if zlib.crc32(d[HDR:total]) == dcrc else 'BAD'}")
    for i in range(min(n, MAX_SEGS)):
        dest, fsz, msz, doff = struct.unpack_from("<IIII", d, HDR + i * SEG)
        print(f"  seg {i}: dest {dest:#010x} file {fsz:#x} mem {msz:#x} data@{doff:#x}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    ap.add_argument("elf", nargs="?")
    ap.add_argument("-o", "--output")
    ap.add_argument("--name")
    ap.add_argument("--set", action="append", default=[], metavar="SYM=VALUE")
    ap.add_argument("--dump", metavar="BIN")
    a = ap.parse_args()
    if a.dump:
        dump(a.dump)
        return
    if not a.elf or not a.output:
        ap.error("need ELF and -o OUTPUT (or --dump BIN)")
    img = build(a.elf, a.name or os.path.basename(a.elf).removesuffix(".elf"), a.set)
    with open(a.output, "wb") as f:
        f.write(img)
    print(f"INFO [pack_app] {a.output}: {len(img)} bytes")
    dump(a.output)


main()
