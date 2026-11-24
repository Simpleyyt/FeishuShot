"""Extract Chromium gfx::VectorIcon data from a thin Mach-O 64 slice.

usage: vecicons.py <thin-macho> <out.json> [name-regex]
"""
import json
import re
import struct
import sys

path, out = sys.argv[1], sys.argv[2]
name_re = re.compile(sys.argv[3] if len(sys.argv) > 3 else r'k[A-Z][A-Za-z0-9]*Icon')
data = open(path, 'rb').read()

magic, cputype, _, _, ncmds, _, _, _ = struct.unpack_from('<IiiIIIII', data, 0)
assert magic == 0xFEEDFACF, hex(magic)
segs = []
off = 32
for _ in range(ncmds):
    cmd, size = struct.unpack_from('<II', data, off)
    if cmd == 0x19:
        segname = data[off + 8:off + 24].rstrip(b'\0').decode()
        vmaddr, vmsize, fileoff, filesize = struct.unpack_from('<QQQQ', data, off + 24)
        nsects = struct.unpack_from('<I', data, off + 64)[0]
        sects = []
        so = off + 72
        for _ in range(nsects):
            sn = data[so:so + 16].rstrip(b'\0').decode()
            saddr, ssize, soff = struct.unpack_from('<QQI', data, so + 32)
            sects.append((sn, saddr, ssize, soff))
            so += 80
        segs.append((segname, vmaddr, vmsize, fileoff, filesize, sects))
    off += size

base = min(s[1] for s in segs if s[0] == '__TEXT')


def off2vm(o):
    for n, va, vs, fo, fs, _ in segs:
        if fo <= o < fo + fs:
            return va + (o - fo)
    return None


def vm2off(v):
    for n, va, vs, fo, fs, _ in segs:
        if va <= v < va + fs:
            return fo + (v - va)
    return None


def decode_ptr(raw):
    """Return candidate vm addresses for an on-disk pointer (plain, or chained-fixup rebase)."""
    cands = []
    if raw >> 63 == 0:
        low = raw & 0xFFFFFFFFF
        cands.append(base + low)   # DYLD_CHAINED_PTR_64_OFFSET
        cands.append(low)          # DYLD_CHAINED_PTR_64
    cands.append(raw)
    return cands


# 1. locate icon name strings
names = {}
for m in re.finditer(rb'(?<=\0)(k[A-Z][A-Za-z0-9]*Icon)(?=\0)', data):
    s = m.group(1).decode()
    if name_re.fullmatch(s):
        vm = off2vm(m.start(1))
        if vm is not None:
            names.setdefault(vm, s)
print('name strings:', len(names), file=sys.stderr)

# 2. scan data segments for pointers to those names
want_low = {}
for vm, s in names.items():
    want_low[(vm - base) & 0xFFFFFFFFF] = vm
    want_low[vm & 0xFFFFFFFFF] = vm

icons = {}
for n, va, vs, fo, fs, sects in segs:
    if not n.startswith('__DATA') and n != '__AUTH_CONST' and n != '__AUTH':
        continue
    end = fo + fs - (fs % 8)
    for (i, (raw,)) in enumerate(struct.iter_unpack('<Q', data[fo:end])):
        if raw >> 63:
            continue
        low = raw & 0xFFFFFFFFF
        if low not in want_low:
            continue
        name_vm = want_low[low]
        po = fo + i * 8
        # VectorIcon { reps_ptr, reps_size, name }
        if po < 16:
            continue
        reps_raw, reps_n = struct.unpack_from('<QQ', data, po - 16)
        if not (1 <= reps_n <= 8):
            continue
        reps_off = None
        for c in decode_ptr(reps_raw):
            o = vm2off(c)
            if o is not None:
                reps_off = o
                break
        if reps_off is None:
            continue
        reps = []
        ok = True
        for r in range(reps_n):
            p_raw, p_n = struct.unpack_from('<QQ', data, reps_off + r * 16)
            if not (1 <= p_n <= 20000):
                ok = False
                break
            p_off = None
            for c in decode_ptr(p_raw):
                o = vm2off(c)
                if o is not None:
                    p_off = o
                    break
            if p_off is None:
                ok = False
                break
            words = struct.unpack_from('<%dI' % p_n, data, p_off)
            reps.append([w for w in words])
        if ok:
            icons['%s@%x' % (names[name_vm], name_vm)] = reps

print('icons:', len(icons), file=sys.stderr)
json.dump(icons, open(out, 'w'))
