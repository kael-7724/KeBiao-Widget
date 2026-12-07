import Foundation

/// 从教务系统抓到的一条课（还没转成 Course）
struct RawCourse: Codable, Hashable, Identifiable {
    var name: String
    var teacher: String
    var location: String
    var weekday: Int
    var start: Int
    var end: Int
    var weeks: String
    var id: String { "\(name)|\(weekday)|\(start)-\(end)|\(weeks)|\(location)" }
}

/// 从教务系统抓到的一场考试
struct RawExam: Codable, Hashable, Identifiable {
    var name: String
    var time: String      // "2026-12-15(14:00-16:00)"
    var location: String
    var teacher: String
    var kind: String
    var id: String { name + "|" + time }
}

enum Importer {

    // MARK: 考试（正方：考试信息查询，字段 sjbh/kcmc、kssj、ksxq/cdxqmc、ksdd/cdmc、jsxx、ksmc）

    static func parseExamJSON(_ text: String) -> [RawExam] {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { examFrom(fields: $0.mapValues { v in
            (v as? String) ?? (v as? NSNumber)?.stringValue ?? "" }) }
    }

    /// 按字段名取值（接口 JSON 和网页表格 aria-describedby 用的是同一套字段名）
    static func examFrom(fields d: [String: String]) -> RawExam? {
        func f(_ keys: String...) -> String {
            for k in keys { if let v = d[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v } }
            return ""
        }
        let time = f("kssj")
        var name = f("kcmc", "sjbh")
        guard !time.isEmpty, !name.isEmpty else { return nil }
        // 去掉「(100000001)」这种课程号
        if let r = name.range(of: #"\s*[(（][0-9A-Za-z]+[)）]\s*$"#, options: .regularExpression) { name.removeSubrange(r) }
        let campus = f("ksxq", "cdxqmc", "xqmc_ks")
        let room = f("ksdd", "cdmc")
        let loc: String
        if campus.isEmpty || room.hasPrefix(campus) { loc = room }
        else if room.isEmpty { loc = campus }
        else { loc = campus + " " + room }
        let jsxx = f("jsxx", "jsxm")
        let parts = jsxx.split(separator: "/").map(String.init)
        let teacher = parts.count >= 2 ? parts[1] : jsxx
        return RawExam(name: name, time: time, location: loc, teacher: teacher, kind: f("ksmc"))
    }

    /// "2026-12-15(14:00-16:00)" → (开始, 结束)
    static func parseExamTime(_ s: String) -> (Date, Date)? {
        let nums = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count >= 3 else { return nil }
        var c = DateComponents(year: nums[0], month: nums[1], day: nums[2])
        let cal = Calendar.current
        c.hour = nums.count >= 5 ? nums[3] : 9; c.minute = nums.count >= 5 ? nums[4] : 0
        guard let start = cal.date(from: c) else { return nil }
        var e = c
        if nums.count >= 7 { e.hour = nums[5]; e.minute = nums[6] } else { e.hour = (c.hour ?? 9) + 2 }
        let end = cal.date(from: e) ?? start.addingTimeInterval(7200)
        return (start, max(end, start))
    }

    static func toExams(_ raws: [RawExam]) -> [Exam] {
        var seen = Set<String>()
        return raws.compactMap { r in
            guard seen.insert(r.id).inserted, let (s, e) = parseExamTime(r.time) else { return nil }
            return Exam(name: r.name, start: s, end: e, location: r.location, teacher: r.teacher, kind: r.kind)
        }.sorted { $0.start < $1.start }
    }

    // MARK: 正方教务（新版）接口 JSON：{ "kbList": [ {kcmc, xm, cdmc, xqmc, xqj, jcs, zcd}, ... ] }
    static func parseZhengFangJSON(_ text: String) -> [RawCourse] {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["kbList"] as? [[String: Any]] else { return [] }

        func str(_ d: [String: Any], _ k: String) -> String {
            if let s = d[k] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let n = d[k] as? NSNumber { return n.stringValue }
            return ""
        }

        return list.compactMap { d in
            let name = str(d, "kcmc")
            guard !name.isEmpty, let wd = Int(str(d, "xqj")) else { return nil }
            let (s, e) = parsePeriods(str(d, "jcs").isEmpty ? str(d, "jc") : str(d, "jcs"))
            guard s > 0 else { return nil }
            let campus = str(d, "xqmc")
            let room = str(d, "cdmc")
            let loc: String
            if campus.isEmpty || room.hasPrefix(campus) { loc = room }
            else if room.isEmpty { loc = campus }
            else { loc = campus + " " + room }
            return RawCourse(name: name, teacher: str(d, "xm"), location: loc,
                             weekday: wd, start: s, end: e, weeks: str(d, "zcd"))
        }
    }

    /// "3-4" / "3-4节" / "[03-04节]" / "5"
    static func parsePeriods(_ s: String) -> (Int, Int) {
        let nums = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let first = nums.first else { return (0, 0) }
        return (first, nums.count > 1 ? max(nums[1], first) : first)
    }

    /// "1-16周" "1-15周(单)" "2-16周(双)" "1-8周,10-16周" "1-16(周)" "3,5,7周" → 周次数组
    static func parseWeeks(_ s: String) -> [Int] {
        let segs = s.replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "、", with: ",")
            .split(separator: ",")
        var out: [Int] = []
        for seg in segs {
            let t = String(seg)
            let odd = t.contains("单"), even = t.contains("双")
            let nums = t.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            var ws: [Int] = []
            if t.contains("-") || t.contains("~") || t.contains("－"), nums.count >= 2, nums[0] <= nums[1] {
                ws = Array(nums[0]...nums[1])
            } else {
                ws = nums
            }
            if odd { ws = ws.filter { $0 % 2 == 1 } }
            if even { ws = ws.filter { $0 % 2 == 0 } }
            out += ws
        }
        return Array(Set(out)).filter { $0 > 0 && $0 < 60 }.sorted()
    }

    static func colorFor(_ name: String, used: inout [String: String]) -> String {
        if let c = used[name] { return c }
        let h = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        var idx = h % Palette.colors.count
        // 尽量让不同课颜色不同
        let taken = Set(used.values)
        for k in 0..<Palette.colors.count where !taken.contains(Palette.colors[(idx + k) % Palette.colors.count]) {
            idx = (idx + k) % Palette.colors.count; break
        }
        used[name] = Palette.colors[idx]
        return Palette.colors[idx]
    }

    static func toCourses(_ raws: [RawCourse], existing: [Course] = []) -> [Course] {
        var colors: [String: String] = [:]
        for c in existing { colors[c.name] = c.colorHex }
        var seen = Set<String>()
        return raws.compactMap { r in
            guard (1...7).contains(r.weekday), r.start > 0, seen.insert(r.id).inserted else { return nil }
            return Course(name: r.name, teacher: r.teacher, location: r.location,
                          weekday: r.weekday, startPeriod: r.start, endPeriod: max(r.end, r.start),
                          weeks: parseWeeks(r.weeks), colorHex: colorFor(r.name, used: &colors))
        }
    }
}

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
