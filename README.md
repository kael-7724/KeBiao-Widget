# IP 纯净度 ip.kkpcenluv.fun
推送到 `ipcheck` 分支后，Cloudflare 自动部署。
- `src/score.js` 评分规则，改分数只动这里（页面「评分标准」要一起改）
- `src/sources.js` 32 个来源
- `tools/build_geo.py` 重做 ip2region 分片
- `tools/build_cc.py` 重做 ip-location-db、DB-IP 分片（离线库，要手动更新）
- 加密变量（类型必须选 Secret）：SITE_PASSWORD（访问密码）、ABUSEIPDB_KEY、IPQS_KEY、IPREGISTRY_KEY、ABUSECH_KEY、IPDATA_KEY、SPUR_TOKEN、PROXYCHECK_KEY、IP2LOCATION_KEY、SCAMALYTICS_KEY（用户名:key）、IPAPIIS_KEY、MAXMIND_KEY（账号ID:key）、IPINFO_TOKEN、RADAR_TOKEN
- 测试：`npm test`
- 次数少的来源（IPQS、Scamalytics、ipregistry）按 IP 存 30 天，IP 没变就不再查；其他来源只缓存 10 分钟
- 订阅链接和节点列表用 SITE_PASSWORD 加密后存 KV，换密码后旧数据作废。节点的账号密码不上传
- App 在 `ipcheck-app` 分支
- `public/yaml.js` 是 js-yaml 4.1.0（MIT）
