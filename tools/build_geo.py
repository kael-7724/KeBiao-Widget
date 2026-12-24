"""把 ip2region 的 ipv4_source.txt 按首字节切成 256 个小文件，查询时只读一个。
用法：python3 tools/build_geo.py <ipv4_source.txt>
格式：u32 段数 | 段数个 u32 起始地址 | 段数个 u16 地区号 | UTF-8 地区表（一行一个：国家|省|市|运营商|国家码）"""
import sys, socket, struct, pathlib
out = pathlib.Path(__file__).resolve().parent.parent / 'public/geo'
n32 = lambda s: struct.unpack('>I', socket.inet_aton(s))[0]
shards = [([], [], {}) for _ in range(256)]
for line in open(sys.argv[1], encoding='utf-8'):
    a, b, *r = line.rstrip('\n').split('|')
    a, b, r = n32(a), n32(b), '|'.join('' if x == '0' else x for x in r)
    for o in range(a >> 24, (b >> 24) + 1):
        starts, idx, names = shards[o]
        i = names.setdefault(r, len(names))
        if idx and idx[-1] == i: continue
        starts.append(max(a, o << 24)); idx.append(i)
total = 0
for o, (s, i, names) in enumerate(shards):
    assert len(names) < 65536
    d = struct.pack(f'<I{len(s)}I{len(i)}H', len(s), *s, *i) + '\n'.join(names).encode()
    (out / f'{o}.bin').write_bytes(d); total += len(d)
print('shards 256, bytes', total)
