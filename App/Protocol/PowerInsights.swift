import Foundation

/// Back-test each ear using only rates available at the checkpoint.
/// No correction is learned from the run currently being forecast.
struct RateCalibration {
    private(set) var ratios: [Double] = []
    mutating func record(predicted: Double, actual: Double) {
        guard (2...100).contains(predicted), (2...100).contains(actual) else { return }
        ratios = Array((ratios + [actual / predicted]).suffix(8))
    }
    var factor: Double {
        guard ratios.count >= 3 else { return 1 }
        let sorted = ratios.sorted()
        let mid = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        return min(1.15, max(0.85, 1 + (mid - 1) * 0.5))
    }
}

struct PowerForecast {
    let finish: Date
    let perHour: Double
    let historicalRuns: Int
    let usesCurrentRate: Bool
    var calibration = RateCalibration()
}

struct PowerRun {
    let start: Date
    let end: Date
    let change: Int
    var duration: TimeInterval { end.timeIntervalSince(start) }
    var rate: Double { 3600 * Double(change) / duration }
}

extension BatteryHistory {
    // Keep runs separate across gaps, changes of direction and known session boundaries.
    func forecast(_ part: BatteryPart, charging: Bool, now: Date, since: Date? = nil, planning: Bool = false) -> PowerForecast? {
        guard let last = samples.last, let level = last.level(part),
              last.date <= now, now.timeIntervalSince(last.date) < 900,
              planning || (charging ? level < 100 : level > 0),
              since.map({ last.date >= $0 }) ?? true else { return nil }
        var runs: [PowerRun] = []
        var validated = RateCalibration()
        var checkpoint: (sample: BatterySample, rate: Double)?
        var start: BatterySample?
        var prior: BatterySample?
        var count = 0
        let sign = charging ? 1 : -1
        func closeRun() {
            defer { start = nil; prior = nil; count = 0; checkpoint = nil }
            guard let first = start, let end = prior, let a = first.level(part),
                  let b = end.level(part), count >= 3 else { return }
            let run = PowerRun(start: first.date, end: end.date, change: sign * (b - a))
            guard run.duration >= (charging ? 300 : 1200), run.change >= (charging ? 3 : 2),
                  run.rate >= (charging ? 5 : 2), run.rate <= (charging ? 400 : 100) else { return }
            if let check = checkpoint, end.date < last.date, let atCheck = check.sample.level(part) {
                let seconds = end.date.timeIntervalSince(check.sample.date)
                if seconds >= 1200, atCheck - b >= 2 {
                    validated.record(predicted: check.rate, actual: Double(atCheck - b) * 3600 / seconds)
                }
            }
            runs.append(run)
        }
        let cutoff = now.addingTimeInterval(-BatteryHistory.retention)
        for sample in samples where sample.date >= cutoff && sample.date <= now {
            guard let value = sample.level(part) else { closeRun(); continue }
            if let old = prior, let before = old.level(part) {
                let gap = sample.date.timeIntervalSince(old.date)
                let boundary = since.map { old.date < $0 && sample.date >= $0 } ?? false
                if gap > 1200 || gap <= 0 || boundary || sample.sessionStart != old.sessionStart || sign * (value - before) < 0 { closeRun() }
            }
            if start == nil { start = sample }
            count += 1
            if !charging, part != .chargingCase, checkpoint == nil, count >= 3,
               sample.sessionStart != nil, let first = start, let initial = first.level(part) {
                let seconds = sample.date.timeIntervalSince(first.date)
                if seconds >= 1200 && initial - value >= 2 {
                    let rate = Double(initial - value) * 3600 / seconds
                    if (2...100).contains(rate) {
                        let rates = runs.suffix(12).map(\.rate).sorted()
                        let n = rates.count
                        let predicted = n < 2 ? rate : rate * 0.7 + (rates[(n - 1)/2] + rates[n/2]) * 0.15
                        checkpoint = (sample, predicted)
                    }
                }
            }
            prior = sample
        }
        closeRun()
        let current: PowerRun? = runs.last?.end == last.date ? runs.popLast() : nil
        let rates = runs.suffix(12).map(\.rate).sorted()
        let n = rates.count
        let baseline = n >= 2 ? (rates[(n - 1) / 2] + rates[n / 2]) / 2 : nil
        let rate: Double
        switch (current, baseline) {
        case let (run?, median?): rate = run.rate * 0.7 + median * 0.3
        case let (run?, nil): rate = run.rate
        case let (nil, median?): rate = median
        default: return nil
        }
        let delta = charging ? 100 - level : level
        let corrected = charging ? rate : min(100, max(2, rate * validated.factor))
        let finish = last.date.addingTimeInterval(Double(delta) * 3600 / corrected)
        guard planning || finish > now else { return nil }
        return PowerForecast(finish: finish, perHour: corrected, historicalRuns: n, usesCurrentRate: current != nil, calibration: validated)
    }

    /// Compare only paired, non-increasing measurements from the same connection.
    func imbalance(since: Date, now: Date) -> BatteryPart? {
        guard let end = samples.last, let left = end.left, let right = end.right,
              end.date <= now, now.timeIntervalSince(end.date) < 900 else { return nil }
        var first = end
        var count = 0
        for row in samples.reversed() {
            guard row.date >= since, first.date.timeIntervalSince(row.date) <= 1200,
                  let a = row.left, let b = row.right,
                  a >= (first.left ?? 0), b >= (first.right ?? 0) else { break }
            first = row
            count += 1
        }
        let span = end.date.timeIntervalSince(first.date)
        guard count >= 3, span >= 1200, let a = first.left, let b = first.right else { return nil }
        let difference = (a - left) - (b - right)
        guard abs(difference) >= 5, Double(abs(difference)) * 3600 / span >= 10 else { return nil }
        return difference > 0 ? .left : .right
    }
}

/// Only count drops observed within a continuous sequence of readings.
struct EarDrain: Codable, Equatable {
    private(set) var date: Date?
    private(set) var level: Int?
    private(set) var used: Int?
    mutating func add(_ value: Int?, at time: Date) {
        defer { date = time; level = value }
        guard let old = level, let new = value, let date, time >= date,
              time.timeIntervalSince(date) <= 1200, old >= new else { return }
        used = (used ?? 0) + old - new
    }
}
