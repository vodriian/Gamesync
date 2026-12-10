import GameSyncCore
import SwiftUI

struct IOSPlayNowView: View {
    @Bindable var store: IOSAppStore
    @State private var gyro = CardGyroObserver()
    @State private var hapticCounter = 0

    var body: some View {
        let selection = store.playNowSelection
        let picks = selection.picks

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let session = store.activeSession {
                        sessionCard(session)
                    }

                    controlsPanel

                    if picks.isEmpty {
                        emptyState(selection: selection)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Picked for right now")
                                    .font(.title3.weight(.semibold))
                                Spacer()
                                if !store.playNowRequest.excludedGameIDs.isEmpty {
                                    Button("Show skipped") {
                                        store.resetPlayNowSkips()
                                    }
                                    .font(.subheadline)
                                }
                            }

                            ScrollView(.horizontal) {
                                HStack(spacing: 16) {
                                    ForEach(picks) { pick in
                                        pickColumn(pick)
                                            .frame(width: 268)
                                    }
                                }
                                .scrollTargetLayout()
                                .padding(.vertical, 6)
                            }
                            .scrollClipDisabled()
                            .scrollTargetBehavior(.viewAligned)
                            .scrollIndicators(.hidden)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Play now")
            .sensoryFeedback(.selection, trigger: hapticCounter)
            .onAppear {
                if !store.reduceMotionOverride {
                    gyro.start()
                }
            }
            .onDisappear {
                gyro.stop()
            }
        }
    }

    private func sessionCard(_ session: IOSPlaySession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(session.gameTitle, systemImage: "hourglass")
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text(session.formattedElapsed(at: context.date))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                }

                if let progress = session.progress(at: context.date) {
                    ProgressView(value: progress, total: 1.0)
                        .tint(progress >= 1.0 ? .green : Color.accentColor)
                }

                HStack {
                    Button("Details") {
                        store.openedGameID = session.gameID
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("End Session") {
                        hapticCounter += 1
                        store.stopSession()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var controlsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Time")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Time", selection: $store.playNowRequest.timeBudget) {
                    ForEach(PlayTimeBudget.allCases) { budget in
                        Text(budget.label).tag(budget)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: store.playNowRequest.timeBudget) { _, _ in hapticCounter += 1 }
            }

            HStack(spacing: 12) {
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
                    .onChange(of: store.playNowRequest.energy) { _, _ in hapticCounter += 1 }
                }

                VStack(alignment: .trailing, spacing: 6) {
                    Text("Autopilot")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Toggle("Brain dead", isOn: $store.playNowRequest.brainDead)
                        .labelsHidden()
                        .onChange(of: store.playNowRequest.brainDead) { _, _ in hapticCounter += 1 }
                }
            }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    pill(title: "Any device", symbol: "square.grid.2x2", active: store.playNowRequest.deviceID == nil) {
                        store.playNowRequest.deviceID = nil
                    }
                    ForEach(store.definitions.devices) { device in
                        pill(title: device.name, symbol: device.symbolName, active: store.playNowRequest.deviceID == device.id) {
                            store.playNowRequest.deviceID = (store.playNowRequest.deviceID == device.id) ? nil : device.id
                        }
                    }
                }
                .padding(.horizontal, 14)
            }
            .padding(.horizontal, -14)
            .scrollIndicators(.hidden)

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    pill(title: "Anything", symbol: "sparkles", active: store.playNowRequest.activity == nil) {
                        store.playNowRequest.activity = nil
                    }
                    ForEach(PlayActivity.allCases) { activity in
                        pill(title: activity.label, symbol: activity.symbolName, active: store.playNowRequest.activity == activity) {
                            store.playNowRequest.activity = (store.playNowRequest.activity == activity) ? nil : activity
                        }
                    }
                }
                .padding(.horizontal, 14)
            }
            .padding(.horizontal, -14)
            .scrollIndicators(.hidden)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func pickColumn(_ pick: PlayNowPick) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            IOSPhysicalCardView(
                game: pick.game,
                statusName: store.statusName(for: pick.game.personal.statusID),
                statusColor: store.statusColor(for: pick.game.personal.statusID),
                deviceName: pick.game.personal.activeDeviceID.flatMap { store.definitions.device(for: $0)?.name },
                yaw: gyro.yaw,
                pitch: gyro.pitch,
                reduceMotion: store.reduceMotionOverride
            ) {
                store.openedGameID = pick.game.id
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(pick.sessionLabel)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Text(pick.source.label)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text(pick.reason)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 38, alignment: .topLeading)

                HStack(spacing: 10) {
                    Button("Start Session") {
                        hapticCounter += 1
                        store.startSession(for: pick.game)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)

                    Button("Skip") {
                        hapticCounter += 1
                        withAnimation(.snappy(duration: 0.22)) {
                            store.skipPlayNowGame(pick.game.id)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func emptyState(selection: PlayNowSelection) -> some View {
        let reasons = selection.actionableRejections.prefix(3)
        let message = reasons.isEmpty
            ? "No eligible games match right now."
            : reasons.map { "\($0.count) \($0.reason.label.lowercased())" }.joined(separator: " · ")

        return ContentUnavailableView {
            Label("No matches", systemImage: "slider.horizontal.3")
        } description: {
            Text(message)
        } actions: {
            Button("Reset Filters") {
                hapticCounter += 1
                withAnimation(.snappy(duration: 0.2)) {
                    store.playNowRequest = PlayNowRequest()
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 24)
    }

    private func pill(title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            hapticCounter += 1
            withAnimation(.snappy(duration: 0.18)) {
                action()
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(active ? Color.white : Color.primary)
                .background(active ? Color.accentColor : Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
