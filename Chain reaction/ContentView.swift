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
    var color: Color { self == .red ? .red : .blue }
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

    // Animation support
    struct Traveler: Identifiable, Equatable {
        let id = UUID()
        let from: (Int, Int)
        let to: (Int, Int)
        let owner: Player
        var progress: Double = 0
        static func == (lhs: Traveler, rhs: Traveler) -> Bool {
            lhs.id == rhs.id
        }
    }
    var travelers: [Traveler] = []
    private var waveQueue: [[(Int, Int, Player)]] = []
    private var isResolving = false
    private var lastPlaced: (row: Int, col: Int)? = nil

    init(rows: Int = 6, cols: Int = 8) {
        self.rows = rows
        self.cols = cols
        self.grid = Array(repeating: Array(repeating: Cell(), count: cols), count: rows)
    }

    func reset() {
        grid = Array(repeating: Array(repeating: Cell(), count: cols), count: rows)
        currentPlayer = .red
        winner = nil
        moveCount = 0
        travelers.removeAll()
        waveQueue.removeAll()
        isResolving = false
        lastPlaced = nil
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
        guard winner == nil else { return }
        guard row >= 0 && row < rows && col >= 0 && col < cols else { return }

        let cell = grid[row][col]
        // You can place if empty or already owned
        if let owner = cell.owner, owner != currentPlayer { return }

        // Apply move
        addOrb(owner: currentPlayer, r: row, c: col)
        moveCount += 1
        lastPlaced = (row, col)

        // Build waves and play them
        buildWaves(from: row, col: col, owner: currentPlayer)
        playNextWave()

        // After resolution, winner will be checked at the end of waves
    }

    private func addOrb(owner: Player, r: Int, c: Int) {
        grid[r][c].owner = owner
        grid[r][c].count += 1
    }

    private func popCell(r: Int, c: Int) {
        grid[r][c].count = 0
        grid[r][c].owner = nil
    }

    private func neighbors(of r: Int, _ c: Int) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        if r > 0 { result.append((r - 1, c)) }
        if r < rows - 1 { result.append((r + 1, c)) }
        if c > 0 { result.append((r, c - 1)) }
        if c < cols - 1 { result.append((r, c + 1)) }
        return result
    }

    // Build explosion waves by simulating additions per wave so neighbors can reach capacity later
    private func buildWaves(from r: Int, col c: Int, owner: Player) {
        waveQueue.removeAll()
        travelers.removeAll()
        isResolving = true

        // Work on a shadow copy to simulate counts per wave
        var shadow = grid
        var frontier: [(Int, Int, Player)] = [(r, c, owner)]
        var visited = Set<String>()
        func key(_ r: Int, _ c: Int) -> String { "\(r)-\(c)" }

        while !frontier.isEmpty {
            // Determine which cells in this frontier will explode now
            var exploding: [(Int, Int, Player)] = []
            for (cr, cc, own) in frontier {
                if shadow[cr][cc].count >= capacity(r: cr, c: cc) {
                    exploding.append((cr, cc, own))
                }
            }
            if exploding.isEmpty { break }
            waveQueue.append(exploding)

            // Apply explosions to shadow and build next frontier
            var nextFrontier: [(Int, Int, Player)] = []
            for (cr, cc, own) in exploding {
                // Pop in shadow
                shadow[cr][cc].count = 0
                shadow[cr][cc].owner = nil
                // Distribute exactly one to each neighbor
                for (nr, nc) in neighbors(of: cr, cc) {
                    shadow[nr][nc].owner = own
                    shadow[nr][nc].count += 1
                    // If neighbor reaches or exceeds capacity, consider it for a future explosion
                    if shadow[nr][nc].count >= capacity(r: nr, c: nc) {
                        let k = key(nr, nc)
                        if !visited.contains(k) {
                            nextFrontier.append((nr, nc, own))
                            visited.insert(k)
                        }
                    }
                }
            }
            frontier = nextFrontier
        }
    }

    // Play waves sequentially with traveling orb animations
    private func playNextWave() {
        guard !waveQueue.isEmpty else {
            isResolving = false
            checkWinner()
            if winner == nil {
                currentPlayer = currentPlayer.next
            }
            return
        }
        let wave = waveQueue.removeFirst()

        // Spawn travelers for this wave
        travelers.removeAll()
        for (r, c, own) in wave {
            let neigh = neighbors(of: r, c)
            // Pop the cell now (visual pop occurs via travelers leaving)
            popCell(r: r, c: c)
            for (nr, nc) in neigh {
                travelers.append(Traveler(from: (r, c), to: (nr, nc), owner: own, progress: 0))
            }
        }

        // Animate travelers smoothly
        let travelDuration: Double = 0.18
        // Reset progress to 0
        
        for i in travelers.indices { travelers[i].progress = 0 }
        withAnimation(.easeInOut(duration: travelDuration)) {
            for i in travelers.indices { travelers[i].progress = 1 }
        }
        // Apply arrivals slightly after animation ends
        DispatchQueue.main.asyncAfter(deadline: .now() + travelDuration) {
            for t in self.travelers {
                self.grid[t.to.0][t.to.1].owner = t.owner
                self.grid[t.to.0][t.to.1].count += 1
            }
            self.travelers.removeAll()
            // Continue to next wave immediately for continuous feel
            self.playNextWave()
        }
    }

    // Legacy immediate explosion (unused now)
    private func explodeCell(r: Int, c: Int, owner: Player) {
        popCell(r: r, c: c)
        for (nr, nc) in neighbors(of: r, c) {
            grid[nr][nc].owner = owner
            grid[nr][nc].count += 1
        }
    }

    private func checkWinner() {
        // Win condition: one player has no cells
        var redHas = false
        var blueHas = false

        for r in 0..<rows {
            for c in 0..<cols {
                if let owner = grid[r][c].owner {
                    if owner == .red { redHas = true } else { blueHas = true }
                }
            }
        }

        // Avoid declaring a winner before both players have had a turn
        if moveCount < 2 { return }

        if redHas && !blueHas {
            winner = .red
        } else if blueHas && !redHas {
            winner = .blue
        }
    }
}

// MARK: - View
struct ContentView: View {
    @State private var game = GameState(rows: 10, cols: 8)
    @Namespace private var anim

    var body: some View {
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
        .animation(.spring(response: 0.35, dampingFraction: 0.85, blendDuration: 0.2), value: game.grid)
        .animation(.spring(response: 0.25, dampingFraction: 0.9, blendDuration: 0.1), value: game.currentPlayer)
        .animation(.easeInOut(duration: 0.25), value: game.winner)
        .overlay {
            if let w = game.winner {
                CelebrationOverlay(color: w.color, message: "\(w.name) wins!")
                    .transition(.opacity.combined(with: .scale))
                    .onTapGesture {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                            game.reset()
                        }
                    }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Text("Chain Reaction")
                .font(.system(size: 32, weight: .heavy))
                .foregroundStyle(.primary)
                .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)

            if let winner = game.winner {
                Text("Winner: \(winner.name)")
                    .font(.title2.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(winner.color.opacity(0.6), lineWidth: 1)
                    )
                    .foregroundStyle(winner.color)
                    .shadow(color: winner.color.opacity(0.25), radius: 8, x: 0, y: 3)
                    .transition(.scale.combined(with: .opacity))
            } else {
                HStack(spacing: 10) {
                    Circle()
                        .fill(game.currentPlayer.color)
                        .frame(width: 10, height: 10)
                    Text("\(game.currentPlayer.name)'s turn")
                        .font(.headline.weight(.semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(game.currentPlayer.color.opacity(0.5), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
                .animation(.spring(response: 0.3, dampingFraction: 0.9), value: game.currentPlayer)
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                        removal: .scale.combined(with: .opacity)))
            }
        }
    }

    private var gridView: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 6
            let totalSpacingW = spacing * CGFloat(game.cols - 1)
            let cellSize: CGFloat = floor((proxy.size.width - totalSpacingW) / CGFloat(game.cols))
            let gridWidth: CGFloat = cellSize * CGFloat(game.cols) + totalSpacingW
            let gridHeight: CGFloat = cellSize * CGFloat(game.rows) + spacing * CGFloat(game.rows - 1)

            ZStack(alignment: .topLeading) {
                // Static grid
                VStack(spacing: spacing) {
                    ForEach(0..<game.rows, id: \.self) { r in
                        HStack(spacing: spacing) {
                            ForEach(0..<game.cols, id: \.self) { c in
                                cellView(r, c, cellSize)
                            }
                        }
                    }
                }
                .frame(width: gridWidth, height: gridHeight, alignment: .center)

                // Travelers overlay (compute positions inline to help inference)
                ForEach(game.travelers) { t in
                    Circle()
                        .fill(t.owner.color.gradient)
                        .frame(width: cellSize * 0.28, height: cellSize * 0.28)
                        .position(
                            x: (CGFloat(t.from.1) * (cellSize + spacing)
                                + (CGFloat(t.to.1) - CGFloat(t.from.1)) * (cellSize + spacing) * CGFloat(t.progress))
                                + cellSize * 0.5,
                            y: (CGFloat(t.from.0) * (cellSize + spacing)
                                + (CGFloat(t.to.0) - CGFloat(t.from.0)) * (cellSize + spacing) * CGFloat(t.progress))
                                + cellSize * 0.5
                        )
                }
            }
            .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cellView(_ r: Int, _ c: Int, _ size: CGFloat) -> some View {
        let cell = game.grid[r][c]
        let cap = max(1, game.capacity(r: r, c: c))
        return Button {
            game.placeOrb(at: r, col: c)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.secondary.opacity(0.4), lineWidth: 1)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.thinMaterial))

                // Capacity indicator (dots on the border)
                HStack(spacing: 2) {
                    ForEach(0..<cap, id: \.self) { _ in
                        Circle().fill(.secondary.opacity(0.2)).frame(width: 4, height: 4)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(6)

                orbStack(for: cell, size: size)
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: cell.count)
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: cell.owner)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(game.winner != nil || (cell.owner != nil && cell.owner != game.currentPlayer))
        .accessibilityLabel("Row \(r + 1) Column \(c + 1), \(cell.count) orbs")
    }

    @ViewBuilder
    private func orbStack(for cell: Cell, size: CGFloat) -> some View {
        let color = cell.owner?.color ?? .clear
        switch cell.count {
        case 0:
            EmptyView()
        case 1:
            Circle()
                .fill(color.gradient)
                .frame(width: size * 0.35, height: size * 0.35)
        case 2:
            HStack(spacing: size * 0.05) {
                Circle().fill(color.gradient)
                Circle().fill(color.gradient)
            }
            .frame(width: size * 0.7, height: size * 0.35)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.08))
        default:
            // 3 or more: triangular cluster
            ZStack {
                Circle().fill(color.gradient)
                    .offset(x: -size * 0.12, y: size * 0.08)
                Circle().fill(color.gradient)
                    .offset(x: size * 0.12, y: size * 0.08)
                Circle().fill(color.gradient)
                    .offset(x: 0, y: -size * 0.08)
            }
            .frame(width: size * 0.7, height: size * 0.7)
        }
    }

    private var controls: some View {
        HStack {
            Button(role: .destructive) { game.reset() } label: {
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
        .padding(.top, 8)
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.9), value: configuration.isPressed)
    }
}

private struct CelebrationOverlay: View {
    let color: Color
    let message: String
    @State private var lifetime: Double = 0 // seconds

    var body: some View {
        ZStack {
            // Confetti field
            ConfettiField(color: color)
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

                    var path = Path(roundedRect: CGRect(x: -w/2, y: -h/2, width: w, height: h), cornerRadius: 2)
                    ctx.fill(path.applying(transform), with: .color(color.opacity(0.9)))

                    // Secondary color sprinkle
                    let altColor = color == .red ? Color.orange : Color.cyan
                    if i.isMultiple(of: 3) {
                        let r2 = Path(ellipseIn: CGRect(x: -w/3, y: -w/3, width: w/1.5, height: w/1.5)).applying(transform)
                        ctx.fill(r2, with: .color(altColor.opacity(0.85)))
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

