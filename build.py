# 把 src/ 合成 public/index.html；字体地址带上内容指纹，避免浏览器用旧缓存
import re, hashlib, pathlib
R = pathlib.Path(__file__).parent; S = R / 'src'; P = R / 'public'
def stamp(t):
    return re.sub(r'/fonts/([\w-]+\.woff2)(\?v=\w+)?', lambda m: f"/fonts/{m[1]}?v={hashlib.sha1((P/'fonts'/m[1]).read_bytes()).hexdigest()[:8]}", t)
h = (S/'index.html').read_text('utf8'); c = (S/'style.css').read_text('utf8'); j = (S/'main.js').read_text('utf8')
assert '</script' not in j
h = h.replace('<link rel="stylesheet" href="/style.css">', f'<style>\n{c}</style>').replace('<script src="/main.js"></script>', f'<script>\n{j}</script>')
assert '/main.js' not in h and '/style.css' not in h
(P/'index.html').write_text(stamp(h), 'utf8')
