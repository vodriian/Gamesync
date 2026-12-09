import GameSyncCore
import SwiftUI

struct PlayNowView: View {
    @Bindable var store: AppStore

    var body: some View {
        let selection = store.playNowSelection
        let picks = selection.picks

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let session = store.activeSession {
                    activeSessionBanner(session)
                }

                controlsCard

                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(picks.isEmpty ? "No matches right now" : "Picked for right now")
                            .font(.title3.weight(.semibold))
                        Spacer()
                        if !store.playNowRequest.excludedGameIDs.isEmpty {
                            Button("Show skipped (\(store.playNowRequest.excludedGameIDs.count))") {
                                withAnimation(.snappy(duration: 0.22)) {
                                    store.resetPlayNowSkips()
                                }
                            }
                            .buttonStyle(.link)
                        }
                    }

                    if picks.isEmpty {
                        explainedEmptyState(selection: selection)
                    } else {
                        HStack(alignment: .top, spacing: 24) {
                            ForEach(picks) { pick in
                                PlayNowPickCard(pick: pick, store: store)
                                    .frame(maxWidth: 268)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 26)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("Play now")
                    .font(.system(size: 14, weight: .semibold))
            }
        }
    }

    private func activeSessionBanner(_ session: ActivePlaySession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Playing \(session.gameTitle)")
                            .font(.headline)
                        Text(session.targetSummary(at: context.date))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Open Details") {
                        store.openGame(session.gameID)
                    }

                    Button("End Session") {
                        store.stopSession()
                    }
                    .buttonStyle(.borderedProminent)
                }

                if let progress = session.progress(at: context.date) {
                    ProgressView(value: progress, total: 1.0)
                        .tint(progress >= 1.0 ? .green : Color.accentColor)
                }
            }
            .padding(16)
            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.30), lineWidth: 1)
            }
        }
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Time available")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Time available", selection: $store.playNowRequest.timeBudget) {
                        ForEach(PlayTimeBudget.allCases) { budget in
                            Text(budget.label).tag(budget)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 330)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Energy")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Energy", selection: $store.playNowRequest.energy) {
                        ForEach(PlayEffort.allCases, id: \.self) { effort in
                            Text(effort.label).tag(effort)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 210)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Scope")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Scope", selection: $store.playNowRequest.scope) {
                        ForEach(PlayNowScope.allCases) { scope in
                            Text(scope.label).tag(scope)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Text("Autopilot")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Toggle("Brain dead", isOn: $store.playNowRequest.brainDead)
                        .toggleStyle(.switch)
                }
            }

            if !store.definitions.devices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Device")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            filterPill(title: "Any device", symbol: "square.grid.2x2", isSelected: store.playNowRequest.deviceID == nil) {
                                store.playNowRequest.deviceID = nil
                            }
                            ForEach(store.definitions.devices) { device in
                                filterPill(
                                    title: device.name,
                                    symbol: device.symbolName,
                                    isSelected: store.playNowRequest.deviceID == device.id
                                ) {
                                    store.playNowRequest.deviceID = (store.playNowRequest.deviceID == device.id) ? nil : device.id
                                }
                            }
                            Divider().frame(height: 18)
                            filterPill(
                                title: "Favorites",
                                symbol: "heart.fill",
                                isSelected: store.playNowRequest.favoritesOnly
                            ) {
                                store.playNowRequest.favoritesOnly.toggle()
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Activity (optional)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        filterPill(title: "Anything", symbol: "sparkles", isSelected: store.playNowRequest.activity == nil) {
                            store.playNowRequest.activity = nil
                        }
                        ForEach(PlayActivity.allCases) { activity in
                            filterPill(
                                title: activity.label,
                                symbol: activity.symbolName,
                                isSelected: store.playNowRequest.activity == activity
                            ) {
                                store.playNowRequest.activity = (store.playNowRequest.activity == activity) ? nil : activity
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }

    private func explainedEmptyState(selection: PlayNowSelection) -> some View {
        let reasons = selection.actionableRejections.prefix(3)
        let explanation = reasons.isEmpty
            ? "No eligible games match the current filters."
            : reasons.map { "\($0.count) \($0.reason.label.lowercased())" }.joined(separator: " · ")

        return ContentUnavailableView {
            Label("No games fit right now", systemImage: "slider.horizontal.3")
        } description: {
            Text(explanation)
        } actions: {
            HStack(spacing: 10) {
                if store.playNowRequest.timeBudget != .unlimited {
                    Button("Remove time limit") {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.playNowRequest.timeBudget = .unlimited
                        }
                    }
                }
                if store.playNowRequest.brainDead {
                    Button("Turn off Brain dead") {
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
                    Button("Any activity") {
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
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    private func filterPill(title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.18)) {
                action()
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.06),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}

private struct PlayNowPickCard: View {
    let pick: PlayNowPick
    let store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhysicalGameCardView(
                game: pick.game,
                statusName: store.statusName(for: pick.game.personal.statusID),
                statusColor: store.statusColor(for: pick.game.personal.statusID),
                reduceMotion: store.reduceMotionOverride,
                onOpen: {
                    store.openGame(pick.game.id)
                }
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(pick.sessionLabel)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)

                    if let deviceID = pick.game.personal.activeDeviceID,
                       let device = store.definitions.device(for: deviceID) {
                        Label(device.name, systemImage: device.symbolName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(pick.source.label)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text(pick.reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 34, alignment: .topLeading)

                HStack(spacing: 8) {
                    Button("Start Session") {
                        store.startSession(for: pick.game)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Not now") {
                        withAnimation(.snappy(duration: 0.22)) {
                            store.skipPlayNowGame(pick.game.id)
                        }
                    }

                    Spacer()

                    Menu {
                        Button("Edit Play now profile…") {
                            store.openGame(pick.game.id, tab: .playNow)
                        }
                        Divider()
                        Button("Exclude from Play now", role: .destructive) {
                            withAnimation(.snappy(duration: 0.22)) {
                                store.setPlayNowExcluded(true, for: pick.game.id)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 24)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 4)
        }
    }
}
