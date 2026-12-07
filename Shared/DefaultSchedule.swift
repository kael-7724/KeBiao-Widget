import Foundation

/// 内置课表（首次打开 App 时的数据；小组件拿不到共享数据时也用它）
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
        .init(index: 9, start: "18:30", end: "19:15"),
        .init(index: 10, start: "19:20", end: "20:05"),
        .init(index: 11, start: "20:10", end: "20:55"),
        .init(index: 12, start: "21:00", end: "21:45"),
    ]

    static let courses: [Course] = [
        Course(name: "高等数学", teacher: "张老师", location: "主校区 A101",
               weekday: 3, startPeriod: 3, endPeriod: 4, colorHex: "3F9187"),
        Course(name: "大学物理", teacher: "王老师", location: "主校区 B203",
               weekday: 1, startPeriod: 7, endPeriod: 8, colorHex: "3460C8"),
        Course(name: "体育", teacher: "李老师", location: "主校区 C302",
               weekday: 4, startPeriod: 7, endPeriod: 8, colorHex: "3A72B8"),
    ]

    static var timetable: Timetable {
        Timetable(semesterStart: nil, totalWeeks: 20, periods: periods, courses: courses)
    }
}
