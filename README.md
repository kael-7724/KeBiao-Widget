# kkpcenluv.fun

Kael 的首页。没有构建步骤，`public/` 里就是全部内容，推送后由 Cloudflare 自动部署。

- `public/main.js` 那条线：签名、手迹、Gist、课表、结尾都是同一笔，路径在 `route()` 里
- `public/fonts/` 中文字体只含页面上用到的字，改文案后要重新子集化
- `public/hand/` 手写字形，来自开源字体，见 `credits.txt`
