import GameSyncCore
import SwiftUI

struct PlayNowView: View {
    @Bindable var store: AppStore

    var body: some View {
        let picks = store.playNowPicks

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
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
                        ContentUnavailableView {
                            Label("No games fit those filters", systemImage: "slider.horizontal.3")
                        } description: {
                            Text("Try more time, turn off Brain dead, or clear the activity filter.")
                        } actions: {
                            Button("Reset Play now filters") {
                                withAnimation(.snappy(duration: 0.2)) {
                                    store.playNowRequest = PlayNowRequest()
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        HStack(alignment: .top, spacing: 24) {
                            ForEach(picks) { pick in
                                PlayNowPickCard(pick: pick, store: store)
                                    .frame(maxWidth: 265)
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
            HStack(spacing: 14) {
                Image(systemName: "hourglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Playing \(session.gameTitle)")
                        .font(.headline)
                    Text("Session elapsed: \(session.formattedElapsed(at: context.date))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Open Details") {
                    store.openedGameID = session.gameID
                }

                Button("End Session") {
                    store.stopSession()
                }
                .buttonStyle(.borderedProminent)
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
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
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
                    .frame(maxWidth: 340)
                }

                VStack(alignment: .leading, spacing: 8) {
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
                    .frame(maxWidth: 220)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 8) {
                    Text("Autopilot")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Toggle("Brain dead", isOn: $store.playNowRequest.brainDead)
                        .toggleStyle(.switch)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Activity (optional)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        activityPill(title: "Anything", symbol: "sparkles", isSelected: store.playNowRequest.activity == nil) {
                            store.playNowRequest.activity = nil
                        }
                        ForEach(PlayActivity.allCases) { activity in
                            activityPill(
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

    private func activityPill(title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.18)) {
                action()
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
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
                    store.openedGameID = pick.game.id
                }
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(pick.sessionLabel)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    if pick.game.playNowProfile?.isRuleEstimate == true {
                        Text("Estimated")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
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
                    .controlSize(.regular)

                    Button("Not now") {
                        withAnimation(.snappy(duration: 0.22)) {
                            store.skipPlayNowGame(pick.game.id)
                        }
                    }
                    .controlSize(.regular)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 4)
        }
    }
}
