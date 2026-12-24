import Foundation

/// 首次打开 App 时的数据：只有节次时间，没有课（从教务系统同步或手动添加）
enum DefaultSchedule {
    static let periods: [PeriodTime] = [
        .init(index: 1, start: "08:30", end: "09:15"),
        .init(index: 2, start: "09:20", end: "10:05"),
        .init(index: 3, start: "10:25", end: "11:10"),
        .init(index: 4, start: "11:15", end: "12:00"),
        .init(index: 5, start: "13:50", end: "14:35"),
        .init(index: 6, start: "14:40", end: "15:25"),
        .init(index: 7, start: "15:45", end: "16:30"),
        .init(index: 8, start: "16:35", end: "17:20"),
        .init(index: 9, start: "18:20", end: "19:05"),
        .init(index: 10, start: "19:10", end: "19:55"),
        .init(index: 11, start: "20:00", end: "20:45"),
    ]

    static var timetable: Timetable {
        Timetable(terms: [Term(id: "local", name: "本学期")], periods: periods)
    }

    /// 示例数据（虚构的课程、老师和教室），用在小组件库的预览和效果图里
    static func sample(around now: Date = Date()) -> Timetable {
        let cal = Calendar.mondayFirst
        let today = cal.startOfDay(for: now)
        let monday = cal.date(byAdding: .day, value: -(today.isoWeekday - 1), to: today)!
        func c(_ n: String, _ t: String, _ l: String, _ wd: Int, _ a: Int, _ b: Int, _ color: Int) -> Course {
            Course(name: n, teacher: t, location: "主校区 " + l, weekday: wd, startPeriod: a, endPeriod: b, colorHex: Palette.colors[color])
        }
        var t = timetable
        t.terms = [Term(id: "sample", name: "示例学期", start: cal.date(byAdding: .day, value: -7 * 9, to: monday), totalWeeks: 20, courses: [
            c("高等数学", "张老师", "A101", 1, 1, 2, 0), c("大学物理", "王老师", "B203", 1, 5, 6, 1),
            c("程序设计", "李老师", "机房 3", 2, 3, 4, 2), c("线性代数", "赵老师", "A205", 3, 3, 4, 3),
            c("大学英语", "陈老师", "C302", 3, 7, 8, 4), c("体育", "周老师", "操场", 4, 7, 8, 5),
            c("电路基础", "吴老师", "B410", 4, 1, 2, 6), c("高等数学", "张老师", "A101", 5, 3, 4, 0),
            c("电影赏析", "郑老师", "C101", 1, 9, 11, 7),
        ], practices: [Practice(name: "电子工艺实习", teacher: "钱老师", weeks: [17, 18], credit: "1")]),
        Term(id: "sample2", name: "示例下学期", start: cal.date(byAdding: .day, value: 7 * 16, to: monday), totalWeeks: 18, courses: [
            c("信号与系统", "孙老师", "B305", 1, 3, 4, 1), c("数字电路", "冯老师", "B407", 2, 1, 2, 3),
        ])]
        func at(_ d: Int, _ h: Int, _ m: Int) -> Date { cal.date(byAdding: .minute, value: (d * 24 + h) * 60 + m, to: today)! }
        func key(_ d: Int) -> String { Adjustment.key(at(d, 0, 0)) }
        t.exams = [Exam(name: "大学物理", start: at(5, 14, 0), end: at(5, 16, 0), location: "主校区 C201", kind: "期末考试", seat: "17"),
                   Exam(name: "高等数学", start: at(12, 9, 0), end: at(12, 11, 0), location: "主校区 A301", kind: "期末考试")]
        t.events = [Exam(name: "读书会", start: at(0, 12, 20), end: at(0, 13, 20), location: "图书馆 201"),
                    Exam(name: "英语角", start: at(1, 21, 0), end: at(1, 22, 0), location: "学生活动中心")]
        t.agenda = [AgendaItem(title: "交实验报告", date: key(0), start: "23:00", kind: "截止"),
                    AgendaItem(title: "社团面试", date: key(3), start: "18:30", end: "20:00", location: "学生活动中心"),
                    AgendaItem(title: "报名截止", date: key(9), kind: "截止")]
        t.grades = [Grade(name: "微积分", term: "2025-2026 第2学期", credit: 5, score: "88", point: 3.8, nature: "学科基础课程", examKind: "正常考试"),
                    Grade(name: "大学英语 1", term: "2025-2026 第2学期", credit: 3, score: "良", point: 3.5, nature: "公共必修课程", examKind: "正常考试"),
                    Grade(name: "计算机基础", term: "2025-2026 第1学期", credit: 2, score: "92", point: 4.2, nature: "公共必修课程", examKind: "正常考试")]
        t.progress = StudyProgress(gpa: "3.78", total: "60", passed: "24", failed: "0", left: "28", taking: "8")
        t.notices = [Notice(time: key(-1) + " 10:00:00", text: "调课或换教室或换教师提醒:李老师于第10周星期二第3-4节在机房 3上的程序设计课程调课到第11周星期二第3-4节机房 5上课，请各位同学相互告知！")]
        return t
    }
}
