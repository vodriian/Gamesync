import GameSyncCore
import SwiftUI

/// Adaptive Light/Dark "Vibe Stage" for macOS Play now:
/// ambient cover-art aura, interactive 3-card fan, unobstructed hero spotlight + CTA,
/// and a floating 4-cell Quick-Dock with native macOS menus plus a Tune popover.
struct PlayNowView: View {
    @Bindable var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private enum DockPopoverKind: Hashable {
        case device, time, energy, vibe
    }

    @State private var focusedIndex = 0
    @State private var hoveredCardID: UUID?
    @State private var showTunePopover = false
    @State private var activeDockPopover: DockPopoverKind?
    @State private var hoveredDockCell: DockPopoverKind?

    private var isDark: Bool { colorScheme == .dark }
    private var motionDisabled: Bool { store.reduceMotionOverride || systemReduceMotion }

    private var stageBackground: Color {
        isDark
            ? Color(red: 0.062, green: 0.070, blue: 0.094)
            : Color(red: 0.968, green: 0.964, blue: 0.950)
    }

    private var hasExtraFilters: Bool {
        store.playNowRequest.brainDead
            || store.playNowRequest.favoritesOnly
            || store.playNowRequest.scope != .all
            || !store.playNowRequest.excludedGameIDs.isEmpty
    }

    var body: some View {
        let selection = store.playNowSelection
        let picks = selection.picks
        let safeIndex = picks.isEmpty ? 0 : min(focusedIndex, picks.count - 1)
        let focusedPick = picks.isEmpty ? nil : picks[safeIndex]
        let aura = CoverImageCache.shared.auraColor(for: focusedPick?.game.coverResource)

        GeometryReader { geo in
            let compactHeight = geo.size.height < 640
            let fanHeight = min(352, max(224, geo.size.height * (compactHeight ? 0.40 : 0.44)))
            let heroWidth = min(232, fanHeight * 0.66)

            ZStack {
                stageBackground
                    .ignoresSafeArea()

                // Ambient cover-art aura smoothly adapts to the focused pick in both Light and Dark mode.
                RadialGradient(
                    colors: [
                        aura.opacity(isDark ? 0.36 : 0.20),
                        aura.opacity(isDark ? 0.13 : 0.06),
                        .clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.36),
                    startRadius: 24,
                    endRadius: max(geo.size.width * 0.55, 340)
                )
                .ignoresSafeArea()
                .animation(motionDisabled ? nil : .easeInOut(duration: 0.45), value: focusedPick?.id)

                VStack(spacing: 0) {
                    if let session = store.activeSession {
                        activeSessionBanner(session)
                            .frame(maxWidth: 640)
                            .padding(.top, 14)
                            .padding(.horizontal, 28)
                    }

                    Spacer(minLength: compactHeight ? 12 : 24)

                    if let pick = focusedPick {
                        ZStack {
                            symmetricFan(
                                picks: picks,
                                focusedIndex: safeIndex,
                                heroWidth: heroWidth,
                                aura: aura
                            )
                            .frame(height: fanHeight)

                            if picks.count > 1 {
                                fanNavigationArrows(count: picks.count)
                                    .frame(maxWidth: max(heroWidth * 2.55, 560))
                            }
                        }

                        Spacer(minLength: compactHeight ? 14 : 22)

                        heroInfoBlock(pick: pick, rank: safeIndex + 1, aura: aura)
                            .frame(maxWidth: 560)
                            .padding(.horizontal, 28)

                        Spacer(minLength: compactHeight ? 14 : 20)

                        heroActionsRow(pick: pick, aura: aura)
                    } else {
                        explainedEmptyState(selection: selection)
                            .frame(maxWidth: 520)
                            .padding(.horizontal, 28)
                    }

                    Spacer(minLength: compactHeight ? 16 : 24)

                    quickDock
                        .frame(maxWidth: 620)
                        .padding(.horizontal, 24)
                        .padding(.bottom, compactHeight ? 18 : 26)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: picks.map(\.id)) { _, _ in
            focusedIndex = 0
        }
        .toolbar {
            ToolbarTitleItem {
                Text("Play now")
                    .font(.system(size: 14, weight: .semibold))
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if picks.count > 1 {
                    Button {
                        cycleFocus(by: 1, count: picks.count)
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .help("Show next matching game")
                }

                Button {
                    showTunePopover.toggle()
                } label: {
                    Label("Tune", systemImage: hasExtraFilters ? "slider.horizontal.3" : "slider.horizontal.3")
                        .symbolVariant(hasExtraFilters ? .circle.fill : .none)
                }
                .help("Autopilot, scope, and favorites")
                .popover(isPresented: $showTunePopover, arrowEdge: .bottom) {
                    tunePopoverContent
                }
            }
        }
    }

    // MARK: - Symmetric 3-Card Fan

    private func symmetricFan(
        picks: [PlayNowPick],
        focusedIndex: Int,
        heroWidth: CGFloat,
        aura: Color
    ) -> some View {
        let sideOffset = heroWidth * 0.54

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
        let isHovered = hoveredCardID == pick.game.id
        let cardCorner: CGFloat = isCenter ? 20 : 16
        let borderColor = isCenter
            ? aura.opacity(isDark ? 0.55 : 0.36)
            : Color.primary.opacity(isDark ? 0.18 : 0.10)
        let shadowOpacity: Double = isCenter
            ? (isDark ? 0.56 : 0.22)
            : (isDark ? 0.34 : 0.12)
        let xOffset = CGFloat(slot) * sideOffset
        let tiltDegrees = Double(slot) * 7.5
        let scale: CGFloat = isCenter ? (isHovered ? 1.025 : 1.0) : (isHovered ? 0.85 : 0.81)

        return Button {
            if isCenter {
                store.openGame(pick.game.id)
            } else {
                withAnimation(motionDisabled ? .none : .spring(duration: 0.34, bounce: 0.16)) {
                    self.focusedIndex = idx
                }
            }
        } label: {
            GameCoverArtwork(
                title: pick.game.title,
                coverResource: pick.game.coverResource,
                cornerRadius: cardCorner,
                maxPixelSize: isCenter ? 760 : 420
            )
            .frame(width: heroWidth)
            .overlay {
                RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                    .fill(Color.black.opacity(isCenter ? 0 : (isHovered ? 0.04 : (isDark ? 0.24 : 0.10))))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isCenter ? 1.5 : 0.85)
            }
            .shadow(
                color: .black.opacity(shadowOpacity),
                radius: isCenter ? 28 : 14,
                y: isCenter ? 14 : 7
            )
        }
        .buttonStyle(OpaqueCardButtonStyle(reduceMotion: motionDisabled))
        .onHover { hovering in
            withAnimation(motionDisabled ? nil : .snappy(duration: 0.18)) {
                hoveredCardID = hovering ? pick.game.id : (hoveredCardID == pick.game.id ? nil : hoveredCardID)
            }
        }
        .contextMenu {
            Button {
                store.openGame(pick.game.id)
            } label: {
                Label("Inspect game", systemImage: "info.circle")
            }
            Button {
                store.openGame(pick.game.id, tab: .playNow)
            } label: {
                Label("Edit Play now profile…", systemImage: "slider.horizontal.3")
            }
            Divider()
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    store.skipPlayNowGame(pick.game.id)
                }
            } label: {
                Label("Skip for now", systemImage: "xmark.circle")
            }
            Button(role: .destructive) {
                withAnimation(.snappy(duration: 0.22)) {
                    store.setPlayNowExcluded(true, for: pick.game.id)
                }
            } label: {
                Label("Exclude from Play now", systemImage: "eye.slash")
            }
        }
        .scaleEffect(scale)
        .offset(x: xOffset, y: isCenter ? (isHovered ? -4 : 0) : 16)
        .rotationEffect(.degrees(tiltDegrees))
        .zIndex(isCenter ? 10 : Double(5 - abs(slot)))
    }

    private func fanNavigationArrows(count: Int) -> some View {
        HStack {
            Button {
                cycleFocus(by: -1, count: count)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .background(
                        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                        in: Circle()
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                    }
            }
            .buttonStyle(.plain)
            .help("Previous match")

            Spacer()

            Button {
                cycleFocus(by: 1, count: count)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .background(
                        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                        in: Circle()
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                    }
            }
            .buttonStyle(.plain)
            .help("Next match")
        }
        .padding(.horizontal, 16)
    }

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
        }
    }

    // MARK: - Hero Info & Actions

    private func heroInfoBlock(pick: PlayNowPick, rank: Int, aura: Color) -> some View {
        let activityBadge = store.playNowRequest.activity?.label ?? pick.game.personal.tags.first
        let badgeParts = ["#\(rank) MATCH", pick.sessionLabel, activityBadge].compactMap { $0 }
        let activeDevices = store.definitions.devices.filter { pick.game.associatedDeviceIDs.contains($0.id) }
        let deviceText = activeDevices.isEmpty ? nil : activeDevices.map(\.name).joined(separator: " · ")
        let cleanReason = pick.reason.trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        return VStack(spacing: 8) {
            Text(badgeParts.joined(separator: "  ·  "))
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(isDark ? aura.opacity(0.95) : Color.primary.opacity(0.78))
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(
                    aura.opacity(isDark ? 0.22 : 0.14),
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(aura.opacity(isDark ? 0.46 : 0.28), lineWidth: 0.75)
                }

            Text(pick.game.title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Group {
                if let deviceText {
                    Text("\(cleanReason) · \(deviceText)")
                } else {
                    Text(cleanReason)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
        }
    }

    private func heroActionsRow(pick: PlayNowPick, aura: Color) -> some View {
        let budget = store.playNowRequest.timeBudget
        let primaryLabel = budget == .unlimited ? "Start Session" : "Start \(budget.label) Run"

        return HStack(spacing: 10) {
            Button {
                store.startSession(for: pick.game)
            } label: {
                Label(primaryLabel, systemImage: "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isDark ? Color(red: 0.06, green: 0.07, blue: 0.09) : Color.white)
                    .padding(.horizontal, 24)
                    .frame(height: 44)
                    .background(
                        isDark ? Color(red: 0.96, green: 0.965, blue: 0.98) : Color(red: 0.09, green: 0.095, blue: 0.11),
                        in: Capsule()
                    )
                    .shadow(
                        color: isDark ? aura.opacity(0.30) : Color.black.opacity(0.16),
                        radius: isDark ? 18 : 12,
                        y: 6
                    )
            }
            .buttonStyle(.plain)

            if store.isInstalledLocally(pick.game) {
                Button {
                    store.launchInSteam(pick.game)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(
                            isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                            in: Circle()
                        )
                        .overlay {
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                        }
                }
                .buttonStyle(.plain)
                .help("Launch in Steam")
            }

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    store.skipPlayNowGame(pick.game.id)
                }
            } label: {
                Text("Not now")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(
                        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                    }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 4-Cell Adaptive Desktop Filter Dock (Custom SwiftUI Popovers)

    private var quickDock: some View {
        let selectedDevice = store.playNowRequest.deviceID.flatMap { store.definitions.device(for: $0) }
        let deviceName = selectedDevice?.name ?? "Any device"
        let deviceActive = selectedDevice != nil

        let timeActive = store.playNowRequest.timeBudget != .unlimited
        let timeLabel = store.playNowRequest.timeBudget == .unlimited ? "No limit" : store.playNowRequest.timeBudget.label

        let energyTitle = store.playNowRequest.brainDead ? "Autopilot" : "Energy"
        let energyLabel = store.playNowRequest.brainDead ? "Chill" : store.playNowRequest.energy.label
        let energyActive = store.playNowRequest.brainDead || store.playNowRequest.energy != .medium
        let energyAccent: Color = store.playNowRequest.brainDead
            ? Color.purple
            : (isDark ? Color(red: 0.24, green: 0.82, blue: 0.51) : Color(red: 0.11, green: 0.60, blue: 0.35))

        let selectedActivity = store.playNowRequest.activity
        let vibeLabel = selectedActivity?.label ?? "Anything"
        let vibeActive = selectedActivity != nil

        return HStack(spacing: 4) {
            dockCellButton(
                kind: .device,
                title: "Device",
                value: deviceName,
                symbol: selectedDevice?.symbolName ?? "square.grid.2x2",
                accent: isDark ? Color(red: 0.32, green: 0.65, blue: 1.0) : Color(red: 0.0, green: 0.45, blue: 0.92),
                isActive: deviceActive
            )
            .popover(isPresented: dockPopoverBinding(.device), arrowEdge: .top) {
                dockPopoverList(title: "Device") {
                    dockOptionRow("Any device", symbol: "square.grid.2x2", selected: store.playNowRequest.deviceID == nil) {
                        store.playNowRequest.deviceID = nil
                        activeDockPopover = nil
                    }
                    Divider().padding(.vertical, 2)
                    ForEach(store.definitions.devices) { device in
                        dockOptionRow(device.name, symbol: device.symbolName, selected: store.playNowRequest.deviceID == device.id) {
                            store.playNowRequest.deviceID = device.id
                            activeDockPopover = nil
                        }
                    }
                }
            }

            dockDivider

            dockCellButton(
                kind: .time,
                title: "Time",
                value: timeLabel,
                symbol: "clock",
                accent: isDark ? Color(red: 1.0, green: 0.48, blue: 0.36) : Color(red: 0.88, green: 0.29, blue: 0.16),
                isActive: timeActive
            )
            .popover(isPresented: dockPopoverBinding(.time), arrowEdge: .top) {
                dockPopoverList(title: "Time available") {
                    ForEach(PlayTimeBudget.allCases) { budget in
                        dockOptionRow(budget.label, symbol: "clock", selected: store.playNowRequest.timeBudget == budget) {
                            store.playNowRequest.timeBudget = budget
                            activeDockPopover = nil
                        }
                    }
                }
            }

            dockDivider

            dockCellButton(
                kind: .energy,
                title: energyTitle,
                value: energyLabel,
                symbol: store.playNowRequest.brainDead ? "wind" : "bolt.fill",
                accent: energyAccent,
                isActive: energyActive
            )
            .popover(isPresented: dockPopoverBinding(.energy), arrowEdge: .top) {
                dockPopoverList(title: "Energy") {
                    ForEach(PlayEffort.allCases, id: \.self) { effort in
                        dockOptionRow(
                            effort.label,
                            symbol: "bolt.fill",
                            selected: !store.playNowRequest.brainDead && store.playNowRequest.energy == effort
                        ) {
                            store.playNowRequest.brainDead = false
                            store.playNowRequest.energy = effort
                            activeDockPopover = nil
                        }
                    }
                    Divider().padding(.vertical, 2)
                    dockOptionRow("Autopilot (Chill)", symbol: "wind", selected: store.playNowRequest.brainDead) {
                        store.playNowRequest.brainDead.toggle()
                        activeDockPopover = nil
                    }
                }
            }

            dockDivider

            dockCellButton(
                kind: .vibe,
                title: "Vibe",
                value: vibeLabel,
                symbol: selectedActivity?.symbolName ?? "sparkles",
                accent: isDark ? Color(red: 1.0, green: 0.80, blue: 0.36) : Color(red: 0.82, green: 0.54, blue: 0.05),
                isActive: vibeActive
            )
            .popover(isPresented: dockPopoverBinding(.vibe), arrowEdge: .top) {
                dockPopoverList(title: "Activity") {
                    dockOptionRow("Anything", symbol: "sparkles", selected: store.playNowRequest.activity == nil) {
                        store.playNowRequest.activity = nil
                        activeDockPopover = nil
                    }
                    Divider().padding(.vertical, 2)
                    ForEach(PlayActivity.allCases) { activity in
                        dockOptionRow(activity.label, symbol: activity.symbolName, selected: store.playNowRequest.activity == activity) {
                            store.playNowRequest.activity = activity
                            activeDockPopover = nil
                        }
                    }
                }
            }
        }
        .padding(5)
        .frame(height: 62)
        .background(
            isDark
                ? Color(red: 0.11, green: 0.125, blue: 0.17).opacity(0.92)
                : Color.white.opacity(0.94),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: 0.85
                )
        }
        .shadow(
            color: .black.opacity(isDark ? 0.36 : 0.08),
            radius: isDark ? 22 : 16,
            y: 7
        )
    }

    private func dockPopoverBinding(_ kind: DockPopoverKind) -> Binding<Bool> {
        Binding(
            get: { activeDockPopover == kind },
            set: { isPresented in
                if !isPresented && activeDockPopover == kind {
                    activeDockPopover = nil
                }
            }
        )
    }

    private func dockCellButton(
        kind: DockPopoverKind,
        title: String,
        value: String,
        symbol: String,
        accent: Color,
        isActive: Bool
    ) -> some View {
        let isHovered = hoveredDockCell == kind
        let isOpen = activeDockPopover == kind

        return Button {
            withAnimation(.snappy(duration: 0.16)) {
                activeDockPopover = isOpen ? nil : kind
            }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(isActive ? accent.opacity(isDark ? 0.22 : 0.14) : Color.primary.opacity(isDark ? 0.09 : 0.055))
                        .frame(width: 28, height: 28)
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isActive ? accent : Color.secondary)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(value)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }

                Spacer(minLength: 2)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isHovered || isOpen ? Color.secondary : Color.secondary.opacity(0.45))
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                (isHovered || isOpen) ? Color.primary.opacity(isDark ? 0.09 : 0.055) : Color.clear,
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoveredDockCell = hovering ? kind : (hoveredDockCell == kind ? nil : hoveredDockCell)
            }
        }
    }

    private func dockPopoverList<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 4)

            content()
        }
        .padding(8)
        .frame(minWidth: 184)
    }

    private func dockOptionRow(
        _ title: String,
        symbol: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.18)) {
                action()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                Spacer(minLength: 12)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                selected ? Color.accentColor.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var dockDivider: some View {
        Rectangle()
            .fill(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
            .frame(width: 1, height: 28)
    }

    // MARK: - Tune Popover

    private var tunePopoverContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tune recommendations")
                .font(.headline)

            Toggle("Autopilot (easy to pick up)", isOn: $store.playNowRequest.brainDead)
                .toggleStyle(.switch)

            Toggle("Favorites only", isOn: $store.playNowRequest.favoritesOnly)
                .toggleStyle(.switch)

            VStack(alignment: .leading, spacing: 6) {
                Text("Scope")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Scope", selection: $store.playNowRequest.scope) {
                    ForEach(PlayNowScope.allCases) { scope in
                        Text(scope.label).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if !store.playNowRequest.excludedGameIDs.isEmpty {
                Divider()
                Button("Show skipped games (\(store.playNowRequest.excludedGameIDs.count))") {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.resetPlayNowSkips()
                    }
                }
            }

            Divider()

            HStack {
                Button("Reset Filters") {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.playNowRequest = PlayNowRequest()
                    }
                }
                Spacer()
                Button("Done") {
                    showTunePopover = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    // MARK: - Active Session & Empty State

    private func activeSessionBanner(_ session: ActivePlaySession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Playing \(session.gameTitle)")
                            .font(.subheadline.weight(.semibold))
                        Text(session.targetSummary(at: context.date))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Details") {
                        store.openGame(session.gameID)
                    }
                    .controlSize(.small)

                    Button("End Session") {
                        store.stopSession()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if let progress = session.progress(at: context.date) {
                    ProgressView(value: progress, total: 1.0)
                        .tint(progress >= 1.0 ? .green : Color.accentColor)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1)
            }
        }
    }

    private func explainedEmptyState(selection: PlayNowSelection) -> some View {
        let reasons = selection.actionableRejections.prefix(3)
        let explanation = reasons.isEmpty
            ? "No eligible games match the current filters."
            : reasons.map { "\($0.count) \($0.reason.label.lowercased())" }.joined(separator: " · ")

        return VStack(spacing: 14) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.secondary)

            Text("No games fit right now")
                .font(.title3.weight(.semibold))

            Text(explanation)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 8) {
                if store.playNowRequest.timeBudget != .unlimited {
                    Button("Remove time limit") {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.playNowRequest.timeBudget = .unlimited
                        }
                    }
                }
                if store.playNowRequest.brainDead {
                    Button("Turn off Autopilot") {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.playNowRequest.brainDead = false
                        }
                    }
                }
                if store.playNowRequest.deviceID != nil {
                    Button("Any device") {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.playNowRequest.deviceID = nil
                        }
                    }
                }
                if store.playNowRequest.activity != nil {
                    Button("Any vibe") {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.playNowRequest.activity = nil
                        }
                    }
                }
                Button("Reset All") {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.playNowRequest = PlayNowRequest()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }
}

/// Tactile press-scale button style that never fades opacity so stacked fan cards stay completely opaque on press.
private struct OpaqueCardButtonStyle: ButtonStyle {
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: configuration.isPressed)
    }
}
