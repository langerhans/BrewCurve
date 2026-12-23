import Foundation

/// Which bag on the shelf to open today, and why. Mirrors web/src/analysis/dailyBean.ts and
/// android/app …/analysis/DailyBean.kt: same weights, same texts.
enum DailyBean {
    struct Bag {
        let id: UUID
        let name: String
        var process: ProcessMethod = .washed
        var roast: RoastLevel = .light
        var daysOffRoast: Int?
        var remaining: Double = 250
        var onShelf = true
        var decaf = false
        var standout = false
        var neverAgain = false
    }

    struct Cup {
        let bean: UUID?
        let date: Date
        var dose: Double = 15
        /// Stars, 0 = not rated.
        var score: Double = 0
        var espresso = false
    }

    struct Pick: Identifiable, Equatable {
        let id: UUID
        let reasons: [String]
    }

    /// The beans worth brewing now, the best first. Empty without a real choice (fewer than two bags with enough left).
    /// Beans that still rest are never offered.
    static func picks(bags: [Bag], cups: [Cup], espresso: Bool, now: Date, calendar: Calendar = .current) -> [Pick] {
        let history = cups.sorted { $0.date > $1.date }
        let dose = history.first { $0.espresso == espresso && $0.dose > 0 }?.dose ?? (espresso ? 18 : 15)
        let shelf = bags.filter { $0.onShelf && $0.remaining >= dose }
        guard shelf.count >= 2 else { return [] }

        let bagOf = Dictionary(bags.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = history.compactMap { $0.bean.flatMap { bagOf[$0] } }
        let last = recent.first
        let sameBean = recent.prefix(while: { $0.id == last?.id }).count
        let sameProcess = recent.prefix(while: { $0.process == last?.process }).count
        let hour = calendar.component(.hour, from: now), weekend = calendar.isDateInWeekend(now)

        let ready = shelf.filter { bag in bag.daysOffRoast.map { BeanAge.phase($0) != .resting } ?? true }
        let rated: [(bag: Bag, score: Int, pick: Pick)] = ready.map { bag in
            var reasons: [(weight: Int, text: String)] = []
            var score = 0
            func add(_ weight: Int, _ text: String? = nil) {
                score += weight
                if let text { reasons.append((weight, text)) }
            }

            let own = history.filter { $0.bean == bag.id }
            if bag.decaf && hour >= 17 { add(60, tr("Decaf for the evening")) } else if bag.decaf { add(-30) }

            if bag.remaining < dose * 2 { add(45, tr("Enough for one last cup")) }
            if let days = bag.daysOffRoast {
                if BeanAge.phase(days) == .old {
                    add(35, tr("Drink it soon, {n} days off roast", ["n": days]))
                } else if days < BeanAge.restDays + 7 {
                    add(40, tr("Rested {n} days, ready now", ["n": days]))
                } else {
                    add(25, tr("In its prime, {n} days off roast", ["n": days]))
                }
            }

            if let newest = own.first {
                let ago = Int(now.timeIntervalSince(newest.date) / 86_400)
                if ago >= 7 { add(20, tr("You last had it {n} days ago", ["n": ago])) }
            } else {
                add(weekend ? 45 : 30, tr(weekend ? "Weekend, time to open a new one" : "You haven't tried it yet"))
            }

            if let last {
                if bag.id == last.id {
                    add(-40)
                } else if sameProcess >= 3 && bag.process != last.process && last.process != .other {
                    add(40, change(after: sameProcess, last.process))
                } else if sameBean >= 3 {
                    add(30, tr("A change after {n} cups of {bean}", ["n": sameBean, "bean": last.name]))
                }
            }

            let stars = own.map(\.score).filter { $0 > 0 }
            let average = stars.reduce(0, +) / Double(max(stars.count, 1))
            if bag.standout || (stars.count >= 2 && average >= 4.3) {
                add(20, stars.isEmpty ? tr("One of your best") : tr("One of your best, {stars} stars", ["stars": num1(average)]))
            } else if bag.neverAgain || (stars.count >= 2 && average < 2.8) {
                add(-25)
            }

            let here = own.filter { $0.espresso == espresso }.count
            if own.count >= 2 && here == 0 {
                add(-30)
            } else if here == 0 && bag.roast == (espresso ? .light : .dark) {
                add(-15)
            }
            if !weekend && (5..<10).contains(hour) && here >= 2 && average >= 3.5 { add(12, tr("Dialed in, quick for the morning")) }

            // Equal weights keep their order, like the other platforms' stable sort.
            let top = reasons.enumerated().sorted { ($1.element.weight, $0.offset) < ($0.element.weight, $1.offset) }
            return (bag, score, Pick(id: bag.id, reasons: top.prefix(2).map(\.element.text)))
        }
        return rated
            .filter { $0.score > 0 && !$0.pick.reasons.isEmpty }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.bag.name.localizedCompare($1.bag.name) == .orderedAscending }
            .map(\.pick)
    }

    /// "A change after 3 washed coffees".
    private static func change(after count: Int, _ process: ProcessMethod) -> String? {
        switch process {
        case .washed: return tr("A change after {n} washed coffees", ["n": count])
        case .natural: return tr("A change after {n} natural coffees", ["n": count])
        case .honey: return tr("A change after {n} honey coffees", ["n": count])
        case .anaerobic: return tr("A change after {n} anaerobic coffees", ["n": count])
        case .other: return nil
        }
    }

    /// "2026-12-24#1": a pick stays taken or dismissed until the next cup or the next day.
    static func moment(cupsToday: Int, now: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        return "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)#\(cupsToday)"
    }

    static func isDecaf(_ text: String) -> Bool {
        ["decaf", "entkoffein", "koffeinfrei"].contains { text.localizedCaseInsensitiveContains($0) }
    }

    /// The last 200 brews say enough about habits.
    static func picks(beans: [Bean], brews: [Brew], espresso: Bool, now: Date = Date()) -> [Pick] {
        let recent = brews.prefix(200)
        // Finished beans count for "a change after …" too.
        var known = Set<UUID>()
        let all = (beans + recent.compactMap(\.bean)).filter { known.insert($0.id).inserted }
        return picks(bags: all.map(Bag.init), cups: recent.map(Cup.init), espresso: espresso, now: now)
    }
}

extension DailyBean.Bag {
    init(_ bean: Bean) {
        self.init(id: bean.id, name: bean.name, process: bean.process, roast: bean.roastLevel, daysOffRoast: bean.daysOffRoast,
                  remaining: bean.remaining, onShelf: !bean.isArchived,
                  decaf: DailyBean.isDecaf([bean.name, bean.varietal, bean.tastingNotes, bean.notes].joined(separator: " ")),
                  standout: bean.verdict == .standout, neverAgain: bean.buyAgain == .no)
    }
}

extension DailyBean.Cup {
    init(_ brew: Brew) {
        self.init(bean: brew.bean?.id, date: brew.date, dose: brew.dose, score: brew.score, espresso: brew.isEspresso)
    }
}
