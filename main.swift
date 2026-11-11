import Cocoa

private struct Session {
    let label: String
    let seconds: TimeInterval?
}

private struct Detection {
    let pid: pid_t
    let remaining: TimeInterval?
    let total: TimeInterval?
}

private let sessions: [Session] = [
    Session(label: "15 Minutes", seconds: 15 * 60),
    Session(label: "30 Minutes", seconds: 30 * 60),
    Session(label: "1 Hour", seconds: 60 * 60),
    Session(label: "2 Hours", seconds: 2 * 60 * 60),
    Session(label: "4 Hours", seconds: 4 * 60 * 60),
    Session(label: "8 Hours", seconds: 8 * 60 * 60),
    Session(label: "Indefinitely", seconds: nil)
]

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var headerView: CaffeinateHeaderView!
    private var stopMenuItem: NSMenuItem!
    private var durationItems: [NSMenuItem] = []

    private var caffeinate: Process?
    private var endDate: Date?
    private var activeLabel: String?
    private var activeSeconds: TimeInterval?
    private var generation = 0
    private var phase: CGFloat = 0
    private var waveTimer: Timer?

    private var externalPID: pid_t?
    private var externalEnd: Date?
    private var externalTotal: TimeInterval?
    private var detecting = false
    private var lastDetection = Date.distantPast

    private let lidPreferenceKey = "lidClosedPreference"
    private var lidPreference = false
    private var lidEngaged = false
    private var lidItem: NSMenuItem!
    private var lidStopPath = ""
    private var lastLidCheck = Date.distantPast
    private var checkingLid = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        lidPreference = UserDefaults.standard.bool(forKey: lidPreferenceKey)
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let directory = support.appendingPathComponent("Caffeinator", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            lidStopPath = directory.appendingPathComponent("lid-stop").path
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.toolTip = "Caffeinate"
        }

        buildMenu()
        refreshUI()
        maybeDetect()

        let timer = Timer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
    }

    func applicationWillTerminate(_ notification: Notification) {
        disengageLidMode()
        waveTimer?.invalidate()
        waveTimer = nil
        generation += 1
        caffeinate?.terminate()
        caffeinate = nil
    }

    private func buildMenu() {
        let menu = NSMenu()

        headerView = CaffeinateHeaderView(frame: NSRect(x: 0, y: 0, width: 260, height: 90))
        let headerItem = NSMenuItem()
        headerItem.view = headerView
        menu.addItem(headerItem)
        menu.addItem(.separator())

        for (index, session) in sessions.enumerated() {
            let item = NSMenuItem(title: session.label, action: #selector(startSession(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
            durationItems.append(item)
        }

        menu.addItem(.separator())

        lidItem = NSMenuItem(title: "Keep awake with lid closed", action: #selector(toggleLidPreference(_:)), keyEquivalent: "")
        lidItem.target = self
        lidItem.state = lidPreference ? .on : .off
        lidItem.toolTip = "Needs admin. Reverts when the session ends."
        menu.addItem(lidItem)

        stopMenuItem = NSMenuItem(title: "Stop Caffeinate", action: #selector(stopSession), keyEquivalent: "")
        stopMenuItem.target = self
        menu.addItem(stopMenuItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Caffeinator", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    @objc private func startSession(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < sessions.count else { return }
        let session = sessions[sender.tag]

        stopEverything()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        var arguments = ["-di"]
        if let seconds = session.seconds {
            arguments += ["-t", String(Int(seconds))]
            endDate = Date().addingTimeInterval(seconds)
            activeSeconds = seconds
        }
        process.arguments = arguments

        generation += 1
        let token = generation
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.processExited(token: token)
            }
        }

        var started = false
        do {
            try process.run()
            caffeinate = process
            activeLabel = session.label
            started = true
        } catch {
            endDate = nil
            activeSeconds = nil
            activeLabel = nil
            NSSound.beep()
        }

        if started && lidPreference {
            engageLidMode(seconds: session.seconds)
        }

        refreshUI()
    }

    @objc private func stopSession() {
        stopEverything()
        refreshUI()
    }

    @objc private func toggleLidPreference(_ sender: NSMenuItem) {
        lidPreference.toggle()
        UserDefaults.standard.set(lidPreference, forKey: lidPreferenceKey)
        sender.state = lidPreference ? .on : .off

        if lidPreference {
            if activeLabel != nil {
                let remaining = endDate.map { max(0, $0.timeIntervalSinceNow) }
                engageLidMode(seconds: remaining)
            }
        } else {
            disengageLidMode()
        }
        refreshUI()
    }

    private func engageLidMode(seconds: TimeInterval?) {
        if Self.isSleepDisabled() {
            lidEngaged = false
            return
        }
        if let seconds = seconds, seconds < 5 {
            return
        }

        try? FileManager.default.removeItem(atPath: lidStopPath)

        let scriptPath = Bundle.main.path(forResource: "lid", ofType: "sh") ?? ""
        guard !scriptPath.isEmpty, !lidStopPath.isEmpty else { return }

        let endEpoch = seconds.map { Int(Date().timeIntervalSince1970 + $0) } ?? 0
        let pid = ProcessInfo.processInfo.processIdentifier
        let command = "nohup /bin/sh \(Self.shellQuote(scriptPath)) \(pid) \(endEpoch) "
            + "\(Self.shellQuote(lidStopPath)) >/dev/null 2>&1 & echo started"
        let source = "do shell script \"\(Self.appleScriptEscape(command))\" with administrator privileges"

        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)

        if error != nil {
            lidEngaged = false
            NSSound.beep()
            return
        }

        lidEngaged = true

        DispatchQueue.global(qos: .utility).async {
            let enabled = Self.isSleepDisabled()
            DispatchQueue.main.async {
                self.lidEngaged = enabled
                self.refreshUI()
            }
        }
    }

    private func disengageLidMode() {
        guard lidEngaged else { return }
        if !lidStopPath.isEmpty {
            FileManager.default.createFile(atPath: lidStopPath, contents: Data())
        }
        lidEngaged = false
    }

    private func reconcileLidState() {
        guard lidEngaged, !checkingLid else { return }
        guard Date().timeIntervalSince(lastLidCheck) >= 3 else { return }
        checkingLid = true
        lastLidCheck = Date()

        DispatchQueue.global(qos: .utility).async {
            let enabled = Self.isSleepDisabled()
            DispatchQueue.main.async {
                self.checkingLid = false
                if !enabled && self.lidEngaged {
                    self.lidEngaged = false
                    self.refreshUI()
                }
            }
        }
    }

    private func stopEverything() {
        disengageLidMode()
        generation += 1
        caffeinate?.terminate()
        caffeinate = nil
        endDate = nil
        activeSeconds = nil
        activeLabel = nil

        for pid in Self.caffeinatePIDs() {
            kill(pid, SIGTERM)
        }

        externalPID = nil
        externalEnd = nil
        externalTotal = nil
        lastDetection = .distantPast
    }

    private func processExited(token: Int) {
        guard token == generation else { return }
        caffeinate = nil
        let expiredNaturally = endDate != nil
        endDate = nil
        activeSeconds = nil
        activeLabel = nil
        refreshUI()
        if expiredNaturally {
            NSSound(named: "Glass")?.play()
        }
    }

    @objc private func tick() {
        if let end = endDate, end.timeIntervalSinceNow <= 0 {
            stopSession()
            return
        }
        if caffeinate == nil {
            maybeDetect()
        }
        reconcileLidState()
        refreshUI()
    }

    @objc private func waveTick() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return
        }
        phase += 0.095
        if phase > .pi * 400 {
            phase -= .pi * 400
        }
        let snapshot = currentSnapshot()
        guard snapshot.active else { return }
        headerView.phase = phase
    }

    private func updateWaveTimer(isActive: Bool) {
        if isActive {
            if waveTimer == nil {
                let timer = Timer(timeInterval: 1.0 / 30.0, target: self, selector: #selector(waveTick),
                                  userInfo: nil, repeats: true)
                RunLoop.main.add(timer, forMode: .common)
                waveTimer = timer
            }
        } else if waveTimer != nil {
            waveTimer?.invalidate()
            waveTimer = nil
            phase = 0
        }
    }

    private func maybeDetect() {
        guard caffeinate == nil, !detecting else { return }
        guard Date().timeIntervalSince(lastDetection) >= 2 else { return }
        detecting = true
        lastDetection = Date()

        DispatchQueue.global(qos: .utility).async {
            let result = Self.detectExternal()
            DispatchQueue.main.async {
                self.detecting = false
                self.applyDetection(result)
                self.refreshUI()
            }
        }
    }

    private func applyDetection(_ detection: Detection?) {
        guard caffeinate == nil else { return }

        if let detection = detection {
            externalPID = detection.pid
            externalEnd = detection.remaining.map { Date().addingTimeInterval($0) }
            externalTotal = detection.total
        } else {
            externalPID = nil
            externalEnd = nil
            externalTotal = nil
        }
    }

    private func currentSnapshot() -> LiquidSnapshot {
        let lidSuffix = lidEngaged ? " · lid closed" : ""

        if let label = activeLabel {
            if let end = endDate, let total = activeSeconds, total > 0 {
                let remaining = max(0, end.timeIntervalSinceNow)
                let fraction = CGFloat(min(1, max(0, remaining / total)))
                let text = LiquidRenderer.format(remaining)
                return LiquidSnapshot(active: true, fraction: fraction, warm: remaining <= 60,
                                      title: "Caffeinate\(lidSuffix)", big: text,
                                      sub: "\(label) remaining", remaining: text)
            }
            return LiquidSnapshot(active: true, fraction: 1, warm: false,
                                  title: "Caffeinate\(lidSuffix)", big: "∞",
                                  sub: "Running indefinitely", remaining: nil)
        }

        if let end = externalEnd {
            let remaining = max(0, end.timeIntervalSinceNow)
            let fraction: CGFloat
            if let total = externalTotal, total > 0 {
                fraction = CGFloat(min(1, max(0, remaining / total)))
            } else {
                fraction = 1
            }
            let text = LiquidRenderer.format(remaining)
            return LiquidSnapshot(active: true, fraction: fraction, warm: remaining <= 60,
                                  title: "External session", big: text,
                                  sub: "Time remaining", remaining: text)
        }

        if externalPID != nil {
            return LiquidSnapshot(active: true, fraction: 1, warm: false,
                                  title: "External session", big: "∞",
                                  sub: "Running indefinitely", remaining: nil)
        }

        return LiquidSnapshot(active: false, fraction: 0, warm: false,
                              title: "Caffeinate", big: "Off",
                              sub: "Choose a duration below", remaining: nil)
    }

    private func refreshUI() {
        let snapshot = currentSnapshot()
        updateWaveTimer(isActive: snapshot.active)

        headerView.snapshot = snapshot
        headerView.phase = phase

        stopMenuItem.isEnabled = snapshot.active

        for (index, item) in durationItems.enumerated() {
            item.state = (activeLabel != nil && sessions[index].label == activeLabel) ? .on : .off
        }

        applyIcon(snapshot)
    }

    private func applyIcon(_ snapshot: LiquidSnapshot) {
        guard let button = statusItem.button else { return }
        button.image = LiquidRenderer.icon(snapshot: snapshot, phase: phase)

        let title = snapshot.remaining.map { " " + $0 } ?? (snapshot.active ? " ∞" : "")
        if button.title != title {
            button.title = title
        }

        let tooltip: String
        if snapshot.active {
            let lid = lidEngaged ? " · lid closed" : ""
            if let remaining = snapshot.remaining {
                tooltip = "Caffeinate · \(remaining) remaining\(lid)"
            } else {
                tooltip = "Caffeinate · running indefinitely\(lid)"
            }
        } else {
            tooltip = "Caffeinate"
        }
        if button.toolTip != tooltip {
            button.toolTip = tooltip
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private static func caffeinatePIDs() -> [pid_t] {
        guard let output = run("/usr/bin/pgrep", ["-x", "caffeinate"]) else { return [] }
        return output
            .split(whereSeparator: { $0 == "\n" })
            .compactMap { pid_t($0) }
    }

    private static func detectExternal() -> Detection? {
        let pids = caffeinatePIDs()
        guard !pids.isEmpty else { return nil }

        guard let output = run("/usr/bin/pmset", ["-g", "assertions"]) else {
            return Detection(pid: pids[0], remaining: nil, total: nil)
        }

        let lines = output.components(separatedBy: "\n")
        var candidates: [(pid: pid_t, remaining: TimeInterval?, total: TimeInterval?)] = []

        for pid in pids {
            var inBlock = false
            var found = false
            var remaining: TimeInterval?
            var total: TimeInterval?

            for line in lines {
                if line.contains("pid \(pid)(caffeinate)") {
                    inBlock = true
                    found = true
                    continue
                }
                guard inBlock else { continue }
                guard line.hasPrefix("\t") else {
                    inBlock = false
                    continue
                }
                if let range = line.range(of: "Timeout will fire in ") {
                    let digits = line[range.upperBound...].prefix { $0.isNumber }
                    if let seconds = TimeInterval(digits) {
                        remaining = seconds
                    }
                }
                if let range = line.range(of: "asserting for ") {
                    let digits = line[range.upperBound...].prefix { $0.isNumber }
                    if let seconds = TimeInterval(digits), seconds > 0 {
                        total = seconds
                    }
                }
            }

            if found {
                candidates.append((pid, remaining, total))
            }
        }

        guard !candidates.isEmpty else { return nil }

        if let indefinite = candidates.first(where: { $0.remaining == nil }) {
            return Detection(pid: indefinite.pid, remaining: nil, total: nil)
        }

        let longest = candidates.max { ($0.remaining ?? 0) < ($1.remaining ?? 0) }
        return longest.map { Detection(pid: $0.pid, remaining: $0.remaining, total: $0.total) }
    }

    private static func isSleepDisabled() -> Bool {
        guard let output = run("/usr/bin/pmset", ["-g"]) else { return false }
        for line in output.components(separatedBy: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.first == "SleepDisabled" {
                return parts.last == "1"
            }
        }
        return false
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
