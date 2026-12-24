import SwiftUI

import Observation

/// "Just weigh": a plain scale + timer screen, with no recipe and nothing saved.
@Observable
final class QuickWeighModel {
    private(set) var weight: Double = 0
    private(set) var flow: Double = 0
    private(set) var elapsed: TimeInterval = 0
    private(set) var isRunning = false
    /// Waiting for the first pour after a tare (auto-start).
    private(set) var isArmed = false
    private(set) var samples: [WeightSample] = []
    var autoStart = true
    /// The coffee dose, for the live brew ratio.
    private(set) var coffee: Double?

    @ObservationIgnored private let scale: ScaleManager
    @ObservationIgnored private var startDate: Date?
    @ObservationIgnored private var accumulated: TimeInterval = 0
    @ObservationIgnored private var recent: [(date: Date, grams: Double)] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var awaitingZero = false
    @ObservationIgnored private var lastSampleT: Double = -1
    private static let maxSamples = 9_000

    init(scale: ScaleManager = .shared) {
        self.scale = scale
        self.weight = scale.weight
    }

    func activate() {
        scale.onWeight = { [weak self] grams, date in self?.ingest(grams, at: date) }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if AppSettings.keepAwake { UIApplication.shared.isIdleTimerDisabled = true }
    }

    func deactivate() {
        timer?.invalidate()
        timer = nil
        scale.onWeight = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func tare() {
        scale.tare()
        reset()
        // Arm only once the scale actually reports ~0 g, so the pre-tare weight can't trigger a start.
        awaitingZero = true
        Haptics.tap()
    }

    /// Keeps what is on the scale as the coffee dose and zeroes it. The timer isn't armed yet: the brewer comes next.
    func useAsCoffee() {
        guard let dose = QuickRatio.dose(from: weight) else { return }
        coffee = dose
        scale.tare()
        reset()
        awaitingZero = false
        Haptics.tap()
    }

    func clearCoffee() {
        coffee = nil
        Haptics.tap()
    }

    func toggleTimer() {
        isRunning ? pause() : start()
        Haptics.tap()
    }

    func reset() {
        pause()
        accumulated = 0
        elapsed = 0
        samples = []
        lastSampleT = -1
        isArmed = false
    }

    private func start() {
        startDate = Date()
        isRunning = true
        isArmed = false
    }

    private func pause() {
        if let startDate { accumulated += Date().timeIntervalSince(startDate) }
        startDate = nil
        isRunning = false
    }

    private func tick() {
        elapsed = accumulated + (startDate.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private func ingest(_ grams: Double, at date: Date) {
        guard grams.isFinite else { return }
        weight = grams
        recent.append((date, grams))
        recent.removeAll { date.timeIntervalSince($0.date) > 3 }
        if recent.count > BrewSession.maxRecentReadings { recent.removeFirst(recent.count - BrewSession.maxRecentReadings) }
        flow = BrewSession.slope(of: recent, window: 1.2, now: date)

        if awaitingZero, abs(grams) < 1 {
            awaitingZero = false
            isArmed = autoStart
        }
        if isArmed, !isRunning, grams >= AppSettings.autoStartThreshold { start() }
        if isRunning {
            let t = accumulated + (startDate.map { date.timeIntervalSince($0) } ?? 0)
            if t - lastSampleT >= 0.2, samples.count < Self.maxSamples {
                samples.append(WeightSample(t: t, w: grams))
                lastSampleT = t
            }
        }
    }
}

struct QuickWeighView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ScaleManager.self) private var scale
    @AppStorage(SettingsKey.quickWeighAutoStart) private var autoStart = true
    @State private var model = QuickWeighModel()
    @State private var showConnect = false

    var body: some View {
        VStack(spacing: 18) {
            header
            if !scale.isReady { connectCard }

            VStack(spacing: 4) {
                Text(model.weight.scaleReadout)
                    .font(.system(size: 88, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(tr("grams · {flow} g/s", ["flow": num1(max(model.flow, 0))]))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.top, 8)

            VStack(spacing: 2) {
                Text(model.elapsed.mmss)
                    .font(.system(size: 44, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text(timerHint)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(model.isArmed ? Color.accentColor : Color.secondary)
            }

            ratioRow

            Toggle(tr("Start the timer when I start pouring"), isOn: $autoStart)
                .font(.subheadline)
                .padding(.horizontal, 4)
                .onChange(of: autoStart) { model.autoStart = autoStart }

            if model.samples.count > 2 {
                BrewChart(samples: model.samples, currentTime: model.isRunning ? model.elapsed : nil, height: 160)
            }
            Spacer(minLength: 0)
            // At the bottom, in reach of the thumb.
            HStack(spacing: 10) {
                ActionTile(title: tr("Reset"), symbol: "arrow.counterclockwise") { model.reset() }
                    .accessibilityIdentifier("quickweigh.reset")
                ActionTile(title: tr("Tare"), symbol: "arrow.down.to.line", tinted: true) { model.tare() }
                    .accessibilityIdentifier("quickweigh.tare")
            }
            Button { model.toggleTimer() } label: {
                Label(tr(model.isRunning ? "Pause timer" : "Start timer"), systemImage: model.isRunning ? "pause.fill" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityIdentifier("quickweigh.timer")
        }
        .padding()
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            model.autoStart = autoStart
            model.activate()
        }
        .onDisappear { model.deactivate() }
        .sheet(isPresented: $showConnect) { ScaleConnectSheet() }
    }

    private var timerHint: String {
        if model.isRunning { return tr("Timer running") }
        if model.isArmed { return tr("Start pouring, the timer starts automatically") }
        return tr(autoStart ? "Tare, then pour. The timer starts by itself" : "Press Start when you pour")
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Close"))
            .accessibilityIdentifier("quickweigh.close")
            Spacer()
            Text(tr("Quick weigh")).font(.headline)
            Spacer()
            Button { showConnect = true } label: {
                HStack(spacing: 4) {
                    Circle().fill(scale.isReady ? Color.green : Color.secondary).frame(width: 8, height: 8)
                    Image(systemName: "scalemass.fill").font(.caption)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Scale connection"))
        }
    }

    private var connectCard: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: "scalemass").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("No scale connected")).font(.headline)
                    Text(tr("Connect your scale (BOOKOO, Timemore Dot, Decent) or turn on the demo scale.")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("Connect")) { showConnect = true }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    /// Brewing without a recipe: weigh the coffee, keep it as the dose, then watch the ratio while pouring.
    @ViewBuilder
    private var ratioRow: some View {
        if let coffee = model.coffee {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Coffee {amount}", ["amount": coffee.grams1])).font(.subheadline.weight(.semibold))
                    Text(tr("{ratio} is {amount}", ["ratio": "1:\(Int(QuickRatio.usual))", "amount": (coffee * QuickRatio.usual).grams]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(QuickRatio.text(weight: model.weight, coffee: coffee).map(num) ?? "1:–")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(tr("Brew ratio"))
                    .accessibilityValue(QuickRatio.text(weight: model.weight, coffee: coffee).map(num) ?? tr("nothing poured yet"))
                Button { model.clearCoffee() } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Remove the coffee dose"))
            }
            .monospacedDigit()
            .padding(.leading, 16)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else if scale.isReady {
            let dose = QuickRatio.dose(from: model.weight)
            Button { model.useAsCoffee() } label: {
                Label(dose.map { tr("Use {amount} as coffee dose", ["amount": $0.grams1]) } ?? tr("Weigh coffee to see the ratio"), systemImage: "divide.circle")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(dose == nil ? Color.secondary : Color.accentColor)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(dose == nil || model.isRunning)
            .accessibilityIdentifier("quickweigh.coffee")
        }
    }
}
