import AppKit
import GameSyncCore
import SwiftUI

enum MacImportSource: String, Identifiable {
    case switchList
    case playStation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .switchList: "Import Switch List"
        case .playStation: "Import from PlayStation (PS5)"
        }
    }

    var platform: StorePlatform {
        switch self {
        case .switchList: .nintendoSwitch
        case .playStation: .ps5
        }
    }
}

/// Shared 2-step multi-platform importer for Switch lists and one-time PS5 `npsso` pulls.
/// Always presents a 3-bucket preview (Needs Review / Matched / New) before mutating the library.
struct MultiSourceImportSheet: View {
    let source: MacImportSource
    let store: AppStore

    @Environment(\.dismiss) private var dismiss

    @State private var rawSwitchText = ""
    @State private var npssoInput = ""
    @State private var saveTokenInKeychain = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var plan: ImportPlan?
    @State private var decisions: [UUID: ImportDecision] = [:]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if let plan {
                previewBody(plan: plan)
            } else {
                inputBody
            }

            Divider()
            footer
        }
        .frame(width: 580, height: 520)
        .onAppear {
            if source == .playStation {
                let saved = store.readSecret(.psnNpsso)
                if !saved.isEmpty {
                    npssoInput = saved
                    saveTokenInKeychain = true
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: source.platform.symbolName)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.title)
                    .font(.headline)
                Text(plan == nil
                     ? (source == .switchList
                        ? "Paste one game per line, Markdown bullets, or CSV."
                        : "One-time pull of your played PS5 & PS4 games via npsso.")
                     : "Review merges before saving. Your existing status and notes stay intact.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var inputBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if source == .switchList {
                    HStack {
                        Text("Your Switch games")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Paste from Clipboard") {
                            if let clip = NSPasteboard.general.string(forType: .string) {
                                rawSwitchText = clip
                            }
                        }
                        .controlSize(.small)
                    }

                    TextEditor(text: $rawSwitchText)
                        .font(.system(.body, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .frame(minHeight: 240)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        }

                    Text("Examples: `Hades — Playing`, `Zelda: Tears of the Kingdom, Completed, Physical`, or plain game titles.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How to get your npsso token")
                            .font(.subheadline.weight(.semibold))

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 4) {
                                Text("1. Sign in at")
                                Link("playstation.com", destination: URL(string: "https://www.playstation.com")!)
                                Text("in Safari.")
                            }
                            HStack(spacing: 4) {
                                Text("2. Open")
                                Link("ca.account.sony.com/api/v1/ssocookie", destination: URL(string: "https://ca.account.sony.com/api/v1/ssocookie")!)
                                Text("in the same browser.")
                            }
                            Text("3. Copy the entire JSON (or the 64-character npsso code) and paste it below.")
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("NPSSO token or JSON")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Paste") {
                                if let clip = NSPasteboard.general.string(forType: .string) {
                                    npssoInput = clip
                                }
                            }
                            .controlSize(.small)
                        }

                        SecureField("Paste npsso token or {\"npsso\":\"...\"}", text: $npssoInput)
                            .textFieldStyle(.roundedBorder)

                        Toggle("Save token in Keychain for future pulls", isOn: $saveTokenInKeychain)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(20)
        }
    }

    private func previewBody(plan: ImportPlan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    summaryBadge("\(plan.matched.count) merge", color: .green)
                    if !plan.needsReview.isEmpty {
                        summaryBadge("\(plan.needsReview.count) review", color: .orange)
                    }
                    summaryBadge("\(plan.newGames.count) new", color: .blue)
                    Spacer()
                }

                if !plan.needsReview.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Needs review")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .textCase(.uppercase)

                        ForEach(plan.needsReview) { item in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.candidate.title)
                                        .font(.callout.weight(.medium))
                                    Text("Possible match for \(item.suggestedGameTitle)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker(
                                    "Action",
                                    selection: Binding<ImportDecision>(
                                        get: { decisions[item.candidate.id] ?? .merge(intoGameID: item.suggestedGameID) },
                                        set: { decisions[item.candidate.id] = $0 }
                                    )
                                ) {
                                    Text("Merge with \(item.suggestedGameTitle)").tag(ImportDecision.merge(intoGameID: item.suggestedGameID))
                                    Text("Add as new").tag(ImportDecision.addAsNew)
                                    Text("Skip").tag(ImportDecision.skip)
                                }
                                .labelsHidden()
                                .frame(width: 210)
                            }
                            .padding(10)
                            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                if !plan.matched.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Merge into existing games")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        ForEach(plan.matched) { item in
                            Toggle(isOn: Binding(
                                get: { decisions[item.candidate.id] != .skip },
                                set: { enabled in
                                    decisions[item.candidate.id] = enabled
                                        ? .merge(intoGameID: item.existingGameID)
                                        : .skip
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.existingGameTitle)
                                        .font(.callout.weight(.medium))
                                    Text("Adds \(item.candidate.platform.label): Owned · Keeps status & notes")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if !plan.newGames.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Add as new \(source.platform.label) games")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        ForEach(plan.newGames) { candidate in
                            Toggle(isOn: Binding(
                                get: { decisions[candidate.id] != .skip },
                                set: { enabled in
                                    decisions[candidate.id] = enabled ? .addAsNew : .skip
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.title)
                                        .font(.callout.weight(.medium))
                                    let subtitle = candidateSubtitle(candidate)
                                    if !subtitle.isEmpty {
                                        Text(subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var footer: some View {
        HStack {
            if plan != nil {
                Button("Back") {
                    plan = nil
                    errorMessage = nil
                }
            } else {
                Button("Cancel") { dismiss() }
            }

            Spacer()

            if let plan {
                let activeCount = selectedImportCount(in: plan)
                Button("Import \(activeCount) \(activeCount == 1 ? "Game" : "Games")") {
                    commitImport(plan: plan)
                }
                .buttonStyle(.borderedProminent)
                .disabled(activeCount == 0)
            } else if source == .switchList {
                Button("Preview Import") {
                    buildSwitchPreview()
                }
                .buttonStyle(.borderedProminent)
                .disabled(rawSwitchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button {
                    fetchPSNGames()
                } label: {
                    HStack(spacing: 6) {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(isLoading ? "Fetching PS5 Games…" : "Fetch PS5 Games")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading || npssoInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func buildSwitchPreview() {
        errorMessage = nil
        let candidates = SwitchListParser.parse(rawSwitchText, definitions: store.definitions)
        guard !candidates.isEmpty else {
            errorMessage = "No game titles found. Paste at least one game title per line."
            return
        }
        let built = MultiSourceImportEngine.planImport(candidates: candidates, existingGames: store.games)
        plan = built
        decisions = MultiSourceImportEngine.defaultDecisions(for: built)
    }

    private func fetchPSNGames() {
        errorMessage = nil
        guard let token = PlayStationClient.extractNpsso(from: npssoInput) else {
            errorMessage = PlayStationClientError.invalidNpsso.localizedDescription
            return
        }
        if saveTokenInKeychain {
            store.saveSecret(token, for: .psnNpsso)
        } else {
            store.saveSecret("", for: .psnNpsso)
        }

        isLoading = true
        Task {
            do {
                let client = PlayStationClient()
                let candidates = try await client.fetchPlayedGames(npsso: token)
                isLoading = false
                if candidates.isEmpty {
                    errorMessage = "No played PS5 or PS4 games were returned for this account."
                    return
                }
                let built = MultiSourceImportEngine.planImport(candidates: candidates, existingGames: store.games)
                plan = built
                decisions = MultiSourceImportEngine.defaultDecisions(for: built)
            } catch {
                isLoading = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func commitImport(plan: ImportPlan) {
        let summary = store.applyMultiSourceImport(plan: plan, decisions: decisions)
        let coverCandidates = (plan.matched.map(\.candidate) + plan.needsReview.map(\.candidate) + plan.newGames)
            .filter { $0.coverURLString != nil && decisions[$0.id] != .skip }
        if !coverCandidates.isEmpty {
            store.downloadImportedCovers(from: coverCandidates)
        }
        store.pushToast(
            title: "\(source.platform.label) import complete",
            detail: "Merged \(summary.mergedCount), added \(summary.addedCount)"
        )
        dismiss()
    }

    private func selectedImportCount(in plan: ImportPlan) -> Int {
        let ids = plan.matched.map(\.candidate.id) + plan.needsReview.map(\.candidate.id) + plan.newGames.map(\.id)
        return ids.reduce(0) { count, id in
            count + ((decisions[id] ?? .skip) == .skip ? 0 : 1)
        }
    }

    private func candidateSubtitle(_ candidate: ImportCandidate) -> String {
        var parts: [String] = []
        if let statusID = candidate.suggestedStatusID, let status = store.definitions.status(for: statusID) {
            parts.append(status.name)
        }
        if let format = candidate.format {
            parts.append(format.label)
        }
        if let mins = candidate.playtimeMinutes, mins > 0 {
            let hours = Double(mins) / 60.0
            parts.append(hours < 1 ? "\(mins)m played" : "\(hours.formatted(.number.precision(.fractionLength(hours < 10 ? 1 : 0))))h played")
        }
        return parts.joined(separator: " · ")
    }

    private func summaryBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }
}
