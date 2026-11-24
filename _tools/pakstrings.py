import struct, sys, gzip

def load(path):
    data = open(path, 'rb').read()
    ver = struct.unpack_from('<I', data, 0)[0]
    assert ver == 5
    n, na = struct.unpack_from('<HH', data, 8)
    off = 12
    ents = [struct.unpack_from('<HI', data, off + i * 6) for i in range(n + 1)]
    res = {}
    for i in range(n):
        b = data[ents[i][1]:ents[i + 1][1]]
        try:
            res[ents[i][0]] = b.decode('utf-8')
        except Exception:
            pass
    aoff = off + (n + 1) * 6
    for i in range(na):
        rid, idx = struct.unpack_from('<HH', data, aoff + i * 4)
        if ents[idx][0] in res:
            res[rid] = res[ents[idx][0]]
    return res

zh, en, out = load(sys.argv[1]), load(sys.argv[2]), sys.argv[3]
with open(out, 'w') as f:
    for k in sorted(set(zh) | set(en)):
        z = zh.get(k, '').replace('\n', ' ')[:200]
        e = en.get(k, '').replace('\n', ' ')[:200]
        f.write('%d\t%s\t%s\n' % (k, z, e))
