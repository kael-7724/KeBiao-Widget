# IP 纯净度 ip.kkpcenluv.fun
推送到 `ipcheck` 分支后，Cloudflare 自动部署。
- `src/score.js` 评分规则，改分数只动这里（页面「评分标准」要一起改）
- `src/sources.js` 16 个来源
- `tools/build_geo.py` 重做 ip2region 分片
- 加密变量：SITE_PASSWORD（访问密码）、ABUSEIPDB_KEY、IPQS_KEY、IPREGISTRY_KEY、ABUSECH_KEY、IPDATA_KEY、SPUR_TOKEN、PROXYCHECK_KEY、IP2LOCATION_KEY（后两个不填也能试，但共用额度常被用完）
- 测试：`npm test`
