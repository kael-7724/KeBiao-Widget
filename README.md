# kkpcenluv.fun

Kael 的首页。改 `src/` 里的三个文件，再跑 `python3 build.py`，会合成一个 `public/index.html`（样式和脚本都在里面，更新时不会新旧混用）。推送后由 Cloudflare 自动部署。

- `src/main.js` 那条线：签名、三个作品、球场、时间线、灵感、结尾都是同一笔，路径在 `route()` 里
- `public/fonts/` 中文字体只含页面上用到的字，改文案后要重新子集化
- `public/hand/` 手写字形，来自开源字体，见 `credits.txt`
- 做了新东西：在 `index.html` 的 `ol.log` 里加一条 `li`，线会自己变长
