import GameSyncCore
import SwiftUI

/// Adaptive Light/Dark "Vibe Stage" for Play now:
/// ambient cover-art aura, symmetric 3-card fan with swipe/tap focus,
/// unobstructed hero metadata + CTA, and a 4-cell quick-dock above the tab bar.
struct IOSPlayNowView: View {
    @Bindable var store: IOSAppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    @State private var gyro = CardGyroObserver()
    @State private var focusedIndex = 0
    @State private var dragOffset: CGFloat = 0
    @State private var hapticCounter = 0
    @State private var showTuneSheet = false
    #if DEBUG
    @State private var dataMode: PlayNowDataMode = .demo
    @State private var showDebugBar = false
    #endif

    private var isDark: Bool { colorScheme == .dark }
    private var motionDisabled: Bool { store.reduceMotionOverride || systemReduceMotion }

    private var resolved: (definitions: LibraryDefinitions, selection: PlayNowSelection) {
        #if DEBUG
        return PlayNowBreakFixtures.resolve(mode: dataMode, store: store)
        #else
        return (store.definitions, store.playNowSelection)
        #endif
    }

    private var stageBackground: Color {
        isDark
            ? Color(red: 0.055, green: 0.063, blue: 0.086)
            : Color(red: 0.965, green: 0.961, blue: 0.945)
    }

    var body: some View {
        let current = resolved
        let picks = current.selection.picks
        let safeIndex = picks.isEmpty ? 0 : min(focusedIndex, picks.count - 1)
        let focusedPick = picks.isEmpty ? nil : picks[safeIndex]
        let aura = IOSCoverCache.shared.auraColor(for: focusedPick?.game.coverResource)

        NavigationStack {
            GeometryReader { geo in
                let compact = geo.size.height < 640
                let fanHeight = min(334, max(210, geo.size.height * (compact ? 0.39 : 0.44)))
                let heroWidth = min(216, fanHeight * 0.65)

                ZStack {
                    stageBackground
                        .ignoresSafeArea()

                    // Ambient cover-art aura adapts smoothly to both Light and Dark mode.
                    RadialGradient(
                        colors: [
                            aura.opacity(isDark ? 0.38 : 0.22),
                            aura.opacity(isDark ? 0.14 : 0.07),
                            .clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.34),
                        startRadius: 16,
                        endRadius: max(geo.size.width * 0.72, 260)
                    )
                    .ignoresSafeArea()
                    .animation(motionDisabled ? nil : .easeInOut(duration: 0.45), value: focusedPick?.id)

                    VStack(spacing: 0) {
                        stageHeader(picks: picks, currentPick: focusedPick)
                            .padding(.horizontal, 22)
                            .padding(.top, 8)

                        if let session = store.activeSession {
                            activeSessionStrip(session)
                                .padding(.horizontal, 22)
                                .padding(.top, 10)
                        }

                        Spacer(minLength: compact ? 8 : 14)

                        if let pick = focusedPick {
                            symmetricFan(
                                picks: picks,
                                focusedIndex: safeIndex,
                                heroWidth: heroWidth,
                                aura: aura
                            )
                            .frame(height: fanHeight)

                            Spacer(minLength: compact ? 10 : 18)

                            heroInfoBlock(
                                pick: pick,
                                rank: safeIndex + 1,
                                definitions: current.definitions,
                                aura: aura
                            )
                            .padding(.horizontal, 24)

                            Spacer(minLength: compact ? 14 : 20)

                            primaryStartButton(pick: pick, aura: aura)
                        } else {
                            PlayNowEmptyCard(
                                selection: current.selection,
                                store: store,
                                onHaptic: { hapticCounter += 1 }
                            )
                            .padding(.horizontal, 24)
                        }

                        Spacer(minLength: compact ? 14 : 20)

                        quickDock(definitions: current.definitions)
                            .padding(.horizontal, 20)
                            .padding(.bottom, compact ? 10 : 16)

                        #if DEBUG
                        if showDebugBar {
                            devBreakBar
                        }
                        #endif
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.selection, trigger: hapticCounter)
            .sheet(isPresented: $showTuneSheet) {
                PlayNowTuneSheet(store: store, definitions: current.definitions)
            }
            .onChange(of: picks.map(\.id)) { _, _ in
                focusedIndex = 0
                dragOffset = 0
            }
            .onAppear {
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                if let dataArg = args.first(where: { $0.hasPrefix("--playnow-data=") }) {
                    let value = String(dataArg.dropFirst("--playnow-data=".count))
                    if let parsed = PlayNowDataMode(rawValue: value) {
                        dataMode = parsed
                    }
                }
                if args.contains("--playnow-debug-bar") {
                    showDebugBar = true
                }
                #endif
                if !motionDisabled {
                    gyro.start()
                }
            }
            .onDisappear {
                gyro.stop()
            }
        }
    }

    // MARK: - Header

    private func stageHeader(picks: [PlayNowPick], currentPick: PlayNowPick?) -> some View {
        let hasExtraFilters = store.playNowRequest.brainDead
            || store.playNowRequest.favoritesOnly
            || store.playNowRequest.scope != .all

        return HStack(spacing: 10) {
            Text("Play now")
                .font(.system(size: 30, weight: .bold, design: .default))
                .foregroundStyle(.primary)

            Spacer()

            if picks.count > 1 {
                Button {
                    hapticCounter += 1
                    cycleFocus(by: 1, count: picks.count)
                } label: {
                    Text("Shuffle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.primary.opacity(isDark ? 0.16 : 0.08), lineWidth: 0.75)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shuffle to next match")
            } else if let currentPick {
                Button {
                    hapticCounter += 1
                    withAnimation(.snappy(duration: 0.22)) {
                        store.skipPlayNowGame(currentPick.game.id)
                    }
                } label: {
                    Text("Not now")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                hapticCounter += 1
                showTuneSheet = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(hasExtraFilters ? (isDark ? Color.black : Color.white) : Color.primary)
                        .frame(width: 34, height: 34)
                        .background(
                            hasExtraFilters
                                ? (isDark ? Color.white : Color(red: 0.086, green: 0.090, blue: 0.102))
                                : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)),
                            in: Circle()
                        )
                        .overlay {
                            Circle()
                                .strokeBorder(Color.primary.opacity(isDark ? 0.16 : 0.08), lineWidth: 0.75)
                        }

                    if hasExtraFilters {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 8, height: 8)
                            .offset(x: 1, y: -1)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tune Play now filters")
        }
    }

    // MARK: - Symmetric 3-Card Fan

    private func symmetricFan(
        picks: [PlayNowPick],
        focusedIndex: Int,
        heroWidth: CGFloat,
        aura: Color
    ) -> some View {
        let sideOffset = heroWidth * 0.37

        return ZStack {
            ForEach(Array(picks.enumerated()), id: \.element.id) { idx, pick in
                let slot = fanSlot(for: idx, focused: focusedIndex, count: picks.count)
                fanCard(
                    pick: pick,
                    idx: idx,
                    slot: slot,
                    heroWidth: heroWidth,
                    sideOffset: sideOffset,
                    aura: aura
                )
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    guard picks.count > 1 else { return }
                    dragOffset = value.translation.width * 0.65
                }
                .onEnded { value in
                    guard picks.count > 1 else {
                        dragOffset = 0
                        return
                    }
                    let projected = value.predictedEndTranslation.width
                    if value.translation.width < -52 || projected < -120 {
                        hapticCounter += 1
                        cycleFocus(by: 1, count: picks.count)
                    } else if value.translation.width > 52 || projected > 120 {
                        hapticCounter += 1
                        cycleFocus(by: -1, count: picks.count)
                    } else {
                        withAnimation(motionDisabled ? .none : .spring(duration: 0.28, bounce: 0.2)) {
                            dragOffset = 0
                        }
                    }
                }
        )
    }

    private func fanCard(
        pick: PlayNowPick,
        idx: Int,
        slot: Int,
        heroWidth: CGFloat,
        sideOffset: CGFloat,
        aura: Color
    ) -> some View {
        let isCenter = slot == 0
        let cardCorner: CGFloat = isCenter ? 24 : 20
        let hasGyroTilt = !motionDisabled && (abs(gyro.yaw) > 0.01 || abs(gyro.pitch) > 0.01)
        let borderColor = isCenter
            ? aura.opacity(isDark ? 0.55 : 0.35)
            : Color.primary.opacity(isDark ? 0.18 : 0.10)
        let shadowOpacity: Double = isCenter
            ? (isDark ? 0.58 : 0.24)
            : (isDark ? 0.35 : 0.12)
        let xOffset = CGFloat(slot) * sideOffset + (isCenter ? dragOffset : dragOffset * 0.18)
        let tiltDegrees = Double(slot) * 8.0 + (isCenter ? Double(dragOffset) / 28.0 : 0)

        return Button {
            if isCenter {
                store.openedGameID = pick.game.id
            } else {
                hapticCounter += 1
                withAnimation(motionDisabled ? .none : .spring(duration: 0.34, bounce: 0.16)) {
                    self.focusedIndex = idx
                    dragOffset = 0
                }
            }
        } label: {
            IOSCoverArtwork(
                title: pick.game.title,
                coverResource: pick.game.coverResource,
                cornerRadius: cardCorner,
                maxPixelSize: isCenter ? 760 : 420,
                showsFallbackTitle: !isCenter
            )
            .frame(width: heroWidth)
            .overlay {
                if isCenter && hasGyroTilt {
                    IOSCardClearCoatOverlay(
                        yaw: Float(gyro.yaw),
                        pitch: Float(gyro.pitch),
                        cornerRadius: Float(cardCorner),
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                    .fill(Color.black.opacity(isCenter ? 0 : (isDark ? 0.24 : 0.10)))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isCenter ? 1.5 : 0.75)
            }
            .shadow(
                color: .black.opacity(shadowOpacity),
                radius: isCenter ? 26 : 12,
                y: isCenter ? 14 : 6
            )
        }
        .buttonStyle(IOSOpaqueCardButtonStyle(reduceMotion: motionDisabled))
        .contextMenu {
            Button {
                store.openedGameID = pick.game.id
            } label: {
                Label("Inspect game", systemImage: "info.circle")
            }
            Button(role: .destructive) {
                hapticCounter += 1
                withAnimation(.snappy(duration: 0.22)) {
                    store.skipPlayNowGame(pick.game.id)
                }
            } label: {
                Label("Skip for now", systemImage: "xmark.circle")
            }
        }
        .scaleEffect(isCenter ? 1.0 : 0.80)
        .offset(x: xOffset, y: isCenter ? 0 : 18)
        .rotationEffect(.degrees(tiltDegrees))
        .zIndex(isCenter ? 10 : Double(5 - abs(slot)))
    }

    /// Maps indices symmetrically around the focused hero (`-1, 0, +1`) so 3 picks
    /// fan balanced left/center/right instead of leaning off to one side.
    private func fanSlot(for index: Int, focused: Int, count: Int) -> Int {
        guard count > 1 else { return 0 }
        let raw = (index - focused + count) % count
        if raw == 0 { return 0 }
        if count == 2 { return 1 }
        if raw == 1 { return 1 }
        if raw == count - 1 { return -1 }
        return raw
    }

    private func cycleFocus(by delta: Int, count: Int) {
        guard count > 1 else { return }
        withAnimation(motionDisabled ? .none : .spring(duration: 0.34, bounce: 0.16)) {
            focusedIndex = (focusedIndex + delta + count) % count
            dragOffset = 0
        }
    }

    // MARK: - Hero Info & CTA

    private func heroInfoBlock(
        pick: PlayNowPick,
        rank: Int,
        definitions: LibraryDefinitions,
        aura: Color
    ) -> some View {
        let activityBadge = store.playNowRequest.activity?.label
            ?? pick.game.personal.tags.first
        let badgeParts = ["#\(rank) MATCH", pick.sessionLabel, activityBadge].compactMap { $0 }
        let deviceName = pick.game.personal.activeDeviceID.flatMap { definitions.device(for: $0)?.name }

        let cleanReason = pick.reason.trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        return VStack(spacing: 8) {
            Text(badgeParts.joined(separator: "  ·  "))
                .font(.caption.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isDark ? aura.opacity(0.95) : Color.primary.opacity(0.78))
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(
                    aura.opacity(isDark ? 0.22 : 0.15),
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(aura.opacity(isDark ? 0.48 : 0.30), lineWidth: 0.75)
                }

            Text(pick.game.title)
                .font(.system(size: 27, weight: .bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Group {
                if let deviceName {
                    Text("\(cleanReason) · \(deviceName)")
                } else {
                    Text(cleanReason)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
        }
    }

    private func primaryStartButton(pick: PlayNowPick, aura: Color) -> some View {
        let budget = store.playNowRequest.timeBudget
        let label = budget == .unlimited ? "Start Session" : "Start \(budget.shortDockLabel) Run"

        return Button {
            hapticCounter += 1
            store.startSession(for: pick.game)
        } label: {
            Label(label, systemImage: "play.fill")
                .font(.headline)
                .foregroundStyle(isDark ? Color(red: 0.055, green: 0.063, blue: 0.086) : Color.white)
                .frame(width: 244, height: 52)
                .background(
                    isDark ? Color(red: 0.96, green: 0.965, blue: 0.98) : Color(red: 0.086, green: 0.090, blue: 0.102),
                    in: Capsule()
                )
                .shadow(
                    color: isDark ? aura.opacity(0.32) : Color.black.opacity(0.18),
                    radius: isDark ? 20 : 14,
                    y: 8
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4-Cell Adaptive Quick-Dock

    private func quickDock(definitions: LibraryDefinitions) -> some View {
        let deviceName = store.playNowRequest.deviceID
            .flatMap { definitions.device(for: $0)?.shortDockName } ?? "Any"
        let timeLabel = store.playNowRequest.timeBudget.shortDockLabel
        let energyTag = store.playNowRequest.brainDead ? "AUTO" : "ENERGY"
        let energyLabel = store.playNowRequest.brainDead ? "Chill" : store.playNowRequest.energy.shortDockLabel
        let energyAccent: Color = store.playNowRequest.brainDead
            ? Color.purple
            : (isDark ? Color(red: 0.24, green: 0.82, blue: 0.51) : Color(red: 0.11, green: 0.60, blue: 0.35))
        let vibeLabel = store.playNowRequest.activity?.label ?? "Any"

        return HStack(spacing: 0) {
            dockCell(
                tag: "DEVICE",
                value: deviceName,
                accent: isDark ? Color(red: 0.30, green: 0.64, blue: 1.0) : Color(red: 0.0, green: 0.45, blue: 0.92)
            ) {
                hapticCounter += 1
                cycleDevice(definitions: definitions)
            }

            dockDivider

            dockCell(
                tag: "TIME",
                value: timeLabel,
                accent: isDark ? Color(red: 1.0, green: 0.47, blue: 0.35) : Color(red: 0.88, green: 0.29, blue: 0.16)
            ) {
                hapticCounter += 1
                cycleTime()
            }

            dockDivider

            dockCell(
                tag: energyTag,
                value: energyLabel,
                accent: energyAccent
            ) {
                hapticCounter += 1
                cycleEnergy()
            }

            dockDivider

            dockCell(
                tag: "VIBE",
                value: vibeLabel,
                accent: isDark ? Color(red: 1.0, green: 0.82, blue: 0.40) : Color(red: 0.78, green: 0.51, blue: 0.04)
            ) {
                hapticCounter += 1
                cycleActivity()
            }
        }
        .frame(height: 64)
        .background(
            isDark
                ? Color(red: 0.106, green: 0.122, blue: 0.169).opacity(0.88)
                : Color.white.opacity(0.92),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: 1
                )
        }
        .shadow(
            color: .black.opacity(isDark ? 0.36 : 0.08),
            radius: isDark ? 20 : 14,
            y: 6
        )
    }

    private func dockCell(tag: String, value: String, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(tag)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(value)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tag): \(value)")
        .accessibilityHint("Tap to cycle")
    }

    private var dockDivider: some View {
        Rectangle()
            .fill(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
            .frame(width: 1, height: 30)
    }

    // MARK: - Quick-Dock Cycling

    private func cycleDevice(definitions: LibraryDefinitions) {
        let options: [String?] = [nil] + definitions.devices.map { Optional($0.id) }
        let idx = options.firstIndex(of: store.playNowRequest.deviceID) ?? 0
        withAnimation(.snappy(duration: 0.2)) {
            store.playNowRequest.deviceID = options[(idx + 1) % options.count]
        }
    }

    private func cycleTime() {
        let all = PlayTimeBudget.allCases
        let idx = all.firstIndex(of: store.playNowRequest.timeBudget) ?? 0
        withAnimation(.snappy(duration: 0.2)) {
            store.playNowRequest.timeBudget = all[(idx + 1) % all.count]
        }
    }

    private func cycleEnergy() {
        withAnimation(.snappy(duration: 0.2)) {
            if store.playNowRequest.brainDead {
                store.playNowRequest.brainDead = false
                store.playNowRequest.energy = .low
            } else {
                let all = PlayEffort.allCases
                let idx = all.firstIndex(of: store.playNowRequest.energy) ?? 0
                store.playNowRequest.energy = all[(idx + 1) % all.count]
            }
        }
    }

    private func cycleActivity() {
        let options: [PlayActivity?] = [nil] + PlayActivity.allCases.map { Optional($0) }
        let idx = options.firstIndex(of: store.playNowRequest.activity) ?? 0
        withAnimation(.snappy(duration: 0.2)) {
            store.playNowRequest.activity = options[(idx + 1) % options.count]
        }
    }

    // MARK: - Active Session & Debug

    private func activeSessionStrip(_ session: IOSPlaySession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 10) {
                Image(systemName: "hourglass")
                    .foregroundStyle(Color.accentColor)
                Text(session.gameTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(session.formattedElapsed(at: context.date))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.accentColor)
                Button("End") {
                    hapticCounter += 1
                    store.stopSession()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.accentColor.opacity(isDark ? 0.20 : 0.12), in: Capsule())
        }
    }

    #if DEBUG
    private var devBreakBar: some View {
        HStack(spacing: 4) {
            ForEach(PlayNowDataMode.allCases) { mode in
                let selected = dataMode == mode
                Button {
                    dataMode = mode
                } label: {
                    Text(mode.label)
                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selected ? Color(.systemBackground) : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color(.secondarySystemFill), in: Capsule())
        .padding(.bottom, 6)
    }
    #endif
}

private extension PlayTimeBudget {
    var shortDockLabel: String {
        switch self {
        case .minutes15: "15m"
        case .minutes30: "30m"
        case .minutes60: "1h"
        case .minutes90: "90m+"
        case .unlimited: "Any"
        }
    }
}

private extension PlayEffort {
    var shortDockLabel: String {
        switch self {
        case .low: "Low"
        case .medium: "Med"
        case .high: "High"
        }
    }
}

private extension GamingDevice {
    var shortDockName: String {
        if name == "Steam Deck" { return "Deck" }
        if name == "Nintendo Switch 2" { return "Switch 2" }
        if name == "PlayStation 5" { return "PS5" }
        return name
    }
}

/// Tactile press-scale button style that never fades opacity so stacked fan cards stay completely opaque on press.
private struct IOSOpaqueCardButtonStyle: ButtonStyle {
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: configuration.isPressed)
    }
}
