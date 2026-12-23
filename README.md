# kkpcenluv.fun

Kael 的首页。没有构建步骤，`public/` 里就是全部内容，推送后由 Cloudflare 自动部署。

- `public/main.js` 那条线：签名、三个作品、球场、时间线、灵感、结尾都是同一笔，路径在 `route()` 里
- `public/fonts/` 中文字体只含页面上用到的字，改文案后要重新子集化
- `public/hand/` 手写字形，来自开源字体，见 `credits.txt`
- 做了新东西：在 `index.html` 的 `ol.log` 里加一条 `li`，线会自己变长
- 改了 js、css 或字体，记得换 `?v=` 后面的版本号，避免浏览器用旧缓存
