import Foundation

/// Демо-режим для проверки вёрстки в симуляторе (запуск с аргументом -demoShots).
/// В обычном запуске не используется.
enum Demo {
    static var on: Bool { ProcessInfo.processInfo.arguments.contains("-demoShots") }

    static var startTab: Int {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-tab"), i + 1 < a.count, let t = Int(a[i + 1]) { return t }
        return 0
    }

    /// -screen ai / school — сразу открыть экран для скриншота.
    static var screen: String {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-screen"), i + 1 < a.count { return a[i + 1] }
        return ""
    }

    @MainActor static func fill(_ m: AppModel) {
        guard on, m.homework.isEmpty else { return }
        m.enterLocalOnly()
        let subj = ["Основы безопасности и защиты Родины", "Физика", "Биология", "Русский язык", "Вероятность и статистика",
                    "Музыка", "Физическая культура", "История", "Алгебра", "Химия", "Литература", "География"]
        let times = [("08:15", "08:55"), ("09:05", "09:45"), ("09:55", "10:35"), ("10:55", "11:35"),
                     ("11:55", "12:35"), ("12:45", "13:25"), ("13:35", "14:15"), ("14:25", "15:05")]
        for day in -1...6 {
            let d = D.str(D.add(Date(), days: day))
            for (i, t) in times.enumerated() {
                m.save(lesson: Lesson(id: "D|\(d)|\(i)", date: d, start: t.0, end: t.1, subject: subj[(i + day + 12) % subj.count],
                                      room: "каб. \(200 + i)", teacher: "", cancelled: false, custom: true, edited: false, num: i + 1))
            }
        }
        for i in 0..<14 {
            m.save(homework: Homework(id: "D|hw\(i)", subject: subj[i % subj.count],
                                      text: "Параграф \(i + 10), упражнения \(i * 3 + 1)–\(i * 3 + 5), выучить определения и подготовить ответы на вопросы в конце параграфа",
                                      due: D.str(D.add(Date(), days: i / 3 - 1)), done: false, custom: true, edited: false))
        }
        let vals = ["5", "4", "3", "5", "3/2", "4", "5", "2", "4", "5"]
        for i in 0..<30 {
            m.save(mark: Mark(id: "D|m\(i)", subject: subj[i % subj.count], value: vals[i % vals.count], weight: 1 + i % 2,
                              date: D.str(D.add(Date(), days: -i)), note: "", custom: true, edited: false))
        }
    }
}
