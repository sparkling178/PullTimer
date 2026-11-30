// PullTimer — a pull-cord timer for the macOS menu bar.
//
// Copyright (c) 2026 sparkling178
// Released under the MIT License — see the LICENSE file in this repository.
//
//  • Press the menu bar dot and drag straight down. A springy cord follows the
//    pointer and a tooltip counts up live ("in 18 min / at 9:59").
//    The farther you pull, the longer the timer.
//  • Let go: the cord bounces back ("Tink") and a popover asks for a name.
//  • Save: a small firework and chime; the dot becomes a live countdown pill.
//    A copy can go to Apple Reminders.
//  • Click (or right-click) the menu bar item for running timers, Settings and updates.
//
// Build: see build.sh (needs Apple's Command Line Tools, macOS 13+).

import AppKit
import EventKit
import QuartzCore
import ServiceManagement
import Sparkle

// MARK: - App info

enum AppInfo {
    static let repoURL = URL(string: "https://github.com/sparkling178/PullTimer")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Updates are only switched on when the build carries a real Sparkle public key and feed.
    /// (Local test builds without one simply have no updater, instead of an error alert.)
    static var updatesConfigured: Bool {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String else { return false }
        return key.count >= 40 && !key.hasPrefix("REPLACE") && feed.hasPrefix("https://")
    }
}

// MARK: - Theme and preferences

struct ThemePreset {
    let name: String
    let color: NSColor
}

enum Theme {
    static let defaultColor = NSColor(srgbRed: 0.553, green: 0.380, blue: 0.965, alpha: 1)

    static let presets: [ThemePreset] = [
        ThemePreset(name: "Purple",   color: defaultColor),
        ThemePreset(name: "Blue",     color: NSColor(srgbRed: 0.20, green: 0.48, blue: 0.98, alpha: 1)),
        ThemePreset(name: "Teal",     color: NSColor(srgbRed: 0.08, green: 0.62, blue: 0.64, alpha: 1)),
        ThemePreset(name: "Green",    color: NSColor(srgbRed: 0.19, green: 0.66, blue: 0.33, alpha: 1)),
        ThemePreset(name: "Orange",   color: NSColor(srgbRed: 0.96, green: 0.52, blue: 0.12, alpha: 1)),
        ThemePreset(name: "Pink",     color: NSColor(srgbRed: 0.93, green: 0.29, blue: 0.56, alpha: 1)),
        ThemePreset(name: "Graphite", color: NSColor(srgbRed: 0.36, green: 0.36, blue: 0.40, alpha: 1)),
    ]

    private static let key = "PullTimer.themeColor"
    private static var cached: NSColor?

    /// The accent used for the menu bar dot, countdown pill, cord, knob, sparks and buttons.
    static var color: NSColor {
        get {
            if let c = cached { return c }
            var c = defaultColor
            if let rgb = UserDefaults.standard.array(forKey: key) as? [Double], rgb.count == 3 {
                c = NSColor(srgbRed: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: 1)
            }
            cached = c
            return c
        }
        set {
            let c = newValue.usingColorSpace(.sRGB) ?? defaultColor
            let rgb = [Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)]
            UserDefaults.standard.set(rgb, forKey: key)
            cached = NSColor(srgbRed: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: 1)
        }
    }

    static func matches(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return false }
        return abs(x.redComponent - y.redComponent) < 0.01
            && abs(x.greenComponent - y.greenComponent) < 0.01
            && abs(x.blueComponent - y.blueComponent) < 0.01
    }
}

enum Prefs {
    private static let saveKey = "PullTimer.saveToReminders"
    private static let alertKey = "PullTimer.alertViaReminders"
    private static let soundKey = "PullTimer.soundEffects"
    private static let fireworkKey = "PullTimer.firework"

    static func register() {
        UserDefaults.standard.register(defaults: [saveKey: true, alertKey: false, soundKey: true, fireworkKey: true])
    }

    /// Save a copy of each timer to Apple Reminders.
    static var saveToReminders: Bool {
        get { UserDefaults.standard.bool(forKey: saveKey) }
        set { UserDefaults.standard.set(newValue, forKey: saveKey) }
    }

    /// true  → the Reminders alert is the one alert (Mac + iPhone); PullTimer stays quiet.
    /// false → PullTimer's own alert is the one alert (Mac only); the reminder has no alert.
    static var alertViaReminders: Bool {
        get { UserDefaults.standard.bool(forKey: alertKey) }
        set { UserDefaults.standard.set(newValue, forKey: alertKey) }
    }

    /// "Tink" on release and a chime when a timer is set. (The time's-up alert sound is separate.)
    static var soundEffects: Bool {
        get { UserDefaults.standard.bool(forKey: soundKey) }
        set { UserDefaults.standard.set(newValue, forKey: soundKey) }
    }

    /// Firework from the menu bar when a timer is set.
    static var firework: Bool {
        get { UserDefaults.standard.bool(forKey: fireworkKey) }
        set { UserDefaults.standard.set(newValue, forKey: fireworkKey) }
    }

    /// System Settings → Accessibility → Display → Reduce motion.
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

enum Sounds {
    static func effect(_ name: String) {
        guard Prefs.soundEffects else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }
    static func alert() {
        NSSound(named: NSSound.Name("Hero"))?.play()
    }
}

enum Style {
    static let tooltipFill = NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 0.96)
    static let cordWidth: CGFloat  = 2
    static let knobRadius: CGFloat = 5.5
    static let clickSlop: CGFloat  = 4     // movement (pt) before a press counts as a drag
}

// MARK: - Menu bar images

enum Icons {
    static let dotDiameter: CGFloat = 11
    static let pillHeight: CGFloat = 18

    /// Idle: solid dot in the theme colour. `badge` = small white centre (an update is waiting).
    static func dot(color: NSColor, badge: Bool = false) -> NSImage {
        let size: CGFloat = 18
        let d = dotDiameter
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: (size - d) / 2, y: (size - d) / 2, width: d, height: d)).fill()
            if badge {
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: size / 2 - 2, y: size / 2 - 2, width: 4, height: 4)).fill()
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    /// Running: countdown in translucent white on a solid pill of the theme colour.
    static func pill(text: String, color: NSColor, badge: Bool = false) -> NSImage {
        let str = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ])
        let ts = str.size()
        let h = pillHeight, padX: CGFloat = 7
        let badgeSpace: CGFloat = badge ? 7 : 0
        let w = ceil(ts.width) + padX * 2 + badgeSpace
        let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
            str.draw(at: NSPoint(x: padX, y: (h - ts.height) / 2))
            if badge {
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: w - padX - 4, y: h / 2 - 2, width: 4, height: 4)).fill()
            }
            return true
        }
        img.isTemplate = false
        return img
    }
}

// MARK: - Time text and drag mapping

enum TimeText {
    /// "9:46" on a 12-hour system, "21:46" on a 24-hour system.
    static let clock: DateFormatter = {
        let f = DateFormatter()
        let hourStyle = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "h a"
        f.dateFormat = hourStyle.contains("a") ? "h:mm" : "HH:mm"
        return f
    }()

    /// Vertical drag distance (pt below the icon) → minutes.
    /// First hour: 1 min per 5 pt (≈300 pt for 60 min). Beyond that: +5 min per 8 pt, capped at 12 h.
    static func minutes(forDrag distance: CGFloat) -> Int {
        let x = distance - 8                       // small dead zone right under the icon
        guard x > 0 else { return 0 }
        if x <= 295 { return Int(x / 5) + 1 }      // 1 … 60
        let extraSteps = Int((x - 295) / 8) + 1
        return min(60 + extraSteps * 5, 12 * 60)
    }

    static func relative(_ minutes: Int) -> String {
        if minutes < 60 { return "in \(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "in \(h) h" : "in \(h) h \(m) min"
    }

    static func at(_ date: Date) -> String { "at " + clock.string(from: date) }

    /// "29:41" under an hour, "1:05:12" from an hour up.
    static func countdown(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

// MARK: - Timer model and store

struct TimerItem: Codable {
    let id: UUID
    var title: String
    var fireDate: Date
    var reminderID: String?
    var remindersAlerts: Bool?     // the saved reminder carries the alert (Reminders alert mode)
}

final class TimerStore: NSObject {
    private(set) var items: [TimerItem] = []
    private var timers: [UUID: Timer] = [:]
    private let defaultsKey = "PullTimer.items"

    var onChange: (() -> Void)?
    var onFire: ((TimerItem) -> Void)?

    override init() {
        super.init()
        load()
    }

    var next: TimerItem? { items.min(by: { $0.fireDate < $1.fireDate }) }

    func add(_ item: TimerItem) {
        items.append(item)
        schedule(item)
        persist()
        onChange?()
    }

    @discardableResult
    func remove(id: UUID) -> TimerItem? {
        timers[id]?.invalidate()
        timers[id] = nil
        guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = items.remove(at: i)
        persist()
        onChange?()
        return removed
    }

    @discardableResult
    func attachReminder(_ reminderID: String, to id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
        items[i].reminderID = reminderID
        persist()
        return true
    }

    /// Fire anything that came due while the Mac was asleep.
    func sweep() {
        let now = Date()
        for item in items where item.fireDate <= now {
            if let fired = remove(id: item.id) { onFire?(fired) }
        }
    }

    private func schedule(_ item: TimerItem) {
        let t = Timer(fireAt: item.fireDate, interval: 0, target: self,
                      selector: #selector(timerDidFire(_:)),
                      userInfo: item.id.uuidString, repeats: false)
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timers[item.id] = t
    }

    @objc private func timerDidFire(_ t: Timer) {
        guard let s = t.userInfo as? String, let id = UUID(uuidString: s),
              let fired = remove(id: id) else { return }
        onFire?(fired)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode([TimerItem].self, from: data) else { return }
        let now = Date()
        items = saved.filter { $0.fireDate > now }      // drop timers that expired while the app was closed
        items.forEach(schedule)
        persist()
    }
}

// MARK: - Apple Reminders bridge

final class RemindersBridge {
    private let store = EKEventStore()

    private func ensureAccess(_ done: @escaping (Bool) -> Void) {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14.0, *) {
            if status == .fullAccess { done(true); return }
        } else {
            if status == .authorized { done(true); return }
        }
        if status == .denied || status == .restricted { done(false); return }

        if #available(macOS 14.0, *) {
            store.requestFullAccessToReminders { granted, _ in
                DispatchQueue.main.async { done(granted) }
            }
        } else {
            store.requestAccess(to: .reminder) { granted, _ in
                DispatchQueue.main.async { done(granted) }
            }
        }
    }

    /// Saves a reminder due at `due`. With `alert`, the reminder also alerts at that time
    /// (on every device signed in to the same iCloud account). Returns its identifier, or nil.
    func add(title: String, due: Date, alert: Bool, completion: @escaping (String?) -> Void) {
        ensureAccess { [weak self] ok in
            guard ok, let self, let calendar = self.store.defaultCalendarForNewReminders() else {
                completion(nil); return
            }
            let reminder = EKReminder(eventStore: self.store)
            reminder.title = title
            reminder.calendar = calendar
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: due)
            if alert { reminder.addAlarm(EKAlarm(absoluteDate: due)) }
            do {
                try self.store.save(reminder, commit: true)
                completion(reminder.calendarItemIdentifier)
            } catch {
                NSLog("PullTimer: could not save reminder: \(error)")
                completion(nil)
            }
        }
    }

    /// Removes a reminder this app created (used when a timer is cancelled).
    func remove(identifier: String) {
        ensureAccess { [weak self] ok in
            guard ok, let self,
                  let reminder = self.store.calendarItem(withIdentifier: identifier) as? EKReminder else { return }
            do { try self.store.remove(reminder, commit: true) }
            catch { NSLog("PullTimer: could not remove reminder: \(error)") }
        }
    }
}

// MARK: - Drag overlay

/// Draws the cord, the knob and the live tooltip on a full-screen transparent overlay.
final class CordView: NSView {
    var anchor: NSPoint = .zero
    var knob: NSPoint = .zero
    var label: (String, String)?
    /// Sideways bend of the cord's midpoint while dragging (rope trailing the knob).
    var bend: CGFloat = 0
    /// Travelling wave along the cord during the spring-back.
    var rippleAmplitude: CGFloat = 0
    var ripplePhase: CGFloat = 0

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let accent = Theme.color
        let cord = NSBezierPath()
        cord.lineWidth = Style.cordWidth
        cord.lineCapStyle = .round
        cord.lineJoinStyle = .round

        let dx = knob.x - anchor.x, dy = knob.y - anchor.y
        let length = max(hypot(dx, dy), 0.001)
        let nx = -dy / length, ny = dx / length          // unit normal to the cord

        if rippleAmplitude > 0.05 {
            let amp = rippleAmplitude * min(1, length / 40)
            let segments = 28
            cord.move(to: anchor)
            for i in 1...segments {
                let s = CGFloat(i) / CGFloat(segments)
                let offset = amp * sin(.pi * s) * sin(ripplePhase - 3 * .pi * s)
                cord.line(to: NSPoint(x: anchor.x + dx * s + nx * offset,
                                      y: anchor.y + dy * s + ny * offset))
            }
        } else {
            let control = NSPoint(x: anchor.x + dx / 2 + bend, y: anchor.y + dy / 2)
            cord.move(to: anchor)
            cord.curve(to: knob, controlPoint1: control, controlPoint2: control)
        }
        accent.setStroke()
        cord.stroke()

        let r = Style.knobRadius
        let knobPath = NSBezierPath(ovalIn: NSRect(x: knob.x - r, y: knob.y - r, width: r * 2, height: r * 2))
        accent.setFill()
        knobPath.fill()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        knobPath.lineWidth = 1.5
        knobPath.stroke()

        if let text = label { drawTooltip(top: text.0, bottom: text.1) }
    }

    private func drawTooltip(top: String, bottom: String) {
        let topText = NSAttributedString(string: top, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
        let bottomText = NSAttributedString(string: bottom, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.72),
        ])
        let padX: CGFloat = 9, padY: CGFloat = 6, gap: CGFloat = 1
        let s1 = topText.size(), s2 = bottomText.size()
        let w = ceil(max(s1.width, s2.width)) + padX * 2
        let h = ceil(s1.height + s2.height) + gap + padY * 2

        var x = knob.x + 16
        if x + w > bounds.maxX - 4 { x = knob.x - 16 - w }      // flip to the left near the screen edge
        var y = knob.y - h / 2
        y = min(max(y, bounds.minY + 4), bounds.maxY - h - 4)

        let box = NSRect(x: x, y: y, width: w, height: h)
        Style.tooltipFill.setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()

        bottomText.draw(at: NSPoint(x: x + padX, y: y + padY))
        topText.draw(at: NSPoint(x: x + padX, y: y + padY + s2.height + gap))
    }
}

/// Click-through, borderless, transparent panel above everything (including the menu bar).
class OverlayWindow: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setFrame(frame, display: false)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Firework

/// A short burst of sparks from a point (the menu bar item), drawn in its own click-through window.
final class FireworkWindow: OverlayWindow {
    private let emitter = CAEmitterLayer()
    var onFinish: (() -> Void)?

    private static let spark: CGImage? = {
        let size = 16
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: space,
                                        colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                                                 CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                                        locations: [0, 1]) else { return nil }
        let c = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c,
                               endRadius: CGFloat(size) / 2, options: [])
        return ctx.makeImage()
    }()

    init(center: NSPoint, color: NSColor) {
        let size = NSSize(width: 340, height: 300)
        let frame = NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                           width: size.width, height: size.height)
        super.init(frame: frame)

        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        contentView = view

        emitter.frame = view.bounds
        emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height / 2)
        emitter.emitterShape = .point
        emitter.renderMode = .additive
        emitter.birthRate = 0
        emitter.emitterCells = [
            Self.cell(color: color, rate: 520, scale: 0.42, speed: 175),
            Self.cell(color: .white, rate: 180, scale: 0.30, speed: 140),
        ]
        view.layer?.addSublayer(emitter)
    }

    private static func cell(color: NSColor, rate: Float, scale: CGFloat, speed: CGFloat) -> CAEmitterCell {
        let c = CAEmitterCell()
        c.contents = spark
        c.birthRate = rate
        c.lifetime = 0.85
        c.lifetimeRange = 0.25
        c.velocity = speed
        c.velocityRange = speed * 0.45
        c.emissionRange = .pi * 2
        c.yAcceleration = -320            // gravity (layer y axis points up)
        c.scale = scale
        c.scaleRange = scale * 0.4
        c.scaleSpeed = -scale * 0.5
        c.alphaSpeed = -1.15
        c.color = color.cgColor
        return c
    }

    func fire() {
        orderFrontRegardless()
        emitter.beginTime = CACurrentMediaTime()
        emitter.birthRate = 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in
            self?.emitter.birthRate = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.orderOut(nil)
            self?.onFinish?()
        }
    }
}

// MARK: - Popover: name the timer

final class ComposerViewController: NSViewController, NSTextFieldDelegate {
    let minutes: Int
    var onSave: ((String) -> Void)?
    var onCancel: (() -> Void)?

    let field = NSTextField()
    private let relLabel = NSTextField(labelWithString: "")
    private let atLabel = NSTextField(labelWithString: "")
    private var refreshTimer: Timer?

    init(minutes: Int) {
        self.minutes = minutes
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        relLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        atLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        atLabel.textColor = .secondaryLabelColor

        field.placeholderString = "Reminder name"
        field.font = .systemFont(ofSize: 13)
        field.bezelStyle = .roundedBezel
        field.delegate = self

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelTapped))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: "Save", target: self, action: #selector(saveTapped))
        save.keyEquivalent = "\r"
        save.bezelColor = Theme.color

        let times = NSStackView(views: [relLabel, atLabel])
        times.orientation = .vertical
        times.alignment = .leading
        times.spacing = 1

        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, cancel, save])
        buttons.orientation = .horizontal
        buttons.distribution = .fill
        buttons.spacing = 8

        let stack = NSStackView(views: [times, field, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: 264),
            field.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            buttons.widthAnchor.constraint(equalTo: field.widthAnchor),
        ])
        view = root
        updateTimes()
        preferredContentSize = root.fittingSize
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(field)
        refreshTimer?.invalidate()
        let t = Timer(timeInterval: 5, target: self, selector: #selector(updateTimes),
                      userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    /// The end time keeps moving while the popover is open; the timer starts when you press Save.
    @objc private func updateTimes() {
        relLabel.stringValue = TimeText.relative(minutes)
        atLabel.stringValue = TimeText.at(Date().addingTimeInterval(TimeInterval(minutes * 60)))
    }

    @objc private func saveTapped() { onSave?(field.stringValue) }
    @objc private func cancelTapped() { onCancel?() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) { saveTapped(); return true }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { cancelTapped(); return true }
        return false
    }
}

// MARK: - Popover: time's up

final class AlertViewController: NSViewController {
    let item: TimerItem
    var onDismiss: (() -> Void)?

    init(item: TimerItem) {
        self.item = item
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let titleLabel = NSTextField(labelWithString: item.title)
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        let sub = NSTextField(labelWithString: "Time's up · " + TimeText.clock.string(from: item.fireDate))
        sub.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        sub.textColor = .secondaryLabelColor

        let dismiss = NSButton(title: "Dismiss", target: self, action: #selector(dismissTapped))
        dismiss.keyEquivalent = "\r"
        dismiss.bezelColor = Theme.color

        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, dismiss])
        buttons.orientation = .horizontal
        buttons.distribution = .fill

        let stack = NSStackView(views: [titleLabel, sub, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(12, after: sub)
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: 264),
            titleLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -32),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
        ])
        view = root
        preferredContentSize = root.fittingSize
    }

    @objc private func dismissTapped() { onDismiss?() }
}

// MARK: - Settings window

/// Round colour swatch used in Settings.
final class SwatchButton: NSButton {
    let swatchColor: NSColor
    var isChosen = false { didSet { needsDisplay = true } }

    init(preset: ThemePreset, target: AnyObject, action: Selector) {
        swatchColor = preset.color
        super.init(frame: NSRect(x: 0, y: 0, width: 26, height: 26))
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        toolTip = preset.name
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 26),
            heightAnchor.constraint(equalToConstant: 26),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        swatchColor.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4)).fill()
        if isChosen {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 1.5
            NSColor.labelColor.setStroke()
            ring.stroke()
        }
    }
}

final class SettingsWindowController: NSWindowController {
    var onChange: (() -> Void)?
    var updater: SPUUpdater?
    var onCheckForUpdates: (() -> Void)?

    private var swatches: [SwatchButton] = []
    private let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 26))
    private let preview = NSImageView()
    private let previewDot = NSImageView()
    private let soundBox = NSButton(checkboxWithTitle: "Sound effects (tink on release, chime when a timer is set)", target: nil, action: nil)
    private let fireworkBox = NSButton(checkboxWithTitle: "Firework when a timer is set", target: nil, action: nil)
    private let saveBox = NSButton(checkboxWithTitle: "Save a copy of each timer to Reminders", target: nil, action: nil)
    private let pullTimerAlert = NSButton(radioButtonWithTitle: "PullTimer alert — Mac only", target: nil, action: nil)
    private let remindersAlert = NSButton(radioButtonWithTitle: "Reminders alert — Mac and iPhone", target: nil, action: nil)
    private let autoUpdateBox = NSButton(checkboxWithTitle: "Check for updates automatically", target: nil, action: nil)
    private let checkNowButton = NSButton(title: "Check Now", target: nil, action: nil)
    private let loginBox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private var builtUI = false

    static func make() -> SettingsWindowController {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 480),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "PullTimer Settings"
        window.isReleasedWhenClosed = false
        return SettingsWindowController(window: window)
    }

    func present() {
        if !builtUI { buildUI(); builtUI = true; window?.center() }
        sync()
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func header(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 13, weight: .semibold)
        return l
    }

    private func note(_ text: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = .systemFont(ofSize: 11)
        l.textColor = .secondaryLabelColor
        l.translatesAutoresizingMaskIntoConstraints = false
        l.widthAnchor.constraint(equalToConstant: 360).isActive = true
        return l
    }

    private func buildUI() {
        guard let window else { return }

        // Colour
        swatches = Theme.presets.map { SwatchButton(preset: $0, target: self, action: #selector(swatchTapped(_:))) }
        well.target = self
        well.action = #selector(wellChanged(_:))
        well.toolTip = "Custom colour"
        well.translatesAutoresizingMaskIntoConstraints = false
        well.widthAnchor.constraint(equalToConstant: 44).isActive = true
        well.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let swatchRow = NSStackView(views: swatches + [well])
        swatchRow.orientation = .horizontal
        swatchRow.spacing = 4

        let previewLabel = NSTextField(labelWithString: "Menu bar:")
        previewLabel.font = .systemFont(ofSize: 12)
        previewLabel.textColor = .secondaryLabelColor
        preview.imageScaling = .scaleNone
        previewDot.imageScaling = .scaleNone
        let previewRow = NSStackView(views: [previewLabel, previewDot, preview])
        previewRow.orientation = .horizontal
        previewRow.spacing = 10

        // Effects
        soundBox.target = self
        soundBox.action = #selector(effectsToggled(_:))
        fireworkBox.target = self
        fireworkBox.action = #selector(effectsToggled(_:))
        let motionNote = note("The firework and bounce are toned down automatically when Reduce Motion is on "
            + "(System Settings → Accessibility → Display).")

        // Reminders and alert
        saveBox.target = self
        saveBox.action = #selector(saveToggled(_:))
        pullTimerAlert.target = self
        pullTimerAlert.action = #selector(alertChanged(_:))
        remindersAlert.target = self
        remindersAlert.action = #selector(alertChanged(_:))
        let radios = NSStackView(views: [pullTimerAlert, remindersAlert])   // same superview + action = one radio group
        radios.orientation = .vertical
        radios.alignment = .leading
        radios.spacing = 4
        let alertNote = note("Either way you get one alert on the Mac. The iPhone can only be alerted "
            + "through Reminders, so choose the Reminders alert if you want it on your phone too.")

        // Updates
        autoUpdateBox.target = self
        autoUpdateBox.action = #selector(autoUpdateToggled(_:))
        checkNowButton.target = self
        checkNowButton.action = #selector(checkNowTapped)
        let updateRow = NSStackView(views: [autoUpdateBox, checkNowButton])
        updateRow.orientation = .horizontal
        updateRow.spacing = 12
        let updateNote = note(AppInfo.updatesConfigured
            ? "PullTimer \(AppInfo.version). New versions are offered in the menu and installed only when you agree."
            : "PullTimer \(AppInfo.version). Updates are off in this build (local build without an update key).")

        // General
        loginBox.target = self
        loginBox.action = #selector(loginToggled(_:))

        let stack = NSStackView(views: [
            header("Theme colour"), swatchRow, previewRow,
            header("Effects"), soundBox, fireworkBox, motionNote,
            header("Reminders"), saveBox,
            header("When time is up"), radios, alertNote,
            header("Updates"), updateRow, updateNote,
            header("General"), loginBox,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(20, after: previewRow)
        stack.setCustomSpacing(20, after: motionNote)
        stack.setCustomSpacing(20, after: saveBox)
        stack.setCustomSpacing(20, after: alertNote)
        stack.setCustomSpacing(20, after: updateNote)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 22, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: 420),
        ])
        window.contentView = root
        root.layoutSubtreeIfNeeded()
        window.setContentSize(root.fittingSize)
    }

    private func sync() {
        let c = Theme.color
        well.color = c
        swatches.forEach { $0.isChosen = Theme.matches($0.swatchColor, c) }
        previewDot.image = Icons.dot(color: c)
        preview.image = Icons.pill(text: "29:41", color: c)

        soundBox.state = Prefs.soundEffects ? .on : .off
        fireworkBox.state = Prefs.firework ? .on : .off

        saveBox.state = Prefs.saveToReminders ? .on : .off
        let viaReminders = Prefs.saveToReminders && Prefs.alertViaReminders
        pullTimerAlert.state = viaReminders ? .off : .on
        remindersAlert.state = viaReminders ? .on : .off
        remindersAlert.isEnabled = Prefs.saveToReminders

        autoUpdateBox.isEnabled = updater != nil
        checkNowButton.isEnabled = updater?.canCheckForUpdates ?? false
        autoUpdateBox.state = (updater?.automaticallyChecksForUpdates ?? false) ? .on : .off

        loginBox.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func swatchTapped(_ sender: SwatchButton) {
        Theme.color = sender.swatchColor
        sync()
        onChange?()
    }

    @objc private func wellChanged(_ sender: NSColorWell) {
        Theme.color = sender.color
        swatches.forEach { $0.isChosen = Theme.matches($0.swatchColor, Theme.color) }
        previewDot.image = Icons.dot(color: Theme.color)
        preview.image = Icons.pill(text: "29:41", color: Theme.color)
        onChange?()
    }

    @objc private func effectsToggled(_ sender: NSButton) {
        Prefs.soundEffects = soundBox.state == .on
        Prefs.firework = fireworkBox.state == .on
    }

    @objc private func saveToggled(_ sender: NSButton) {
        Prefs.saveToReminders = sender.state == .on
        sync()
    }

    @objc private func alertChanged(_ sender: NSButton) {
        Prefs.alertViaReminders = (sender === remindersAlert)
        sync()
    }

    @objc private func autoUpdateToggled(_ sender: NSButton) {
        updater?.automaticallyChecksForUpdates = sender.state == .on
        sync()
    }

    @objc private func checkNowTapped() { onCheckForUpdates?() }

    @objc private func loginToggled(_ sender: NSButton) {
        do {
            if sender.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("PullTimer: launch-at-login change failed: \(error)")
        }
        sync()
    }
}

// MARK: - Gentle update reminders (Sparkle)

/// Instead of popping an update window in the middle of your work, a scheduled check that finds
/// a new version marks the menu bar item and adds "Update available" to the menu.
final class UpdateReminder: NSObject, SPUStandardUserDriverDelegate {
    /// Called with the new version string when an update is waiting, or nil when it's been handled.
    var onPendingChange: ((String?) -> Void)?

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Let Sparkle show its window only when it would be in focus anyway (e.g. right after launch).
        return immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,
                                                   forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        if !handleShowingUpdate && !state.userInitiated {
            onPendingChange?(update.displayVersionString)
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        onPendingChange?(nil)
    }

    func standardUserDriverWillFinishUpdateSession() {
        onPendingChange?(nil)
    }
}

// MARK: - App controller

final class AppController: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let store = TimerStore()
    private let reminders = RemindersBridge()
    private let settings = SettingsWindowController.make()
    private let updateReminder = UpdateReminder()
    private var updaterController: SPUStandardUpdaterController?
    private var pendingUpdateVersion: String?

    private var popover: NSPopover?
    private var warnedAboutReminders = false
    private var fireworks: [FireworkWindow] = []

    // Countdown display: one redraw per displayed second, timed to land on the second.
    private var tickTimer: Timer?
    private var lastPillText: String?
    private var lastPillColor: NSColor?
    private var lastBadge = false

    // Drag state. The drag is followed by polling the pointer position and button state,
    // so it doesn't depend on how the menu bar routes drag events.
    private struct DragSession {
        let anchor: NSPoint              // screen coordinates
        let start: NSPoint
        let screen: NSScreen
        var dragging = false
        var minutes = 0
        var knob: NSPoint = .zero        // overlay coordinates (spring-smoothed)
        var velocity: CGVector = .zero
        var lastTime: TimeInterval = 0
    }
    private var session: DragSession?
    private var pollTimer: Timer?
    private var dragOverlay: OverlayWindow?
    private var dragView: CordView?
    private var overlayOrigin: NSPoint = .zero

    // Spring-back state. The animation owns its own overlay, separate from any new drag.
    private struct SnapState {
        let window: OverlayWindow
        let view: CordView
        var position: NSPoint
        var velocity: CGVector
        let target: NSPoint
        let startTime: TimeInterval
        var lastTime: TimeInterval
        let rippleStart: CGFloat
        let stiffness: CGFloat
        let damping: CGFloat
        let completion: () -> Void
    }
    private var snap: SnapState?
    private var snapTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        // Standard status-item press handling: fire on mouse DOWN so the drag can start at once.
        button.target = self
        button.action = #selector(statusButtonPressed(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])

        store.onChange = { [weak self] in
            self?.refreshIcon()
            self?.refreshTooltip()
        }
        store.onFire = { [weak self] item in self?.timerFired(item) }
        settings.onChange = { [weak self] in self?.refreshIcon() }
        refreshIcon()
        refreshTooltip()

        setUpUpdater()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func didWake() {
        store.sweep()
        refreshIcon()
    }

    // MARK: Updates (Sparkle)

    private func setUpUpdater() {
        guard AppInfo.updatesConfigured else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false,
                                                      updaterDelegate: nil,
                                                      userDriverDelegate: updateReminder)
        updateReminder.onPendingChange = { [weak self] version in
            self?.pendingUpdateVersion = version
            self?.refreshIcon()
        }
        controller.startUpdater()
        updaterController = controller
        settings.updater = controller.updater
        settings.onCheckForUpdates = { [weak self] in self?.checkForUpdates() }
    }

    @objc private func checkForUpdates() {
        activateApp()
        updaterController?.checkForUpdates(nil)
    }

    // MARK: Menu bar item: dot when idle, countdown pill when running

    private func refreshIcon() {
        guard let button = statusItem.button else { return }
        let color = Theme.color
        let badge = pendingUpdateVersion != nil

        if let next = store.next {
            let remaining = max(0, Int(ceil(next.fireDate.timeIntervalSinceNow)))
            let text = TimeText.countdown(remaining)
            let colorChanged = lastPillColor.map { !Theme.matches($0, color) } ?? true
            if text != lastPillText || colorChanged || badge != lastBadge {
                button.image = Icons.pill(text: text, color: color, badge: badge)
                lastPillText = text
                lastPillColor = color
                lastBadge = badge
            }
            scheduleTick(for: next)
        } else {
            tickTimer?.invalidate()
            tickTimer = nil
            lastPillText = nil
            lastPillColor = nil
            lastBadge = badge
            button.image = Icons.dot(color: color, badge: badge)
        }
    }

    private func refreshTooltip() {
        guard let button = statusItem.button else { return }
        if let next = store.next {
            let extra = store.items.count > 1 ? " (+\(store.items.count - 1) more)" : ""
            button.toolTip = "\(next.title) — \(TimeText.clock.string(from: next.fireDate))\(extra)"
        } else {
            button.toolTip = "Drag down to set a timer"
        }
    }

    /// Schedules the next redraw for the moment the displayed second changes.
    private func scheduleTick(for next: TimerItem) {
        tickTimer?.invalidate()
        let remaining = next.fireDate.timeIntervalSinceNow
        var delay = remaining - floor(remaining)
        if delay < 0.02 { delay += 1 }
        let t = Timer(timeInterval: delay + 0.005, target: self, selector: #selector(tick),
                      userInfo: nil, repeats: false)
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        tickTimer = t
    }

    @objc private func tick() { refreshIcon() }

    // MARK: Press handling

    @objc private func statusButtonPressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            scheduleMenu()
            return
        }
        beginTracking()
    }

    /// Opens the menu once the button's own mouse tracking has finished (default run-loop mode only).
    private func scheduleMenu() {
        perform(#selector(showMenuNow), with: nil, afterDelay: 0, inModes: [.default])
    }
    @objc private func showMenuNow() { showMenu() }

    // MARK: Drag tracking with rope physics

    private func beginTracking() {
        // Ignore a new press while the previous cord is still springing back (≈0.4 s).
        guard session == nil, snap == nil,
              let button = statusItem.button, let barWindow = button.window else { return }
        closePopover()

        let screen = barWindow.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let buttonRect = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
        // Cord starts at the bottom edge of the dot (idle) or of the countdown pill (running).
        let drop = store.items.isEmpty ? Icons.dotDiameter / 2 : Icons.pillHeight / 2
        let anchor = NSPoint(x: buttonRect.midX, y: buttonRect.midY - drop)
        let start = NSEvent.mouseLocation
        session = DragSession(anchor: anchor, start: start, screen: screen)

        pollTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 120.0, target: self, selector: #selector(pollDrag),
                      userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)      // keeps running while the button tracks the mouse
        pollTimer = t
    }

    @objc private func pollDrag() {
        guard var s = session else { stopPolling(); return }
        let mouse = NSEvent.mouseLocation
        let leftDown = (NSEvent.pressedMouseButtons & 1) != 0
        let now = ProcessInfo.processInfo.systemUptime

        if leftDown {
            if !s.dragging, hypot(mouse.x - s.start.x, mouse.y - s.start.y) > Style.clickSlop {
                s.dragging = true
                statusItem.button?.highlight(true)
                showDragOverlay(on: s.screen, anchor: s.anchor)
                s.knob = local(s.anchor)
                s.lastTime = now
            }
            if s.dragging, let view = dragView {
                // Minutes follow the real pointer, so the time is exact.
                let newMinutes = TimeText.minutes(forDrag: s.anchor.y - mouse.y)
                if newMinutes != s.minutes {
                    if newMinutes > 0 && newMinutes % 5 == 0 {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    }
                    s.minutes = newMinutes
                }

                // The knob chases the pointer on a slightly underdamped spring: it trails a little
                // and wobbles as it settles. The cord bends away from the direction of travel.
                var target = local(mouse)
                target.x = min(max(target.x, 2), view.bounds.maxX - 2)
                target.y = min(max(target.y, 2), view.bounds.maxY - 2)
                if Prefs.reduceMotion {
                    s.knob = target
                    s.velocity = .zero
                } else {
                    let dt = CGFloat(min(max(now - s.lastTime, 0), 1.0 / 30.0))
                    let k: CGFloat = 700, c: CGFloat = 40                 // ζ ≈ 0.75
                    let ax = k * (target.x - s.knob.x) - c * s.velocity.dx
                    let ay = k * (target.y - s.knob.y) - c * s.velocity.dy
                    s.velocity.dx += ax * dt
                    s.velocity.dy += ay * dt
                    s.knob.x += s.velocity.dx * dt
                    s.knob.y += s.velocity.dy * dt
                }
                s.lastTime = now

                view.knob = s.knob
                view.bend = Prefs.reduceMotion ? 0 : min(max(-s.velocity.dx * 0.035, -40), 40)
                if s.minutes > 0 {
                    let end = Date().addingTimeInterval(TimeInterval(s.minutes * 60))
                    view.label = (TimeText.relative(s.minutes), TimeText.at(end))
                } else {
                    view.label = nil
                }
                view.needsDisplay = true
            }
            session = s
            return
        }

        // Button released
        session = nil
        stopPolling()
        statusItem.button?.highlight(false)
        guard s.dragging, let window = dragOverlay, let view = dragView else {
            hideDragOverlay()
            scheduleMenu()                                   // plain click → timer list
            return
        }

        // Hand the overlay over to the spring-back animation.
        dragOverlay = nil
        dragView = nil
        let chosen = s.minutes
        if chosen > 0 { Sounds.effect("Tink") }
        startSnap(window: window, view: view, from: s.knob, velocity: s.velocity) { [weak self] in
            if chosen > 0 { self?.showComposer(minutes: chosen) }   // pulled back up to the icon → cancelled
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func local(_ p: NSPoint) -> NSPoint {
        NSPoint(x: p.x - overlayOrigin.x, y: p.y - overlayOrigin.y)
    }

    private func showDragOverlay(on screen: NSScreen, anchor: NSPoint) {
        let window = OverlayWindow(frame: screen.frame)
        overlayOrigin = screen.frame.origin
        let view = CordView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.anchor = local(anchor)
        view.knob = view.anchor
        window.contentView = view
        window.orderFrontRegardless()
        dragOverlay = window
        dragView = view
    }

    private func hideDragOverlay() {
        dragOverlay?.orderOut(nil)
        dragOverlay = nil
        dragView = nil
    }

    // MARK: Spring-back animation

    private func startSnap(window: OverlayWindow, view: CordView, from start: NSPoint, velocity: CGVector,
                           completion: @escaping () -> Void) {
        view.label = nil
        view.bend = 0
        let length = hypot(start.x - view.anchor.x, start.y - view.anchor.y)
        let calm = Prefs.reduceMotion
        let now = ProcessInfo.processInfo.systemUptime
        snap = SnapState(window: window, view: view, position: start, velocity: velocity,
                         target: view.anchor, startTime: now, lastTime: now,
                         rippleStart: calm ? 0 : min(14, length * 0.05),
                         stiffness: calm ? 400 : 320,
                         damping: calm ? 40 : 19.7,                  // ζ = 1.0 (calm) or ≈ 0.55 (bouncy)
                         completion: completion)
        snapTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 120.0, target: self, selector: #selector(snapTick),
                      userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        snapTimer = t
    }

    @objc private func snapTick() {
        guard var s = snap else { snapTimer?.invalidate(); snapTimer = nil; return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = CGFloat(min(max(now - s.lastTime, 0), 1.0 / 30.0))
        let elapsed = CGFloat(now - s.startTime)
        s.lastTime = now

        let ax = s.stiffness * (s.target.x - s.position.x) - s.damping * s.velocity.dx
        let ay = s.stiffness * (s.target.y - s.position.y) - s.damping * s.velocity.dy
        s.velocity.dx += ax * dt
        s.velocity.dy += ay * dt
        s.position.x += s.velocity.dx * dt
        s.position.y += s.velocity.dy * dt
        s.position.y = min(s.position.y, s.view.bounds.maxY - 2)    // overshoot stops at the top of the screen

        s.view.knob = s.position
        s.view.rippleAmplitude = s.rippleStart * exp(-7 * elapsed)
        s.view.ripplePhase = elapsed * 2 * .pi * 7
        s.view.needsDisplay = true

        let distance = hypot(s.position.x - s.target.x, s.position.y - s.target.y)
        let speed = hypot(s.velocity.dx, s.velocity.dy)
        if (distance < 0.6 && speed < 15) || elapsed > 0.9 {
            snapTimer?.invalidate()
            snapTimer = nil
            snap = nil
            s.window.orderOut(nil)
            s.completion()
        } else {
            snap = s
        }
    }

    // MARK: Firework

    private func launchFirework() {
        guard Prefs.firework, !Prefs.reduceMotion,
              let button = statusItem.button, let barWindow = button.window else { return }
        let rect = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let fw = FireworkWindow(center: NSPoint(x: rect.midX, y: rect.midY), color: Theme.color)
        fw.onFinish = { [weak self, weak fw] in
            self?.fireworks.removeAll { $0 === fw }
        }
        fireworks.append(fw)
        fw.fire()
    }

    // MARK: Popovers

    private func activateApp() {
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
    }

    private func closePopover() {
        popover?.close()
        popover = nil
    }

    private func showComposer(minutes: Int) {
        guard let button = statusItem.button else { return }
        closePopover()
        let vc = ComposerViewController(minutes: minutes)
        vc.onCancel = { [weak self] in self?.closePopover() }
        vc.onSave = { [weak self] title in
            self?.closePopover()
            self?.saveTimer(title: title, minutes: minutes)
        }
        let pop = NSPopover()
        pop.contentViewController = vc
        pop.behavior = .transient            // clicking elsewhere = Cancel
        pop.animates = true
        activateApp()                        // so the name field can take typing
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = pop
    }

    private func saveTimer(title raw: String, minutes: Int) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "Timer" : trimmed
        let fireDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        let save = Prefs.saveToReminders
        let viaReminders = save && Prefs.alertViaReminders
        let item = TimerItem(id: UUID(), title: title, fireDate: fireDate,
                             reminderID: nil, remindersAlerts: viaReminders)
        store.add(item)                      // the dot turns into the countdown pill

        Sounds.effect("Glass")
        // Let the menu bar item resize to the pill first, so the sparks start from its centre.
        DispatchQueue.main.async { [weak self] in self?.launchFirework() }

        guard save else { return }
        reminders.add(title: title, due: fireDate, alert: viaReminders) { [weak self] reminderID in
            guard let self else { return }
            if let reminderID {
                if !self.store.attachReminder(reminderID, to: item.id) {
                    self.reminders.remove(identifier: reminderID)   // timer was cancelled in the meantime
                }
            } else {
                self.warnAboutRemindersOnce()
            }
        }
    }

    private func timerFired(_ item: TimerItem) {
        // Exactly one alert: if the saved reminder carries the alert, Reminders shows it
        // (on the Mac and the iPhone) and PullTimer stays quiet.
        if item.remindersAlerts == true && item.reminderID != nil { return }

        Sounds.alert()
        guard let button = statusItem.button else { return }
        closePopover()
        let vc = AlertViewController(item: item)
        vc.onDismiss = { [weak self] in self?.closePopover() }
        let pop = NSPopover()
        pop.contentViewController = vc
        pop.behavior = .applicationDefined   // stays until dismissed
        pop.animates = true
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = pop
    }

    private func warnAboutRemindersOnce() {
        guard !warnedAboutReminders else { return }
        warnedAboutReminders = true
        let alert = NSAlert()
        alert.messageText = "Couldn't save to Reminders"
        alert.informativeText = "The timer is running and PullTimer will alert you itself, but it can't reach "
            + "Reminders. Allow it in System Settings → Privacy & Security → Reminders."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "OK")
        activateApp()
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Menu (click or right-click)

    private func showMenu() {
        guard let button = statusItem.button else { return }
        closePopover()
        let menu = NSMenu()

        if let version = pendingUpdateVersion {
            let u = NSMenuItem(title: "Update available: version \(version) — Install…",
                               action: #selector(checkForUpdates), keyEquivalent: "")
            u.target = self
            menu.addItem(u)
            menu.addItem(.separator())
        }

        if store.items.isEmpty {
            let hint = NSMenuItem(title: "No timers — drag down from the dot", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        } else {
            for item in store.items.sorted(by: { $0.fireDate < $1.fireDate }) {
                let mins = max(1, Int(ceil(item.fireDate.timeIntervalSinceNow / 60)))
                let row = NSMenuItem(
                    title: "\(item.title) — \(TimeText.clock.string(from: item.fireDate)) (\(TimeText.relative(mins)))",
                    action: nil, keyEquivalent: "")
                let sub = NSMenu()
                let cancel = NSMenuItem(title: "Cancel Timer (also removes it from Reminders)",
                                        action: #selector(cancelTimer(_:)), keyEquivalent: "")
                cancel.target = self
                cancel.representedObject = item.id.uuidString
                sub.addItem(cancel)
                row.submenu = sub
                menu.addItem(row)
            }
        }

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        if updaterController != nil {
            let check = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
            check.target = self
            menu.addItem(check)
        }
        let gh = NSMenuItem(title: "PullTimer \(AppInfo.version) on GitHub…", action: #selector(openRepoPage), keyEquivalent: "")
        gh.target = self
        menu.addItem(gh)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit PullTimer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem.menu = menu
        button.performClick(nil)     // shows the menu anchored under the item; returns when it closes
        statusItem.menu = nil
    }

    @objc private func openSettings() { settings.present() }

    @objc private func openRepoPage() { NSWorkspace.shared.open(AppInfo.repoURL) }

    @objc private func cancelTimer(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String, let id = UUID(uuidString: s),
              let removed = store.remove(id: id) else { return }
        if let rid = removed.reminderID { reminders.remove(identifier: rid) }
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
