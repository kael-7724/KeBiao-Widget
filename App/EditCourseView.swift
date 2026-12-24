import SwiftUI

struct EditCourseView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @State var course: Course
    @State private var weeksInput: String = ""
    @State private var term: String
    private let onDone: () -> Void

    init(course: Course, termID: String?, onDone: @escaping () -> Void = {}) {
        _term = State(initialValue: termID ?? "")
        self.onDone = onDone
        _course = State(initialValue: course)
        _weeksInput = State(initialValue: weeksText(course.weeks))
    }

    private var isNew: Bool { model.termID(of: course) == nil }
    private var totalWeeks: Int { model.timetable.terms.first { $0.id == term }?.totalWeeks ?? 20 }

    var body: some View {
        NavigationStack {
            Form {
                Section("课程") {
                    TextField("课程名", text: $course.name)
                    TextField("老师", text: $course.teacher)
                    TextField("地点", text: $course.location)
                    if isNew && model.timetable.terms.count > 1 {
                        Picker("学期", selection: $term) { ForEach(model.timetable.terms) { Text($0.name).tag($0.id) } }
                    }
                }
                Section("时间") {
                    Picker("星期", selection: $course.weekday) {
                        ForEach(1...7, id: \.self) { Text(weekdayNames[$0]).tag($0) }
                    }
                    Stepper("开始：第 \(course.startPeriod) 节", value: $course.startPeriod, in: 1...model.maxPeriod)
                    Stepper("结束：第 \(course.endPeriod) 节", value: $course.endPeriod, in: course.startPeriod...model.maxPeriod)
                    TextField("周次（如 1-8, 10, 12-16；留空=每周）", text: $weeksInput)
                        .keyboardType(.numbersAndPunctuation)
                    HStack {
                        Button("单周") { weeksInput = weeksText(Array(stride(from: 1, through: totalWeeks, by: 2))) }
                        Spacer()
                        Button("双周") { weeksInput = weeksText(Array(stride(from: 2, through: totalWeeks, by: 2))) }
                        Spacer()
                        Button("每周") { weeksInput = "" }
                    }
                    .buttonStyle(.borderless)
                }
                Section("颜色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8)) {
                        ForEach(Palette.colors, id: \.self) { hex in
                            Circle().fill(Color(hex: hex))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Color.primary, lineWidth: course.colorHex == hex ? 3 : 0))
                                .onTapGesture { course.colorHex = hex }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("预览") {
                    CourseBlock(course: course).frame(width: 60, height: 130)
                        .frame(maxWidth: .infinity)
                }
                if !isNew {
                    Section {
                        Button("删除这门课", role: .destructive) {
                            model.delete(course); dismiss(); onDone()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "添加课程" : "编辑课程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        course.weeks = parseWeeks(weeksInput)
                        if course.endPeriod < course.startPeriod { course.endPeriod = course.startPeriod }
                        course.edited = isNew ? nil : true
                        model.upsert(course, termID: term)
                        dismiss(); onDone()
                    }
                    .disabled(course.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
