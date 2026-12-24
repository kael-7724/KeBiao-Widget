import Foundation

// MARK: - 注入到网页里的脚本

enum ImportScripts {
    /// 页面开始加载时注入：拦截 XHR / fetch，看到含 kbList 的返回就发给 App（正方系统）
    static let hook = #"""
    (function () {
      if (window.__kbHooked) return; window.__kbHooked = true;
      function send(t) {
        try { if (typeof t === 'string' && (t.indexOf('kbList') >= 0 || t.indexOf('"kssj"') >= 0)) window.webkit.messageHandlers.kb.postMessage(t); } catch (e) {}
      }
      var os = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function () {
        this.addEventListener('load', function () { try { send(this.responseText); } catch (e) {} });
        return os.apply(this, arguments);
      };
      if (window.fetch) {
        var of = window.fetch;
        window.fetch = function () {
          return of.apply(this, arguments).then(function (r) {
            try { r.clone().text().then(send).catch(function(){}); } catch (e) {}
            return r;
          });
        };
      }
    })();
    """#

    /// 读网页上的考试表格（正方 jqGrid：td 的 aria-describedby = 表格id_字段名；或普通表格按表头文字）
    static let scrapeExams = #"""
    (function () {
      var out = [];
      function txt(e) { return ((e && (e.innerText || e.textContent)) || '').replace(/\s+/g, ' ').trim(); }
      function collect(d, acc) {
        acc.push(d);
        var fr = d.querySelectorAll('iframe,frame');
        for (var i = 0; i < fr.length; i++) { try { var cd = fr[i].contentDocument; if (cd) collect(cd, acc); } catch (e) {} }
        return acc;
      }
      var headMap = { '考试时间': 'kssj', '课程名称': 'kcmc', '课程': 'kcmc', '考试地点': 'ksdd', '地点': 'ksdd',
                      '考试校区': 'ksxq', '校区': 'ksxq', '任课教师': 'jsxx', '考试名称': 'ksmc' };
      collect(document, []).forEach(function (d) {
        d.querySelectorAll('tr.jqgrow, tr[role="row"]').forEach(function (tr) {
          var o = {};
          tr.querySelectorAll('td[aria-describedby]').forEach(function (td) {
            var k = td.getAttribute('aria-describedby').split('_').pop();
            o[k] = td.getAttribute('title') || txt(td);
          });
          if (o.kssj) out.push(o);
        });
        if (out.length) return;
        d.querySelectorAll('table').forEach(function (tb) {
          var rows = tb.querySelectorAll('tr'); if (rows.length < 2) return;
          var keys = []; var ok = false;
          rows[0].querySelectorAll('th,td').forEach(function (h) {
            var t = txt(h), k = '';
            for (var name in headMap) { if (t.indexOf(name) >= 0) { k = headMap[name]; break; } }
            if (k === 'kssj') ok = true; keys.push(k);
          });
          if (!ok) return;
          for (var i = 1; i < rows.length; i++) {
            var o = {};
            rows[i].querySelectorAll('td').forEach(function (td, j) { if (keys[j] && !o[keys[j]]) o[keys[j]] = txt(td); });
            if (o.kssj) out.push(o);
          }
        });
      });
      return JSON.stringify(out);
    })();
    """#

    /// 手动/页面加载完时执行：直接读网页上的课表表格（正方、强智、通用）
    static let scrape = #"""
    (function () {
      var out = [];
      function txt(e) { return ((e && (e.innerText || e.textContent)) || '').replace(/\s+/g, ' ').trim(); }
      function collect(d, acc) {
        acc.push(d);
        var fr = d.querySelectorAll('iframe,frame');
        for (var i = 0; i < fr.length; i++) { try { var cd = fr[i].contentDocument; if (cd) collect(cd, acc); } catch (e) {} }
        return acc;
      }
      function periods(s) {
        var m = s.match(/(\d+)\s*[-~－]\s*(\d+)\s*节/); if (m) return [+m[1], +m[2]];
        m = s.match(/(\d+)\s*节/); if (m) return [+m[1], +m[1]];
        return null;
      }
      var wdMap = { '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '日': 7, '天': 7 };

      collect(document, []).forEach(function (d) {
        // ---------- 正方新版：#kbgrid_table_0 td#"星期-节次" ----------
        d.querySelectorAll('[id^="kbgrid_table"] td[id]').forEach(function (td) {
          var idm = td.id.match(/^(\d)-(\d+)$/); if (!idm) return;
          td.querySelectorAll('.timetable_con').forEach(function (c) {
            var name = txt(c.querySelector('.title')).replace(/[★☆◆●○◇■□▲]/g, '').trim();
            var r = { name: name, teacher: '', location: '', weekday: +idm[1], start: +idm[2], end: +idm[2], weeks: '' };
            c.querySelectorAll('p').forEach(function (p) {
              var sp = p.querySelector('span[title]'); var t = sp ? sp.getAttribute('title') : '';
              var v = txt(p.querySelector('font')) || txt(p);
              if (t.indexOf('节') >= 0 || /节\)/.test(v) || /节）/.test(v)) {
                var pr = periods(v); if (pr) { r.start = pr[0]; r.end = pr[1]; }
                r.weeks = v.replace(/[(（]?\s*\d+\s*([-~－]\s*\d+)?\s*节\s*[)）]?/, '').trim();
              } else if (t.indexOf('地点') >= 0) r.location = v;
              else if (t.indexOf('教师') >= 0) r.teacher = v;
            });
            if (r.name) out.push(r);
          });
        });

        // ---------- 强智：table#kbtable / #timetable 里的 div.kbcontent ----------
        d.querySelectorAll('#kbtable, #timetable, table.kbtable').forEach(function (tb) {
          var rows = tb.querySelectorAll('tr');
          rows.forEach(function (tr, ri) {
            var cells = tr.querySelectorAll('td');
            cells.forEach(function (td, ci) {
              var box = td.querySelector('div.kbcontent'); if (!box) return;
              var parts = box.innerHTML.split(/-{5,}/);
              parts.forEach(function (html) {
                var div = d.createElement('div'); div.innerHTML = html;
                var r = { name: '', teacher: '', location: '', weekday: ci + 1, start: 0, end: 0, weeks: '' };
                var first = div.firstChild; while (first && !txt(first) ) first = first.nextSibling;
                r.name = first ? txt(first).replace(/[★☆◆●○◇■□▲]/g, '').trim() : '';
                div.querySelectorAll('font[title]').forEach(function (f) {
                  var t = f.getAttribute('title'), v = txt(f);
                  if (t.indexOf('老师') >= 0 || t.indexOf('教师') >= 0) r.teacher = v;
                  else if (t.indexOf('教室') >= 0 || t.indexOf('地点') >= 0) r.location = v;
                  else if (t.indexOf('周次') >= 0) {
                    var pr = periods(v.replace(/[\[\]]/g, ' ') + '');
                    var m = v.match(/\[(\d+)[-~](\d+)节\]/) || v.match(/\[(\d+)(?:-(\d+))*节\]/);
                    if (m) { r.start = +m[1]; r.end = +(m[m.length - 1] || m[1]); }
                    else if (pr) { r.start = pr[0]; r.end = pr[1]; }
                    r.weeks = v.replace(/\[.*?\]/g, '').trim();
                  }
                });
                if (!r.start) { r.start = ri * 2 - 1; r.end = ri * 2; }
                if (r.name) out.push(r);
              });
            });
          });
        });

        // ---------- 通用：带「星期一…」表头的表格，单元格里写着「x-x节」----------
        if (out.length) return;
        d.querySelectorAll('table').forEach(function (tb) {
          var head = tb.querySelector('tr'); if (!head) return;
          var cols = []; var hasWd = false;
          head.querySelectorAll('th,td').forEach(function (h) {
            var m = txt(h).match(/(?:星期|周)([一二三四五六日天])/);
            cols.push(m ? wdMap[m[1]] : 0); if (m) hasWd = true;
          });
          if (!hasWd) return;
          tb.querySelectorAll('tr').forEach(function (tr, ri) {
            if (ri === 0) return;
            tr.querySelectorAll('td').forEach(function (td, ci) {
              var wd = cols[ci + (cols.length - tr.querySelectorAll('td').length)] || 0; if (!wd) return;
              var lines = (td.innerText || '').split('\n').map(function (s) { return s.trim(); }).filter(Boolean);
              if (!lines.length) return;
              var all = lines.join(' ');
              var pr = periods(all); if (!pr) return;
              var wk = (all.match(/[\d,，\-~]+\s*周(?:\s*[（(][单双][)）])?/) || [''])[0];
              out.push({ name: lines[0], teacher: lines.length > 2 ? lines[lines.length - 1] : '',
                         location: (lines.find(function (s) { return /\d{3}|楼|室|馆/.test(s) && !/节|周/.test(s); }) || ''),
                         weekday: wd, start: pr[0], end: pr[1], weeks: wk });
            });
          });
        });
      });
      return JSON.stringify(out);
    })();
    """#
}
