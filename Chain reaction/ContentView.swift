//
//  ContentView.swift
//  Chain reaction
//
//  Created by neo on 4/15/26.
//

import SwiftUI
import Observation
internal import Combine

// MARK: - Game Types
enum Player: Int, CaseIterable, Identifiable, Equatable {
    case red = 0
    case blue = 1

    var id: Int { rawValue }
    var color: Color { self == .red ? Color(red: 1.00, green: 0.30, blue: 0.36) : Color(red: 0.25, green: 0.58, blue: 1.00) }
    /// Lit side of an orb
    var highlight: Color { self == .red ? Color(red: 1.00, green: 0.80, blue: 0.72) : Color(red: 0.78, green: 0.92, blue: 1.00) }
    /// Shadowed side of an orb
    var deep: Color { self == .red ? Color(red: 0.50, green: 0.03, blue: 0.10) : Color(red: 0.03, green: 0.14, blue: 0.50) }
    /// Secondary celebration color
    var accent: Color { self == .red ? .orange : .cyan }
    var name: String { self == .red ? "Red" : "Blue" }
    var next: Player { self == .red ? .blue : .red }
}

struct Cell: Equatable {
    var owner: Player? = nil
    var count: Int = 0
}

// MARK: - ViewModel
@Observable
final class GameState {
    // Grid size (rows x columns)
    let rows: Int
    let cols: Int

    // Grid data
    var grid: [[Cell]]

    // Turn and game state
    var currentPlayer: Player = .red
    var winner: Player? = nil
    var moveCount: Int = 0

    // Animation support (read by the board renderer, which interpolates by time)
    struct Traveler {
        let from: (Int, Int)
        let to: (Int, Int)
        let owner: Player
    }
    struct Burst {
        let row: Int
        let col: Int
        let owner: Player
        let start: Date
    }
    /// Orbs in flight for the current wave; they left at `waveStart`.
    private(set) var travelers: [Traveler] = []
    private(set) var waveStart: Date = .distantPast
    /// Recent explosions, for the shockwave effect.
    private(set) var bursts: [Burst] = []
    /// When each cell last gained an orb (key: row * cols + col), for the "pop" effect.
    private(set) var lastBump: [Int: Date] = [:]
    /// Incremented once per explosion wave (drives haptics).
    private(set) var waveCount = 0
    let travelDuration: Double = 0.22

    /// True while a chain reaction is being played out; no moves are accepted meanwhile.
    private(set) var isResolving = false
    private var resolveTask: Task<Void, Never>? = nil

    init(rows: Int = 6, cols: Int = 8) {
        self.rows = rows
        self.cols = cols
        self.grid = Array(repeating: Array(repeating: Cell(), count: cols), count: rows)
    }

    func reset() {
        resolveTask?.cancel()
        resolveTask = nil
        grid = Array(repeating: Array(repeating: Cell(), count: cols), count: rows)
        currentPlayer = .red
        winner = nil
        moveCount = 0
        travelers.removeAll()
        bursts.removeAll()
        lastBump.removeAll()
        isResolving = false
    }

    // Capacity of a cell based on its neighbors (orthogonal only)
    func capacity(r: Int, c: Int) -> Int {
        var cap = 4
        if r == 0 { cap -= 1 }
        if r == rows - 1 { cap -= 1 }
        if c == 0 { cap -= 1 }
        if c == cols - 1 { cap -= 1 }
        return cap
    }

    // Attempt to place an orb for current player
    func placeOrb(at row: Int, col: Int) {
        guard winner == nil, !isResolving else { return }
        guard row >= 0 && row < rows && col >= 0 && col < cols else { return }

        // You can place if empty or already owned
        if let owner = grid[row][col].owner, owner != currentPlayer { return }

        grid[row][col].owner = currentPlayer
        grid[row][col].count += 1
        lastBump[row * cols + col] = .now
        moveCount += 1

        isResolving = true
        resolveTask = Task { await resolveChain() }
    }

    private func neighbors(of r: Int, _ c: Int) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        if r > 0 { result.append((r - 1, c)) }
        if r < rows - 1 { result.append((r + 1, c)) }
        if c > 0 { result.append((r, c - 1)) }
        if c < cols - 1 { result.append((r, c + 1)) }
        return result
    }

    /// Plays the chain reaction out on the live grid, one wave at a time.
    /// Each wave explodes every cell at or above capacity; a cell may explode
    /// any number of times. Stops early once a player has been eliminated.
    private func resolveChain() async {
        while true {
            if checkWinner() { break }

            var exploding: [(Int, Int)] = []
            for r in 0..<rows {
                for c in 0..<cols where grid[r][c].count >= capacity(r: r, c: c) {
                    exploding.append((r, c))
                }
            }
            if exploding.isEmpty { break }

            // Explode: remove exactly `capacity` orbs (keeping any surplus) and send one to each neighbor.
            let now = Date.now
            bursts.removeAll { now.timeIntervalSince($0.start) > 1 }
            var wave: [Traveler] = []
            for (r, c) in exploding {
                guard let owner = grid[r][c].owner else { continue }
                grid[r][c].count -= capacity(r: r, c: c)
                if grid[r][c].count == 0 { grid[r][c].owner = nil }
                bursts.append(Burst(row: r, col: c, owner: owner, start: now))
                for (nr, nc) in neighbors(of: r, c) {
                    wave.append(Traveler(from: (r, c), to: (nr, nc), owner: owner))
                }
            }

            travelers = wave
            waveStart = now
            waveCount += 1
            try? await Task.sleep(for: .seconds(travelDuration))
            // reset() cancels us; it already owns the state, so leave it untouched.
            guard !Task.isCancelled else { return }

            let landed = Date.now
            for t in travelers {
                grid[t.to.0][t.to.1].owner = t.owner
                grid[t.to.0][t.to.1].count += 1
                lastBump[t.to.0 * cols + t.to.1] = landed
            }
            travelers.removeAll()
        }

        isResolving = false
        resolveTask = nil
        if winner == nil {
            currentPlayer = currentPlayer.next
        }
    }

    /// Sets `winner` if one player owns every orb on the board. Returns true when the game is over.
    private func checkWinner() -> Bool {
        // Avoid declaring a winner before both players have had a turn
        guard moveCount >= 2 else { return false }

        var redHas = false
        var blueHas = false
        for row in grid {
            for cell in row {
                if cell.owner == .red { redHas = true }
                if cell.owner == .blue { blueHas = true }
            }
        }

        if redHas && !blueHas {
            winner = .red
        } else if blueHas && !redHas {
            winner = .blue
        }
        return winner != nil
    }
}

// MARK: - View
struct ContentView: View {
    @State private var game = GameState(rows: 10, cols: 8)
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        Group {
            if verticalSizeClass == .compact {
                // Short screens (iPhone landscape): side panel so the grid gets the full height
                HStack(spacing: 16) {
                    VStack(spacing: 12) {
                        header
                        Spacer(minLength: 0)
                        controls
                    }
                    .frame(maxWidth: 260)
                    gridView
                }
                .padding()
            } else {
                VStack(spacing: 12) {
                    header
                    gridView
                }
                .padding()
                .safeAreaInset(edge: .bottom) {
                    controls
                        .padding(.horizontal)
                        .padding(.bottom)
                }
            }
        }
        .background { background.ignoresSafeArea() }
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.3), value: game.grid)
        .animation(.easeInOut(duration: 0.45), value: game.currentPlayer)
        .animation(.easeInOut(duration: 0.25), value: game.winner)
        .sensoryFeedback(.impact(weight: .light), trigger: game.moveCount)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: game.waveCount)
        .overlay {
            if let w = game.winner {
                CelebrationOverlay(color: w.color, accent: w.accent, message: "\(w.name) wins!")
                    .transition(.opacity.combined(with: .scale))
                    .onTapGesture {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                            game.reset()
                        }
                    }
            }
        }
    }

    /// Color of whoever the screen is about right now: the winner, else the player to move.
    private var accent: Color { (game.winner ?? game.currentPlayer).color }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.04, green: 0.05, blue: 0.10),
                                    Color(red: 0.08, green: 0.09, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [accent.opacity(0.30), .clear],
                           center: .top, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [accent.opacity(0.12), .clear],
                           center: .bottom, startRadius: 0, endRadius: 420)
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Text("Chain Reaction")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.65)],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: accent.opacity(0.5), radius: 14)

            let player = game.winner ?? game.currentPlayer
            HStack(spacing: 10) {
                Circle()
                    .fill(player.color)
                    .frame(width: 10, height: 10)
                    .shadow(color: player.color, radius: 6)
                Text(game.winner != nil ? "Winner: \(player.name)" : "\(player.name)'s turn")
                    .font(.headline.weight(.semibold))
                    .contentTransition(.interpolate)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Capsule().fill(player.color.opacity(0.16)))
            .overlay(Capsule().strokeBorder(player.color.opacity(0.65), lineWidth: 1))
            .shadow(color: player.color.opacity(0.4), radius: 12)
        }
    }

    private var gridView: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 5
            let inset: CGFloat = 10 // board padding around the cells
            let totalSpacingW = spacing * CGFloat(game.cols - 1)
            let totalSpacingH = spacing * CGFloat(game.rows - 1)
            // Fit the grid in both dimensions so it never overflows (e.g. in landscape)
            let fitWidth = (proxy.size.width - 2 * inset - totalSpacingW) / CGFloat(game.cols)
            let fitHeight = (proxy.size.height - 2 * inset - totalSpacingH) / CGFloat(game.rows)
            let cellSize: CGFloat = max(0, floor(min(fitWidth, fitHeight)))
            let gridWidth: CGFloat = cellSize * CGFloat(game.cols) + totalSpacingW
            let gridHeight: CGFloat = cellSize * CGFloat(game.rows) + totalSpacingH

            ZStack(alignment: .topLeading) {
                // Tappable tiles
                VStack(spacing: spacing) {
                    ForEach(0..<game.rows, id: \.self) { r in
                        HStack(spacing: spacing) {
                            ForEach(0..<game.cols, id: \.self) { c in
                                cellView(r, c, cellSize)
                            }
                        }
                    }
                }

                // Orbs, flying orbs and explosions, drawn every frame
                OrbLayer(game: game, cellSize: cellSize, spacing: spacing)
                    .frame(width: gridWidth, height: gridHeight)
                    .allowsHitTesting(false)
            }
            .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
            .padding(inset)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(accent.opacity(0.35), lineWidth: 1)
                    )
                    .shadow(color: accent.opacity(0.25), radius: 24)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cellView(_ r: Int, _ c: Int, _ size: CGFloat) -> some View {
        let cell = game.grid[r][c]
        let cap = max(1, game.capacity(r: r, c: c))
        let tint = cell.owner?.color
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        return Button {
            game.placeOrb(at: r, col: c)
        } label: {
            shape
                .fill(tint?.opacity(0.14) ?? Color.white.opacity(0.05))
                .overlay(shape.strokeBorder((tint ?? .white).opacity(tint == nil ? 0.10 : 0.40), lineWidth: 1))
                .frame(width: size, height: size)
                .overlay(alignment: .top) {
                    // Capacity indicator
                    HStack(spacing: 2) {
                        ForEach(0..<cap, id: \.self) { _ in
                            Circle().fill(.white.opacity(0.16)).frame(width: 3, height: 3)
                        }
                    }
                    .padding(.top, size * 0.1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(game.winner != nil || game.isResolving || (cell.owner != nil && cell.owner != game.currentPlayer))
        .accessibilityLabel("Row \(r + 1) Column \(c + 1), \(cell.count) orbs")
    }

    private var controls: some View {
        HStack {
            Button(role: .destructive) { withAnimation { game.reset() } } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .keyboardShortcut("r")
            Spacer()
            Button {
                withAnimation { game.reset() }
            } label: {
                Label("New Game", systemImage: "gamecontroller")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(.top, 8)
    }
}

// MARK: - Board rendering
/// Draws every orb, orb in flight and explosion on one Canvas, animated by time.
private struct OrbLayer: View {
    let game: GameState
    let cellSize: CGFloat
    let spacing: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var orbRadius: CGFloat { cellSize * 0.15 }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, _ in
                let now = timeline.date
                drawBursts(ctx, now)
                drawOrbs(ctx, now)
                drawTravelers(ctx, now)
            }
        }
    }

    private func center(_ r: Int, _ c: Int) -> CGPoint {
        CGPoint(x: CGFloat(c) * (cellSize + spacing) + cellSize / 2,
                y: CGFloat(r) * (cellSize + spacing) + cellSize / 2)
    }

    // Resting orbs: clusters slowly orbit; cells one orb from exploding spin faster and shake.
    private func drawOrbs(_ ctx: GraphicsContext, _ now: Date) {
        let t = now.timeIntervalSinceReferenceDate
        for r in 0..<game.rows {
            for c in 0..<game.cols {
                let cell = game.grid[r][c]
                guard let owner = cell.owner, cell.count > 0 else { continue }
                let critical = cell.count >= game.capacity(r: r, c: c) - 1
                let seed = Double(r * 31 + c * 17)
                var p = center(r, c)
                var angle = seed
                if !reduceMotion {
                    angle += t * (critical ? 2.8 : 0.7)
                    if critical {
                        p.x += sin(t * 47 + seed) * cellSize * 0.025
                        p.y += cos(t * 53 + seed) * cellSize * 0.025
                    }
                }
                let scale = popScale(since: game.lastBump[r * game.cols + c], now)
                let n = min(cell.count, 4)
                let spread = n == 1 ? 0 : orbRadius * (n == 2 ? 0.95 : 1.15)
                for i in 0..<n {
                    let a = angle + Double(i) * 2 * .pi / Double(n)
                    let q = CGPoint(x: p.x + cos(a) * spread * scale, y: p.y + sin(a) * spread * scale)
                    drawSphere(ctx, at: q, radius: orbRadius * scale, owner: owner)
                }
            }
        }
    }

    // Orbs flying to neighbors, with a glow and a short trail.
    private func drawTravelers(_ ctx: GraphicsContext, _ now: Date) {
        guard !game.travelers.isEmpty else { return }
        let raw = min(max(now.timeIntervalSince(game.waveStart) / game.travelDuration, 0), 1)
        let progress = raw < 0.5 ? 2 * raw * raw : 1 - pow(-2 * raw + 2, 2) / 2 // ease in-out

        func position(_ t: GameState.Traveler, _ k: Double) -> CGPoint {
            let a = center(t.from.0, t.from.1), b = center(t.to.0, t.to.1)
            return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
        }

        ctx.drawLayer { glow in
            glow.addFilter(.blur(radius: cellSize * 0.18))
            for t in game.travelers {
                let p = position(t, progress)
                let r = orbRadius * 1.7
                glow.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                          with: .color(t.owner.color.opacity(0.75)))
            }
        }
        for t in game.travelers {
            for k in 1...3 {
                let behind = max(0, progress - Double(k) * 0.08)
                drawSphere(ctx, at: position(t, behind), radius: orbRadius * (1 - 0.18 * CGFloat(k)),
                           owner: t.owner, opacity: 0.4 - 0.1 * Double(k))
            }
            drawSphere(ctx, at: position(t, progress), radius: orbRadius * 0.95, owner: t.owner)
        }
    }

    // Exploding cells: a bright flash and an expanding shockwave ring.
    private func drawBursts(_ ctx: GraphicsContext, _ now: Date) {
        let life = 0.45
        for b in game.bursts {
            let age = now.timeIntervalSince(b.start)
            guard age >= 0, age < life else { continue }
            let k = age / life
            let p = center(b.row, b.col)

            let flashR = cellSize * 0.55
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - flashR, y: p.y - flashR, width: 2 * flashR, height: 2 * flashR)),
                     with: .radialGradient(Gradient(colors: [b.owner.highlight.opacity(0.8 * pow(1 - k, 2)), .clear]),
                                           center: p, startRadius: 0, endRadius: flashR))

            let ringR = cellSize * (0.2 + 0.8 * k)
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - ringR, y: p.y - ringR, width: 2 * ringR, height: 2 * ringR)),
                       with: .color(b.owner.color.opacity(0.9 * (1 - k))),
                       lineWidth: 0.5 + 3 * (1 - k))
        }
    }

    /// Springy scale for an orb that just arrived: grows from 0.4 and settles at 1.
    private func popScale(since bump: Date?, _ now: Date) -> CGFloat {
        guard let bump, !reduceMotion else { return 1 }
        let a = now.timeIntervalSince(bump)
        guard a >= 0, a < 0.5 else { return 1 }
        return 1 - 0.6 * exp(-a * 9) * cos(a * 22)
    }

    /// A shaded sphere: contact shadow, lit-from-top-left gradient and a specular highlight.
    private func drawSphere(_ ctx: GraphicsContext, at p: CGPoint, radius r: CGFloat, owner: Player, opacity: Double = 1) {
        guard r > 0, opacity > 0 else { return }
        var ctx = ctx
        ctx.opacity = opacity
        let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        ctx.fill(Path(ellipseIn: rect.offsetBy(dx: 0, dy: r * 0.28).insetBy(dx: r * 0.12, dy: r * 0.12)),
                 with: .color(.black.opacity(0.35)))
        ctx.fill(Path(ellipseIn: rect),
                 with: .radialGradient(Gradient(colors: [owner.highlight, owner.color, owner.deep]),
                                       center: CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.4),
                                       startRadius: 0, endRadius: r * 1.7))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.55, y: p.y - r * 0.62, width: r * 0.42, height: r * 0.3)),
                 with: .color(.white.opacity(0.7)))
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.9), value: configuration.isPressed)
    }
}

private struct CelebrationOverlay: View {
    let color: Color
    let accent: Color
    let message: String
    @State private var lifetime: Double = 0 // seconds

    var body: some View {
        ZStack {
            // Confetti field
            ConfettiField(color: color, accent: accent)
                .ignoresSafeArea()
                .transition(.opacity)

            // Winner banner
            VStack(spacing: 12) {
                Text(message)
                    .font(.system(size: 36, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(color.gradient.opacity(0.9))
                            .shadow(radius: 12)
                    )
                    .scaleEffect(1.0 + 0.05 * sin(lifetime * 3.5))
                Text("Tap anywhere to play again")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding()
        }
        .onAppear {
            #if os(iOS)
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
            #endif
        }
        .onReceive(Timer.publish(every: 1/60, on: .main, in: .common).autoconnect()) { _ in
            lifetime += 1/60
        }
    }
}

private struct ConfettiField: View {
    let color: Color
    let accent: Color
    @State private var seed: UInt64 = .random(in: .min ... .max)

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { ctx, size in
                let t = context.date.timeIntervalSinceReferenceDate
                let count = 120 // number of pieces
                var rng = RandomNumberGeneratorWithSeed(seed: seed)

                for i in 0..<count {
                    // Repeatable randomness per frame
                    let base = Double(i) / Double(count)
                    let x = base * size.width
                    let speed = 60.0 + 140.0 * random(&rng) // points/sec
                    let drift = (random(&rng) - 0.5) * 40.0
                    let phase = random(&rng) * .pi * 2

                    // Vertical position loops
                    let y = fmod(t * speed + Double(i) * 10.0, size.height + 60.0) - 60.0

                    // Piece size and rotation
                    let w = 6.0 + 6.0 * random(&rng)
                    let h = 10.0 + 10.0 * random(&rng)
                    let angle = Angle(radians: sin(t * 3 + phase) * 0.8)

                    var transform = CGAffineTransform.identity
                    transform = transform.translatedBy(x: x + drift, y: y)
                    transform = transform.rotated(by: angle.radians)

                    let path = Path(roundedRect: CGRect(x: -w/2, y: -h/2, width: w, height: h), cornerRadius: 2)
                    ctx.fill(path.applying(transform), with: .color(color.opacity(0.9)))

                    // Secondary color sprinkle
                    if i.isMultiple(of: 3) {
                        let r2 = Path(ellipseIn: CGRect(x: -w/3, y: -w/3, width: w/1.5, height: w/1.5)).applying(transform)
                        ctx.fill(r2, with: .color(accent.opacity(0.85)))
                    }
                }
            }
        }
    }

    private struct RandomNumberGeneratorWithSeed: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { self.state = seed &* 0x9E3779B97F4A7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
    private func random(_ rng: inout RandomNumberGeneratorWithSeed) -> Double {
        Double(rng.next() % UInt64.max) / Double(UInt64.max)
    }
}

#Preview {
    ContentView()
}

