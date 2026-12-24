// 预先算好「国家名 → 国家码」，省得每次查询都算。用法：node tools/build_names.mjs
import { writeFileSync } from 'node:fs';
const out = { zh: {}, en: {} };
for (const [k, l] of [['zh', 'zh-CN'], ['en', 'en']]) { const d = new Intl.DisplayNames([l], { type: 'region' });
  for (let a = 65; a < 91; a++) for (let b = 65; b < 91; b++) { const c = String.fromCharCode(a, b), n = d.of(c); if (n !== c && Intl.getCanonicalLocales('und-' + c)[0] === 'und-' + c) out[k][n] ??= c; } }
Object.assign(out.zh, { 香港: 'HK', 澳门: 'MO', 台湾: 'TW' });
Object.assign(out.en, { 'Hong Kong': 'HK', Macao: 'MO', Macau: 'MO', Turkey: 'TR', 'Czech Republic': 'CZ', 'The Netherlands': 'NL' });
const cc = {}; for (const [n, c] of Object.entries(out.zh)) if (!cc[c] || ['HK', 'MO', 'TW'].includes(c)) cc[c] = n;
writeFileSync(new URL('../src/names.js', import.meta.url), `// 由 tools/build_names.mjs 生成\nexport const ZH = ${JSON.stringify(out.zh)};\nexport const EN = ${JSON.stringify(out.en)};\nexport const NAME = ${JSON.stringify(cc)};\n`);
