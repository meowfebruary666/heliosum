import SwiftUI

// Animations that belong to the themes: rising bubbles and atoms for Helium, droplets for Liquid Glass,
// a dot matrix for Nothing and turning shapes for Material. All of them stay out of the way of touches.

enum Motion {
    static let storage = "motion"

    /// Off when the person asks for less motion or the battery is low.
    @MainActor static var on: Bool {
        let chosen = UserDefaults.standard.object(forKey: storage) as? Bool ?? true
        return chosen && !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// The same "random" number from 0 to 1 every time, so that particles keep their paths between frames.
    static func noise(_ seed: Int, _ salt: Int = 0) -> Double {
        let value = sin(Double(seed) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }

    /// How far a time is between two moments, from 0 to 1, with a soft start and end.
    static func ramp(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let part = min(max((time - start) / (end - start), 0), 1)
        return part * part * (3 - 2 * part)
    }

    static func circle(_ center: CGPoint, _ radius: Double) -> Path {
        let side = max(radius, 0) * 2
        return Path(ellipseIn: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
    }

    /// Material's scalloped shape. The number of lobes changes from one to the other as `blend` goes from 0 to 1.
    static func cookie(_ center: CGPoint, _ radius: Double, lobes: (Int, Int) = (9, 9), blend: Double = 0,
                       depth: Double = 0.09, turn: Double = 0) -> Path {
        var path = Path()
        let steps = 120
        for step in 0..<steps {
            let angle = Double(step) / Double(steps) * 2 * .pi
            let first = cos(angle * Double(lobes.0))
            let second = cos(angle * Double(lobes.1))
            let reach = max(radius, 0) * (1 + depth * (first * (1 - blend) + second * blend))
            let point = CGPoint(x: center.x + reach * cos(angle + turn), y: center.y + reach * sin(angle + turn))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// Counts the time of frames that were drawn, so that an animation waits for a busy app and nothing is skipped.
final class FrameClock {
    private var last: Double?
    private(set) var time: Double

    init(_ start: Double = 0) { time = start }

    func advance(to now: Double) -> Double {
        if let last { time += min(max(now - last, 0), 0.05) }
        last = now
        return time
    }
}

// MARK: Opening the app

/// The first second and a half. Touches pass through, so nobody has to wait for it.
struct Intro: View {
    let done: () -> Void
    @Environment(\.theme) private var theme
    // Starts a little late, while iOS is still zooming the app in.
    @State private var clock = FrameClock(-0.2)
    private static let length = 1.7

    var body: some View {
        TimelineView(.animation) { now in
            let time = clock.advance(to: now.date.timeIntervalSinceReferenceDate)
            Canvas { context, size in
                switch theme.kind {
                case .helium: atom(context, size, time)
                case .glass: droplets(context, size, time)
                case .nothing: matrix(context, size, time)
                case .material: shapes(context, size, time)
                }
            }
            .background(theme.page)
            .opacity(1 - Motion.ramp(time, 1.3, Self.length))
            .onChange(of: time >= Self.length) { done() }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        .task {
            // Whatever happens, the app must not stay covered.
            try? await Task.sleep(for: .seconds(6))
            done()
        }
    }

    /// Helium has two electrons. They fall into the logo, which then floats away.
    private func atom(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let lift = pow(Motion.ramp(time, 0.95, 1.75), 2) * Double(size.height) * 0.75
        let sway = sin(time * 7) * 14 * Motion.ramp(time, 0.95, 1.3)
        let center = CGPoint(x: size.width / 2 + sway, y: size.height / 2 - lift)
        let orbit = 105 * Motion.ramp(time, 0, 0.35) * (1 - Motion.ramp(time, 0.65, 0.95))

        var glow = context
        glow.addFilter(.blur(radius: 26))
        glow.fill(Motion.circle(center, 46 + 30 * Motion.ramp(time, 0.8, 1)), with: .color(theme.accent.opacity(0.35)))

        for electron in 0..<2 {
            var plane = context
            plane.translateBy(x: center.x, y: center.y)
            plane.rotate(by: .degrees(electron == 0 ? 35 : -35))
            let ring = CGRect(x: -orbit, y: -orbit * 0.36, width: orbit * 2, height: orbit * 0.72)
            plane.stroke(Path(ellipseIn: ring), with: .color(theme.accent.opacity(0.25)), lineWidth: 1)
            for tail in 0..<18 {
                let angle = time * 11 + Double(electron) * .pi - Double(tail) * 0.09
                let point = CGPoint(x: cos(angle) * orbit, y: sin(angle) * orbit * 0.36)
                let fade = 1 - Double(tail) / 18
                plane.fill(Motion.circle(point, 6 * fade), with: .color(theme.accent.opacity(fade * fade * min(orbit / 40, 1))))
            }
        }

        let ring = Motion.ramp(time, 0.85, 1.5)
        if ring > 0 && ring < 1 {
            context.stroke(Motion.circle(CGPoint(x: size.width / 2, y: size.height / 2), ring * 420),
                           with: .color(theme.accent.opacity((1 - ring) * 0.7)), lineWidth: 10 * (1 - ring) + 1)
        }
        for bubble in 0..<16 {
            let age = time - 0.95 - Motion.noise(bubble) * 0.35
            guard age > 0 else { continue }
            let drift = (Motion.noise(bubble, 1) - 0.5) * 150
            let below = 60 + Motion.noise(bubble, 2) * 170
            let point = CGPoint(x: Double(center.x) + drift, y: Double(center.y) + below)
            context.stroke(Motion.circle(point, 3 + Motion.noise(bubble, 3) * 8), with: .color(theme.accent.opacity(0.5)), lineWidth: 1.5)
        }

        let pop = Motion.ramp(time, 0.05, 0.4) + 0.28 * sin(Motion.ramp(time, 0.8, 1.1) * .pi)
        var logo = context
        logo.translateBy(x: center.x, y: center.y)
        logo.rotate(by: .degrees((1 - Motion.ramp(time, 0, 0.8)) * -200 + sway * 0.6))
        logo.scaleBy(x: pop, y: pop)
        logo.fill(HeliumMark().path(in: CGRect(x: -36, y: -36, width: 72, height: 72)), with: .color(theme.text))
    }

    /// Drops run together into one, which bursts into a ring.
    private func droplets(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let join = Motion.ramp(time, 0.1, 0.8)
        let grow = Motion.ramp(time, 0.95, 1.6)
        let tint = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [.cyan, .blue, .purple, .pink]),
            startPoint: CGPoint(x: center.x - 120, y: center.y - 120), endPoint: CGPoint(x: center.x + 120, y: center.y + 120))
        // Blurring and then cutting off the soft edge makes neighboring drops flow into each other.
        var liquid = context
        liquid.opacity = 0.85 * (1 - grow)
        liquid.clipToLayer { layer in
            layer.addFilter(.alphaThreshold(min: 0.5, color: .black))
            layer.addFilter(.blur(radius: 14))
            layer.drawLayer { drops in
                for drop in 0..<7 {
                    let angle = Double(drop) / 7 * 2 * .pi + time * 2.4
                    let far = (1 - join) * (120 + Motion.noise(drop) * 60)
                    let point = CGPoint(x: center.x + cos(angle) * far, y: center.y + sin(angle) * far)
                    drops.fill(Motion.circle(point, 24 + Motion.noise(drop, 1) * 14 + join * 18 + grow * 60), with: .color(.black))
                }
            }
        }
        liquid.fill(Path(CGRect(origin: .zero, size: size)), with: tint)
        for ring in 0..<3 {
            let reach = Motion.ramp(time, 0.9 + Double(ring) * 0.1, 1.6 + Double(ring) * 0.1)
            guard reach > 0 && reach < 1 else { continue }
            context.stroke(Motion.circle(center, 60 + reach * 360), with: .color(.white.opacity((1 - reach) * 0.8)), lineWidth: 14 * (1 - reach))
            context.stroke(Motion.circle(center, 64 + reach * 360), with: .color(.blue.opacity((1 - reach) * 0.4)), lineWidth: 2)
        }
        var logo = context
        let scale = Motion.ramp(time, 0.55, 0.85) * (1 + grow)
        logo.opacity = 1 - grow
        logo.translateBy(x: center.x, y: center.y)
        logo.scaleBy(x: scale, y: scale)
        logo.fill(HeliumMark().path(in: CGRect(x: -26, y: -26, width: 52, height: 52)), with: .color(.white))
    }

    private static let letters: [[String]] = [
        ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
        ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
        ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
        ["111", "010", "010", "010", "010", "010", "111"],
        ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
        ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
        ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
        ["10001", "11011", "10101", "10101", "10001", "10001", "10001"]
    ]

    /// A wave runs through a dot matrix and leaves the name behind.
    private func matrix(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let columns = 53
        let pitch = Double(size.width) / Double(columns)
        let rows = Int(Double(size.height) / pitch) + 1
        let middle = rows / 2
        let front = time * 60
        var faint = Path()
        for row in 0..<rows {
            for column in 0..<columns {
                let across = Double(column - columns / 2)
                let down = Double(row - middle)
                let distance = (across * across + down * down).squareRoot()
                let near = max(0, 1 - abs(distance - front) / 5)
                guard distance < front + 5 else { continue }
                let point = CGPoint(x: (Double(column) + 0.5) * pitch, y: (Double(row) + 0.5) * pitch)
                faint.addPath(Motion.circle(point, 0.8 + near * pitch * 0.36))
            }
        }
        context.fill(faint, with: .color(theme.secondary.opacity(0.4)))

        var lit = Path()
        for (index, letter) in Self.letters.enumerated() {
            for (line, bits) in letter.enumerated() {
                for (offset, bit) in bits.enumerated() where bit == "1" {
                    // The I, the fourth letter, is two dots narrower than the others.
                    let column = 4 + index * 6 - (index > 3 ? 2 : 0) + offset
                    let seed = index * 100 + line * 10 + offset
                    let delay = 0.15 + Motion.noise(seed) * 0.4
                    let shown = Motion.ramp(time, delay, delay + 0.2)
                    let gone = Motion.ramp(time, 1.15 + Motion.noise(seed, 1) * 0.2, 1.6)
                    let fall = gone * gone * 260 * (0.4 + Motion.noise(seed, 2))
                    let point = CGPoint(x: (Double(column) + 0.5) * pitch, y: (Double(middle - 3 + line) + 0.5) * pitch + fall)
                    lit.addPath(Motion.circle(point, pitch * 0.44 * shown * (1 - gone * 0.6)))
                }
            }
        }
        context.fill(lit, with: .color(theme.text))
        let blink = Int(time * 6) % 2 == 0 ? 1.0 : 0.25
        let dot = CGPoint(x: (50 + 0.5) * pitch, y: (Double(middle + 3) + 0.5) * pitch)
        context.fill(Motion.circle(dot, pitch * 0.5 * Motion.ramp(time, 0.5, 0.6)), with: .color(theme.accent.opacity(blink)))
    }

    /// Shapes turn into one another, and the last one opens up to fill the screen.
    private func shapes(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let appear = Motion.ramp(time, 0, 0.35)
        let blend = Motion.ramp(time, 0.35, 0.85)
        let open = Motion.ramp(time, 0.95, 1.6)
        let reach = 74 * appear + pow(open, 2) * Double(size.height) * 0.8
        for side in 0..<4 {
            let angle = Double(side) * .pi / 2 + time * 1.6
            let far = 130 * Motion.ramp(time, 0.1, 0.5) * (1 - Motion.ramp(time, 0.7, 1))
            let point = CGPoint(x: center.x + cos(angle) * far, y: center.y + sin(angle) * far)
            context.fill(Motion.cookie(point, 30 * appear, lobes: (4 + side, 8), blend: blend, depth: 0.16, turn: -time * 3),
                         with: .color(side % 2 == 0 ? theme.tile : theme.accent.opacity(0.45)))
        }
        context.fill(Motion.cookie(center, reach, lobes: (4, 12), blend: blend, depth: 0.12, turn: time * 1.8),
                     with: .color(theme.accent.opacity(1 - open * 0.8)))
        var logo = context
        let scale = appear * (1 - open)
        logo.translateBy(x: center.x, y: center.y)
        logo.scaleBy(x: scale, y: scale)
        logo.fill(HeliumMark().path(in: CGRect(x: -32, y: -32, width: 64, height: 64)), with: .color(theme.onAccent))
    }
}

// MARK: Behind the new tab page

/// The point is in the window's coordinates.
struct Touch: Equatable {
    let point: CGPoint
    let time: Date
}

/// Slow movement behind the shortcuts, which answers to touches.
struct Ambient: View {
    let touches: [Touch]
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var phase
    @State private var start = Date.now

    var body: some View {
        if Motion.on {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: phase != .active)) { now in
                Canvas { context, size in
                    let time = now.date.timeIntervalSince(start)
                    let ages = touches.map { (point: $0.point, age: now.date.timeIntervalSince($0.time)) }.filter { $0.age < 2.5 }
                    switch theme.kind {
                    case .helium: bubbles(context, size, time, ages)
                    case .glass: light(context, size, time, ages)
                    case .nothing: dots(context, size, time, ages)
                    case .material: shapes(context, size, time, ages)
                    }
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        } else if theme.kind == .nothing {
            Canvas { context, size in dots(context, size, 10, []) }.accessibilityHidden(true)
        }
    }

    private func bubbles(_ context: GraphicsContext, _ size: CGSize, _ time: Double, _ touches: [(point: CGPoint, age: Double)]) {
        let height = Double(size.height) + 80
        for index in 0..<18 {
            let speed = 16 + Motion.noise(index) * 34
            let travel = (time * speed + Motion.noise(index, 1) * height).truncatingRemainder(dividingBy: height)
            let sway = sin(time * 0.9 + Double(index)) * 12
            let point = CGPoint(x: Motion.noise(index, 2) * Double(size.width) + sway, y: height - 40 - travel)
            bubble(context, point, 4 + Motion.noise(index, 3) * 13, 0.3 * (1 - travel / height))
        }
        for touch in touches {
            for index in 0..<14 {
                let spread = (Motion.noise(index, 4) - 0.5) * 190 * Motion.ramp(touch.age, 0, 0.8)
                let rise = touch.age * (70 + Motion.noise(index, 5) * 190) + touch.age * touch.age * 45
                let sway = sin(touch.age * 5 + Double(index)) * 7
                let point = CGPoint(x: Double(touch.point.x) + spread + sway, y: Double(touch.point.y) - rise)
                bubble(context, point, 4 + Motion.noise(index, 6) * 15, 0.8 * (1 - touch.age / 2.5))
            }
        }
    }

    private func bubble(_ context: GraphicsContext, _ point: CGPoint, _ radius: Double, _ strength: Double) {
        let shape = Motion.circle(point, radius)
        context.fill(shape, with: .color(theme.accent.opacity(strength * 0.25)))
        context.stroke(shape, with: .color(theme.accent.opacity(strength)), lineWidth: 1)
        let shine = CGPoint(x: point.x - radius * 0.35, y: point.y - radius * 0.35)
        context.fill(Motion.circle(shine, radius * 0.18), with: .color(.white.opacity(strength)))
    }

    /// Colors for the glass to bend.
    private func light(_ context: GraphicsContext, _ size: CGSize, _ time: Double, _ touches: [(point: CGPoint, age: Double)]) {
        let colors: [Color] = [.blue, .purple, .cyan, .pink]
        for (index, color) in colors.enumerated() {
            let slow = time * 0.16 + Double(index) * 1.7
            let point = CGPoint(x: Double(size.width) * (0.5 + 0.45 * sin(slow * 1.3)),
                                y: Double(size.height) * (0.62 + 0.38 * cos(slow)))
            let reach = Double(size.width) * 0.62
            context.fill(Motion.circle(point, reach),
                         with: .radialGradient(Gradient(colors: [color.opacity(0.2), color.opacity(0)]),
                                               center: point, startRadius: 0, endRadius: reach))
        }
        for touch in touches {
            for ring in 0..<3 {
                let part = Motion.ramp(touch.age, Double(ring) * 0.14, 1.1 + Double(ring) * 0.14)
                guard part > 0 && part < 1 else { continue }
                context.stroke(Motion.circle(touch.point, part * 210), with: .color(.white.opacity((1 - part) * 0.7)), lineWidth: 12 * (1 - part))
                context.stroke(Motion.circle(touch.point, part * 216), with: .color(.blue.opacity((1 - part) * 0.3)), lineWidth: 1.5)
            }
        }
    }

    private func dots(_ context: GraphicsContext, _ size: CGSize, _ time: Double, _ touches: [(point: CGPoint, age: Double)]) {
        // One wave when the page opens and a quiet one every eight seconds.
        let cycle = time.truncatingRemainder(dividingBy: 8)
        var waves = touches.map { (point: $0.point, front: $0.age * 420, height: 5.2 * (1 - $0.age / 2.5)) }
        if Motion.on {
            waves.append((point: CGPoint(x: size.width / 2, y: size.height * 0.4), front: cycle * 330, height: time < 8 ? 3.2 : 1.6))
        }
        var quiet = Path()
        var raised = Path()
        for x in stride(from: 7.0, to: Double(size.width), by: 14) {
            for y in stride(from: 7.0, to: Double(size.height), by: 14) {
                var radius = 0.75
                for wave in waves {
                    let across = x - Double(wave.point.x)
                    let down = y - Double(wave.point.y)
                    let distance = (across * across + down * down).squareRoot()
                    radius += max(0, 1 - abs(distance - wave.front) / 46) * wave.height
                }
                let dot = Motion.circle(CGPoint(x: x, y: y), min(radius, 6))
                if radius > 3.6 { raised.addPath(dot) } else { quiet.addPath(dot) }
            }
        }
        context.fill(quiet, with: .color(theme.outline))
        context.fill(raised, with: .color(theme.accent))
    }

    private func shapes(_ context: GraphicsContext, _ size: CGSize, _ time: Double, _ touches: [(point: CGPoint, age: Double)]) {
        let places: [(x: Double, y: Double, radius: Double, lobes: (Int, Int))] = [
            (0.08, 0.16, 120, (4, 8)), (0.96, 0.38, 150, (12, 6)), (0.2, 0.86, 170, (9, 5))
        ]
        for (index, place) in places.enumerated() {
            let blend = 0.5 + 0.5 * sin(time * 0.5 + Double(index) * 2)
            let turn = time * (index == 1 ? -0.12 : 0.1)
            let point = CGPoint(x: place.x * Double(size.width), y: place.y * Double(size.height))
            context.fill(Motion.cookie(point, place.radius, lobes: place.lobes, blend: blend, depth: 0.1, turn: turn),
                         with: .color(theme.tile.opacity(0.35)))
        }
        for touch in touches {
            let part = Motion.ramp(touch.age, 0, 1.1)
            guard part < 1 else { continue }
            context.fill(Motion.cookie(touch.point, part * 190, lobes: (4, 12), blend: part, depth: 0.12, turn: part * 3),
                         with: .color(theme.accent.opacity((1 - part) * 0.35)))
        }
    }
}

// MARK: Particles

/// Things that burst: a closed tab, a new bookmark, cleared history.
@MainActor
final class Sparks: ObservableObject {
    struct Event: Identifiable {
        let id = UUID()
        let area: CGRect
        let start = Date.now
    }
    static let shared = Sparks()
    static let length = 1.4
    @Published private(set) var events: [Event] = []

    /// The area is in the window's coordinates.
    func fire(in area: CGRect) {
        guard Motion.on, events.count < 6 else { return }
        let event = Event(area: area)
        events.append(event)
        Task {
            try? await Task.sleep(for: .seconds(Self.length))
            events.removeAll { $0.id == event.id }
        }
    }

    /// Around the menu button, where bookmarks live.
    func fireAtMenu() {
        guard let size = Dialog.front?.view.window?.bounds.size else { return }
        fire(in: CGRect(x: size.width - 70, y: size.height - 90, width: 50, height: 50))
    }

    func fireEverywhere() {
        guard let bounds = Dialog.front?.view.window?.bounds else { return }
        fire(in: bounds.insetBy(dx: 20, dy: 80))
    }
}

struct SparkLayer: View {
    @ObservedObject private var sparks = Sparks.shared
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { area in
            let origin = area.frame(in: .global).origin
            if !sparks.events.isEmpty {
                TimelineView(.animation) { now in
                    Canvas { context, _ in
                        var context = context
                        context.translateBy(x: -origin.x, y: -origin.y)
                        for event in sparks.events { draw(context, event, now.date.timeIntervalSince(event.start)) }
                    }
                }
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ event: Sparks.Event, _ age: Double) {
        let part = min(max(age / Sparks.length, 0), 1)
        let count = event.area.width > 100 ? (theme.kind == .material ? 48 : 90) : 26
        let middle = CGPoint(x: event.area.midX, y: event.area.midY)
        for index in 0..<count {
            let x = Double(event.area.minX) + Motion.noise(index) * Double(event.area.width)
            let y = Double(event.area.minY) + Motion.noise(index, 1) * Double(event.area.height)
            let sideways = x - Double(middle.x)
            let along = y - Double(middle.y)
            let speed = 0.6 + Motion.noise(index, 2) * 1.4
            let size = 3 + Motion.noise(index, 3) * 8
            let fade = 1 - part
            switch theme.kind {
            case .helium:
                // Lighter than air.
                let rise = age * 90 * speed + age * age * 260 * speed
                let point = CGPoint(x: x + sin(age * 6 + Double(index)) * 14, y: y - rise)
                context.fill(Motion.circle(point, size), with: .color(theme.accent.opacity(fade * 0.35)))
                context.stroke(Motion.circle(point, size), with: .color(theme.accent.opacity(fade)), lineWidth: 1.2)
                context.fill(Motion.circle(CGPoint(x: point.x - size * 0.35, y: point.y - size * 0.35), size * 0.2),
                             with: .color(.white.opacity(fade)))
            case .nothing:
                // Falls apart into the dots it was made of.
                let fall = along * age * speed * 0.5 + age * age * 420 * speed
                let point = CGPoint(x: (x / 9).rounded() * 9 + sideways * age * speed, y: (y / 9).rounded() * 9 + fall)
                context.fill(Motion.circle(point, 3.6 * fade), with: .color(index % 7 == 0 ? theme.accent : theme.text))
            case .material:
                let out = 1 - pow(1 - part, 3)
                let point = CGPoint(x: x + sideways * out * speed, y: y + along * out * speed + part * part * 60)
                let colors = [theme.accent, theme.tile, theme.accent.opacity(0.4)]
                context.fill(Motion.cookie(point, size * 1.3 * fade, lobes: (4 + index % 5, 8), depth: 0.18, turn: age * 5 * speed),
                             with: .color(colors[index % 3]))
            case .glass:
                let fall = along * age * speed - age * 160 * speed + age * age * 480
                let point = CGPoint(x: x + sideways * age * speed, y: y + fall)
                let shape = Motion.circle(point, size * fade)
                context.fill(shape, with: .color(.cyan.opacity(fade * 0.35)))
                context.stroke(shape, with: .color(.white.opacity(fade * 0.9)), lineWidth: 1.2)
            }
        }
    }
}

/// How a closed tab leaves: it floats off, falls apart, turns away or melts.
private struct Departure: ViewModifier {
    let part: Double
    let kind: Theme.Kind

    func body(content: Content) -> some View {
        switch kind {
        case .helium:
            content.scaleEffect(1 - part * 0.7).rotationEffect(.degrees(part * 14)).offset(y: -260 * part).opacity(1 - part)
        case .nothing:
            content.scaleEffect(1 - part * 0.08).opacity(1 - min(part * 3, 1))
        case .material:
            content.scaleEffect(1 - part * 0.85).rotationEffect(.degrees(part * 120)).opacity(1 - part * 0.8)
        case .glass:
            content.scaleEffect(1 - part * 0.55).blur(radius: part * 16).opacity(1 - part)
        }
    }
}

extension AnyTransition {
    @MainActor static func departure(_ kind: Theme.Kind) -> AnyTransition {
        let arrive = AnyTransition.scale(scale: 0.8).combined(with: .opacity)
        guard Motion.on else { return arrive }
        return .asymmetric(insertion: arrive,
                           removal: .modifier(active: Departure(part: 1, kind: kind), identity: Departure(part: 0, kind: kind)))
    }
}

// MARK: Arriving

/// Springs into place, one after the other.
struct Arrive: ViewModifier {
    var order = 0
    var from: CGFloat = 0.5
    var step = 0.05
    @State private var here = !Motion.on

    func body(content: Content) -> some View {
        content.scaleEffect(here ? 1 : from).offset(y: here ? 0 : 24).opacity(here ? 1 : 0)
            .onAppear {
                withAnimation(.spring(duration: 0.5, bounce: 0.4).delay(Double(order) * step)) { here = true }
            }
    }
}

/// Material's loading line: a wave that travels.
struct WavyLine: View {
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !Motion.on)) { now in
            Canvas { context, size in
                let time = now.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                var path = Path()
                for x in stride(from: 0.0, through: Double(size.width), by: 2) {
                    let point = CGPoint(x: x, y: Double(size.height) / 2 + sin(x / 6 - time * 9) * 2.6)
                    if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(theme.accent), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
        }.frame(height: 12)
    }
}

// MARK: Changing the look

/// Keeps a picture of the old look on top and opens a hole in it, in the shape of the new theme.
final class Reveal: UIView {
    private let hole = CAShapeLayer()
    private let edge = CAShapeLayer()
    private let kind: Theme.Kind
    private let origin: CGPoint
    private var link: CADisplayLink?
    private let clock = FrameClock()
    private static let length = 0.85

    static func run(from point: CGPoint?, theme: Theme, change: () -> Void) {
        guard Motion.on, let window = Dialog.front?.view.window,
              let picture = window.snapshotView(afterScreenUpdates: false) else {
            change()
            return
        }
        let corner = CGPoint(x: window.bounds.maxX - 44, y: window.bounds.maxY - 60)
        let cover = Reveal(picture: picture, frame: window.bounds, origin: point ?? corner, theme: theme)
        window.addSubview(cover)
        change()
        cover.begin()
    }

    private init(picture: UIView, frame: CGRect, origin: CGPoint, theme: Theme) {
        kind = theme.kind
        self.origin = origin
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        addSubview(picture)
        hole.fillRule = .evenOdd
        hole.path = UIBezierPath(rect: frame).cgPath
        picture.layer.mask = hole
        let accent = UIColor(theme.kind == .glass ? .white : theme.accent)
        edge.fillColor = nil
        edge.strokeColor = accent.cgColor
        edge.shadowColor = UIColor(theme.accent).cgColor
        edge.shadowOpacity = 1
        edge.shadowRadius = 18
        edge.shadowOffset = .zero
        layer.addSublayer(edge)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func begin() {
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        // The old picture must not stay behind in the app switcher.
        NotificationCenter.default.addObserver(self, selector: #selector(finish), name: UIApplication.willResignActiveNotification, object: nil)
    }

    @objc private func finish() {
        link?.invalidate()
        link = nil
        removeFromSuperview()
    }

    @objc private func tick() {
        let part = min(clock.advance(to: CACurrentMediaTime()) / Self.length, 1)
        guard part < 1, window != nil else {
            finish()
            return
        }
        let corners = [CGPoint.zero, CGPoint(x: bounds.maxX, y: 0), CGPoint(x: 0, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY)]
        let far = corners.map { Double(hypot($0.x - origin.x, $0.y - origin.y)) }.max() ?? 0
        let reach = part * part * (3 - 2 * part) * far * 1.2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = UIBezierPath(rect: bounds)
        if kind == .nothing {
            path.append(halftone(reach * 1.25))
        } else {
            let shape: Path = kind == .material
                ? Motion.cookie(origin, reach, lobes: (9, 9), depth: 0.08, turn: part * 2.5) : Motion.circle(origin, reach)
            path.append(UIBezierPath(cgPath: shape.cgPath))
            edge.path = shape.cgPath
            edge.lineWidth = (kind == .glass ? 16 : 5) * (1 - part)
            edge.opacity = Float(1 - part)
        }
        hole.path = path.cgPath
        CATransaction.commit()
    }

    /// Dots that grow until they fill their cells. They never overlap, so the hole has no gaps.
    private func halftone(_ reach: Double) -> UIBezierPath {
        let path = UIBezierPath()
        let cell = 22.0
        for x in stride(from: 0.0, to: Double(bounds.width), by: cell) {
            for y in stride(from: 0.0, to: Double(bounds.height), by: cell) {
                let distance = Double(hypot(x + cell / 2 - Double(origin.x), y + cell / 2 - Double(origin.y)))
                let grown = min((reach - distance) / 150, 1)
                guard grown > 0 else { continue }
                let side = cell * grown
                let square = CGRect(x: x + (cell - side) / 2, y: y + (cell - side) / 2, width: side, height: side)
                path.append(grown == 1 ? UIBezierPath(rect: square) : UIBezierPath(ovalIn: square))
            }
        }
        return path
    }
}
