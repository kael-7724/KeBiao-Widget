import SwiftUI

/// 只在 -demo 截图模式下起作用：直接打开某个弹出页，方便在 CI 里检查外观
struct DemoSheet: ViewModifier {
    @EnvironmentObject var model: TimetableModel
    @State private var page: String? = TimetableModel.demo ? UserDefaults.standard.string(forKey: "page") : nil

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { page != nil }, set: { if !$0 { page = nil } })) {
            view.environmentObject(model)
        }
    }

    @ViewBuilder private var view: some View {
        let t = model.timetable
        let day = WeekGridView.monday(of: Date())
        switch page {
        case "detail": DetailSheet(hit: GridHit(day: day, course: t.courses(on: day).first))
        case "sync": if let r = SyncResult.parse(Self.json) { SyncPreview(result: r) {} }
        case "ops":
            OpsSheet(pending: PendingOps(payload: AdjustPayload(v: 1, note: "示例", ops: [
                AdjustOp(op: "room", date: Adjustment.key(day), name: "高等数学", location: "主校区 A305"),
                AdjustOp(op: "cancel", date: Adjustment.key(day), name: "线性代数"),
                AdjustOp(op: "addAgenda", date: Adjustment.key(day), name: "班会", time: "19:00-20:00"),
            ])))
        case "settings": SettingsView()
        case "reminders": NavigationStack { ReminderSettings() }
        case "shortcut": NavigationStack { ShortcutGuide() }
        case "login": AutoLoginForm(host: "jw.example.edu.cn")
        case "topics": TopicsView()
        case "editor": ItemEditor(draft: ItemDraft(day: Date()))
        default: NavigationStack { DayRulesView() }
        }
    }

    private static let json = """
    {"ok":true,"errors":[],"terms":[
     {"xnm":"2026","xqm":"3","sundayFirst":true,"week1Monday":"2026-08-31","kbList":[
      {"kcmc":"高等数学","xm":"张老师","cdmc":"A101","xqmc":"主校区","xqj":"1","jcs":"1-2","zcd":"1-16周","xf":"5"},
      {"kcmc":"程序设计","xm":"李老师","cdmc":"机房3","xqmc":"主校区","xqj":"2","jcs":"3-4","zcd":"1-8周","xf":"3"}],
      "sjkList":[{"kcmc":"电子工艺实习","qsjsz":"17-18周","xf":"1"}]},
     {"xnm":"2026","xqm":"12","sundayFirst":true,"week1Monday":"2027-03-01","kbList":[{"kcmc":"数字电路","xqj":"2","jcs":"1-2","zcd":"1-16周"}]}],
     "exams":[{"kcmc":"大学物理","kssj":"2027-01-05(14:00-16:00)","cdmc":"C201","ksmc":"期末考试"}],
     "grades":[{"kcmc":"微积分","xnmmc":"2025-2026","xqmmc":"2","xf":"5","cj":"88","jd":"3.8","ksxz":"正常考试"},
               {"kcmc":"体育 2","xnmmc":"2025-2026","xqmmc":"2","xf":"1","cj":"良","jd":"3.5","ksxz":"正常考试"}],
     "notices":[]}
    """
}
