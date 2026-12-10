import Foundation
import Observation

/// The trackers section of settings: every tracker the data has, in its groups and order, with its daily target to
/// change, a way to hide or show it, and a way back to the data's default. What the person sets is kept at once; the
/// day and the overview take their trackers from `trackers` when settings closes.
@MainActor @Observable final class TargetsScreen {
    /// One tracker's row, as text.
    struct Row: Identifiable, Equatable {
        /// The nutrient's key.
        let id: String
        let name: String
        let unit: String
        /// False for a nutrient shown for reference, which has no target to change.
        let hasTarget: Bool
        let isYours: Bool
        let hidden: Bool
        /// Under the name: "Default", "Yours. Default 50 g", "For reference: 275 g a day. Not a target.", or that it is hidden.
        let note: String
        /// What VoiceOver reads for the row: "Protein, target 60 g a day, yours; default 50".
        let sentence: String
    }

    /// One card of rows, named as the day names it.
    struct RowGroup: Identifiable, Equatable {
        let name: String
        let rows: [Row]
        var id: String { name }
    }

    private let nutrients: [Nutrient]
    private let store: TargetStore
    private let read: () throws -> [TargetChoice]
    /// A target more than this many times its default is refused: the data's setting.
    private let mostTimesTheDefault: Double
    /// The person's language and region, asked each time: they can change while the app is open.
    private let locale: () -> Locale
    /// What the person set, as the store holds it, read again after each change.
    private var choices: [TargetChoice]
    /// The text of each field being typed in, by nutrient; a field not typed in shows its target.
    private var typed: [String: String] = [:]
    /// Why the last entry in a field was refused, by nutrient.
    private var refusals: [String: String] = [:]
    /// Behind the info button beside the section's heading.
    static let explanation = "Daily targets. Hide a tracker to take it off the day and the overview."
    /// What went wrong reading the targets the person set, if it did.
    private(set) var failure: String?

    /// `read` is the store's own read unless a test gives one that fails.
    init(nutrients: [Nutrient], store: TargetStore, mostTimesTheDefault: Double, locale: @escaping () -> Locale = { .current },
         read: (() throws -> [TargetChoice])? = nil) {
        self.nutrients = nutrients
        self.store = store
        self.read = read ?? { try store.all() }
        self.mostTimesTheDefault = mostTimesTheDefault
        self.locale = locale
        do { choices = try self.read() } catch {
            choices = []
            failure = "Oat could not read the targets you set, so the day shows the usual ones."
        }
    }

    /// The trackers the day and the overview show.
    var trackers: [Tracker] { Tracker.shown(nutrients, choices: choices) }

    var groups: [RowGroup] {
        nutrients.reduce(into: []) { groups, nutrient in
            let row = row(nutrient)
            if groups.last?.name == nutrient.group {
                groups[groups.count - 1] = RowGroup(name: nutrient.group, rows: groups[groups.count - 1].rows + [row])
            } else {
                groups.append(RowGroup(name: nutrient.group, rows: [row]))
            }
        }
    }

    /// What the target field of `key` shows: what is being typed, or the target.
    func text(_ key: String) -> String {
        typed[key] ?? nutrient(key).map { field.string(from: Tracker.written(target(of: $0)) as NSNumber) ?? "" } ?? ""
    }

    /// The person typed in the field of `key`. Typing again clears the refusal; the field handing back the same text, as
    /// it does when it stops being edited, does not.
    func type(_ text: String, for key: String) {
        guard text != self.text(key) else { return }
        typed[key] = text
        refusals[key] = nil
    }

    func message(_ key: String) -> String? { refusals[key] }

    /// Keeps what was typed in the field of `key` as its target, or says in plain words why not and keeps nothing.
    /// It is kept as the day's cards write it (`Tracker.written`), so the field, the card and whether it is met agree.
    /// The data's default typed in is not the person's own: the tracker then follows the data again.
    func commit(_ key: String) {
        // Read first: a refusal names the target that stays, which is the person's own only once it is read.
        guard let text = typed[key], let nutrient = nutrient(key), known(key) else { return }
        let old = "The target stays \(words(target(of: nutrient), nutrient))."
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let most = nutrient.defaultTarget * mostTimesTheDefault
        guard !trimmed.isEmpty else { refusals[key] = "Type a number. \(old)"; return }
        guard let value = field.number(from: trimmed)?.doubleValue, value.isFinite else { refusals[key] = "That is not a number. \(old)"; return }
        let amount = Tracker.written(value)
        guard amount > 0 else { refusals[key] = "A target must be more than 0. \(old)"; return }
        guard amount <= most else {
            refusals[key] = "That is more than \(words(most, nutrient)), \(number(mostTimesTheDefault)) times the default. \(old)"
            return
        }
        if save(TargetChoice(nutrient: key, target: amount == Tracker.written(nutrient.defaultTarget) ? nil : amount, hidden: hidden(key))) { typed[key] = nil }
    }

    /// A hidden row has no field, so what was typed in it goes with it.
    func hide(_ key: String) { if known(key), save(TargetChoice(nutrient: key, target: choice(key)?.target, hidden: true)) { typed[key] = nil } }
    func show(_ key: String) { if known(key) { save(TargetChoice(nutrient: key, target: choice(key)?.target, hidden: false)) } }

    /// Back to the data's default target.
    func reset(_ key: String) {
        guard known(key) else { return }
        typed[key] = nil
        save(TargetChoice(nutrient: key, target: nil, hidden: hidden(key)))
    }

    /// True when what the person set is known. After a read that failed it is read again first, and the change to
    /// `key` is refused while it still cannot be: every change keeps the other half of the choice (a hide keeps the
    /// target, a new target keeps the hiding), and built on choices that were not read it would wipe that half.
    private func known(_ key: String) -> Bool {
        guard failure != nil else { return true }
        do {
            choices = try read()
            failure = nil
            return true
        } catch {
            refusals[key] = "Oat could not read the targets you set, so nothing was changed. Try again."
            return false
        }
    }

    /// Settings closed: what is still being typed is kept if it can be. What is refused, or could not be saved, stays
    /// in its field with the reason, so the row says why when settings opens again. A refusal with nothing typed (a
    /// hide, a show or a use of the default that failed) is forgotten: nothing would ever clear it.
    func closed() {
        for key in typed.keys { commit(key) }
        refusals = refusals.filter { typed[$0.key] != nil }
    }

    /// Keeps `choice`, then reads every choice back, so the screen shows what the store holds. True when it was kept.
    /// Kept but not read back: the screen says so, and the next change reads first, so it is not built on old choices.
    @discardableResult private func save(_ choice: TargetChoice) -> Bool {
        do { try store.set(choice) } catch {
            refusals[choice.nutrient] = "Oat could not save that. Try again."
            return false
        }
        do { choices = try read() } catch {
            failure = "Oat kept that but could not read your targets again, so some may show an older value."
        }
        refusals[choice.nutrient] = nil
        return true
    }

    private func row(_ nutrient: Nutrient) -> Row {
        let key = nutrient.key, hasTarget = nutrient.kind != .reference, isYours = choice(key)?.target != nil, hidden = hidden(key)
        let note: String, sentence: String
        if hidden {
            note = "Hidden from the day and the overview"
            sentence = "\(nutrient.name), hidden from the day and the overview"
        } else if !hasTarget {
            // The day and the overview measure a reference against this amount, so the row says it.
            let amount = "\(words(nutrient.defaultTarget, nutrient)) a day"
            note = "For reference: \(amount). Not a target."
            sentence = "\(nutrient.name), for reference, \(amount), not a target"
        } else {
            let target = "\(nutrient.name), target \(words(target(of: nutrient), nutrient)) a day"
            note = isYours ? "Yours. Default \(words(nutrient.defaultTarget, nutrient))" : "Default"
            sentence = isYours ? "\(target), yours; default \(number(nutrient.defaultTarget))" : "\(target), the default"
        }
        return Row(id: key, name: nutrient.name, unit: nutrient.unit, hasTarget: hasTarget, isYours: isYours && hasTarget, hidden: hidden,
                   note: note, sentence: sentence)
    }

    private func nutrient(_ key: String) -> Nutrient? { nutrients.first { $0.key == key } }
    private func choice(_ key: String) -> TargetChoice? { choices.first { $0.nutrient == key } }
    private func hidden(_ key: String) -> Bool { choice(key)?.hidden ?? false }
    private func target(of nutrient: Nutrient) -> Double { choice(nutrient.key)?.target ?? nutrient.defaultTarget }

    /// "50 g", "2,300 mg": as the day's cards write an amount.
    private func words(_ value: Double, _ nutrient: Nutrient) -> String { "\(number(value)) \(nutrient.unit)" }
    private func number(_ value: Double) -> String {
        Tracker.written(value).formatted(.number.locale(locale()).precision(.fractionLength(0...1)))
    }

    /// Reads and writes a field's number in the phone's own decimal mark, and no other: "1,5" is not one and a half
    /// on a phone that writes "1.5", and it is not refused for being fifteen. No grouping mark, which would not read back.
    private var field: NumberFormatter {
        let format = NumberFormatter()
        format.locale = locale()
        format.numberStyle = .decimal
        format.usesGroupingSeparator = false
        format.isLenient = false
        format.maximumFractionDigits = 1
        return format
    }
}
