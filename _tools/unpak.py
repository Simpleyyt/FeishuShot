import struct, sys, os, gzip, zlib

def unpack(path, out):
    data = open(path, 'rb').read()
    ver = struct.unpack_from('<I', data, 0)[0]
    if ver == 5:
        enc, = struct.unpack_from('<B', data, 4)
        n, na = struct.unpack_from('<HH', data, 8)
        off = 12
    elif ver == 4:
        n, enc = struct.unpack_from('<IB', data, 4)
        na = 0
        off = 9
    else:
        print('unknown version', ver, path); return
    ents = [struct.unpack_from('<HI', data, off + i * 6) for i in range(n + 1)]
    os.makedirs(out, exist_ok=True)
    kinds = {}
    for i in range(n):
        rid, o = ents[i]
        b = data[o:ents[i + 1][1]]
        if b[:2] == b'\x1f\x8b':
            try: b = gzip.decompress(b)
            except Exception: pass
        if b[:8] == b'\x89PNG\r\n\x1a\n': ext = 'png'
        elif b[:4] == b'RIFF': ext = 'webp'
        elif b[:3] == b'\xff\xd8\xff': ext = 'jpg'
        elif b[:4] == b'GIF8': ext = 'gif'
        elif b.lstrip()[:5] in (b'<?xml', b'<svg ') or b.lstrip()[:4] == b'<svg': ext = 'svg'
        elif b.lstrip()[:1] == b'<': ext = 'xml'
        elif b.lstrip()[:1] in (b'{', b'['): ext = 'json'
        else:
            try: b.decode('utf-8'); ext = 'txt'
            except Exception: ext = 'bin'
        kinds[ext] = kinds.get(ext, 0) + 1
        open(os.path.join(out, '%05d.%s' % (rid, ext)), 'wb').write(b)
    print(path, 'v%d enc=%d n=%d aliases=%d' % (ver, enc, n, na), kinds)

unpack(sys.argv[1], sys.argv[2])
