# 把 src/ 合成 public/index.html；字体地址带上内容指纹，避免浏览器用旧缓存
import re, hashlib, pathlib
R = pathlib.Path(__file__).parent; S = R / 'src'; P = R / 'public'
def stamp(t):
    return re.sub(r'/fonts/([\w-]+\.woff2)(\?v=\w+)?', lambda m: f"/fonts/{m[1]}?v={hashlib.sha1((P/'fonts'/m[1]).read_bytes()).hexdigest()[:8]}", t)
h = (S/'index.html').read_text('utf8'); c = (S/'style.css').read_text('utf8'); j = (S/'main.js').read_text('utf8')
assert '</script' not in j
# 做过的事：一段是一天，# 开头是项目名
import datetime, html
def log(t):
    out = []; days = [x.split('\n') for x in t.strip().split('\n\n')]
    for d, *L in days:
        D = datetime.date.fromisoformat(d); g = ''
        for x in L:
            if x.startswith('# '): g += ('</div>' if g else '') + f'<div><dt>{html.escape(x[2:])}</dt>'
            else: g += f'<dd>{html.escape(x)}</dd>'
        out.append(f'<li data-d="{d}"><h3><time datetime="{d}">{D.month} 月 {D.day} 日</time> <span>星期{"一二三四五六日"[D.weekday()]}</span></h3><dl>{g}</div></dl></li>\n')
    assert [x[0] for x in days] == sorted({x[0] for x in days})
    return ''.join(out), len(days)
L, n = log((S/'log.txt').read_text('utf8')); h = h.replace('{{LOG}}', L).replace('{{N}}', str(n)); assert '{{' not in h
h = h.replace('<link rel="stylesheet" href="/style.css">', f'<style>\n{c}</style>').replace('<script src="/main.js"></script>', f'<script>\n{j}</script>')
assert '/main.js' not in h and '/style.css' not in h
(P/'index.html').write_text(stamp(h), 'utf8')
