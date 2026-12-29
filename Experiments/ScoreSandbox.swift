// Standalone design exercise. Synthetic, already normalized inputs only.
// No HealthKit, identifiers, files, network or app target membership.
// From the project root run bash Scripts/sandbox.sh.
import Foundation

func bound(_ x: Double, _ low: Double, _ high: Double) -> Double {
    min(high, max(low, x))
}

struct Recovery {
    var score: Int
    var partial: Bool
}

// Pass deviations in robust standard units. Positive HR means higher sleeping HR.
func morning(hrv: Double?, heart: Double?, sleep: Double?) -> Recovery? {
    guard let heart, let sleep, heart.isFinite, sleep.isFinite else { return nil }
    let validHRV = hrv.flatMap { $0.isFinite ? $0 : nil }
    let c = { (x: Double) in bound(x, -2, 2) }
    let z = 0.40 * c(validHRV ?? 0) - 0.35 * c(heart) + 0.25 * c(sleep)
    return Recovery(score: Int(bound(50 + 25 * z, 0, 100).rounded()), partial: validHRV == nil)
}

// One homogeneous slice of observed time. real inputs must first be cut into
// mutually exclusive intervals. ratio is a personal reference fraction, not %HRmax.
enum Kind { case strength, otherWorkout, everyday }
func unitRate(_ kind: Kind, ratio: Double?, mets: Double? = nil, stepsPerMinute: Double? = nil) -> Double? {
    let h = ratio.flatMap { $0.isFinite ? 5 * pow(bound(($0 - 0.20) / 0.80, 0, 1), 1.5) : nil }
    let met = mets.flatMap { $0.isFinite && $0 > 0 ? bound(0.35 * ($0 - 1.5), 0, 1.5) : nil }
    let cadence = stepsPerMinute.flatMap { $0.isFinite && $0 >= 0 ? bound($0 / 120, 0, 1) : nil }
    let m = met ?? cadence
    if kind == .everyday {
        guard let m else { return nil }
        return m > 0 ? max(h ?? 0, m) : 0
    }
    return h ?? m
}

func liftDose(unpaused: Double, observed: Double) -> Double {
    max(observed, 1.6 * bound(unpaused, 0, 75))
}

func strain(_ units: Double?) -> Double? {
    guard let units, units.isFinite, units >= 0 else { return nil }
    return 21 * (1 - exp(-units / 180))
}

func fmt(_ x: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), x) }
func report(_ name: String, _ units: Double) {
    print("\(name)  |  \(fmt(units)) units  |  \(fmt(strain(units)!)) / 21")
}
let low = 50 * unitRate(.strength, ratio: 0.35)!
let leg = liftDose(unpaused: 50, observed: low)
let row = 20 * unitRate(.otherWorkout, ratio: 0.80)!
let chores = 60 * unitRate(.everyday, ratio: nil, mets: 3.5)!
let activeDay = leg + row + chores
let typical = morning(hrv: 0, heart: 0, sleep: 0)!
let short = morning(hrv: 0, heart: 0, sleep: -2)!
let shifted = morning(hrv: -1, heart: 1, sleep: -1)!
let partial = morning(hrv: nil, heart: 1, sleep: -1)!
print("Design scenarios • synthetic • no live readings")
report("50 min quiet-wrist lift, heart signal alone", low)
report("Same lift, with session floor", leg)
report("20 min hard row", row)
report("60 min of separate chores", chores)
report("One day with all three", activeDay)
print("Morning scores • typical \(typical.score) • short sleep \(short.score) • three unfavorable deviations \(shifted.score) • missing HRV \(partial.score) (partial)")
precondition(typical.score == 50 && !typical.partial)
precondition(short.score < typical.score && shifted.score == 25 && partial.partial)
precondition(morning(hrv: 1, heart: nil, sleep: 0) == nil)
precondition(morning(hrv: 1, heart: 0, sleep: nil) == nil)
precondition(leg == 80 && leg > low && liftDose(unpaused: 180, observed: 0) == 120)
precondition(liftDose(unpaused: 40, observed: 110) == 110)
precondition(unitRate(.everyday, ratio: 0.90, mets: 1.2) == 0)
precondition(unitRate(.everyday, ratio: 0.90) == nil)
precondition(unitRate(.everyday, ratio: nil, mets: 3.5, stepsPerMinute: 120) == unitRate(.everyday, ratio: nil, mets: 3.5))
precondition(unitRate(.otherWorkout, ratio: nil, stepsPerMinute: 60) == 0.5)
precondition(strain(nil) == nil && strain(-1) == nil && strain(0) == 0)
precondition(strain(activeDay)! < strain(leg)! + strain(row)! + strain(chores)!)
for x in 1...2000 {
    let v = Double(x)
    precondition(strain(v)! >= strain(v-1)! && strain(v)! <= 21)
}
print("Synthetic formula checks passed. No validation on a wearer.")
