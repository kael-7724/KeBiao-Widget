"""把 ip-location-db 的 geo-whois-asn-country（CC0）切成小文件：IPv4 按首字节，IPv6 按前 16 位。
用法：python3 tools/build_cc.py <ipv4-num.csv> <ipv6-num.csv>
格式：u32 段数 | 起始（v4 一个 u32；v6 前 64 位拆成高低两个 u32 数组）| 段数 × 2 字节国家码（空白为 \\0\\0）"""
import sys, struct, pathlib, shutil
out = pathlib.Path(__file__).resolve().parent.parent / 'public/cc'
shutil.rmtree(out, ignore_errors=True); out.mkdir()
def build(path, bits, shard_bits, down):
    size = bits - shard_bits; sh = {}
    def add(start, cc):
        k = start >> size; l = sh.setdefault(k, [(k << size, '')])
        if l[-1][0] == start: l.pop()
        if not l or l[-1][1] != cc: l.append((start, cc))
    for line in open(path):
        a, b, cc = line.strip().split(','); a, b = int(a) >> down, int(b) >> down
        for k in range(a >> size, (b >> size) + 1):
            add(max(a, k << size), cc)
            if (b + 1) >> size == k: add(b + 1, '')
    return sh
n = tot = big = 0
for name, sh in (('4', build(sys.argv[1], 32, 8, 0)), ('6', build(sys.argv[2], 64, 16, 64))):
    for k, l in sh.items():
        c = len(l); cc = b''.join((x[1] or '\0\0').encode() for x in l)
        if name == '4': d = struct.pack(f'<I{c}I', c, *[x[0] for x in l]) + cc; f = f'4-{k}.bin'
        else: d = struct.pack(f'<I{c}I{c}I', c, *[x[0] >> 32 for x in l], *[x[0] & 0xffffffff for x in l]) + cc; f = f'6-{k:x}.bin'
        (out / f).write_bytes(d); n += 1; tot += len(d); big = max(big, len(d))
print(n, 'files', tot, 'bytes, largest', big)
