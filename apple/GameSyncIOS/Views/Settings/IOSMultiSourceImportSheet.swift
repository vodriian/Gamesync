import GameSyncCore
import SwiftUI
import UIKit

enum IOSImportSource: String, Identifiable {
    case switchList
    case playStation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .switchList: "Import Switch List"
        case .playStation: "Import from PS5"
        }
    }

    var platform: StorePlatform {
        switch self {
        case .switchList: .nintendoSwitch
        case .playStation: .ps5
        }
    }
}

/// Native iOS 2-step multi-platform importer for Switch lists and one-time PS5 `npsso` pulls.
struct IOSMultiSourceImportSheet: View {
    let source: IOSImportSource
    let store: IOSAppStore

    @Environment(\.dismiss) private var dismiss

    @State private var rawSwitchText = ""
    @State private var npssoInput = ""
    @State private var saveTokenInKeychain = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var plan: ImportPlan?
    @State private var decisions: [UUID: ImportDecision] = [:]
    @State private var hapticCounter = 0

    var body: some View {
        NavigationStack {
            Group {
                if let plan {
                    previewForm(plan: plan)
                } else {
                    inputForm
                }
            }
            .navigationTitle(plan == nil ? source.title : "Review Import")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: hapticCounter)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if plan != nil {
                        Button("Back") {
                            self.plan = nil
                            errorMessage = nil
                        }
                    } else {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let plan {
                        let count = selectedImportCount(in: plan)
                        Button("Import (\(count))") {
                            commitImport(plan: plan)
                        }
                        .disabled(count == 0)
                    } else if source == .switchList {
                        Button("Preview") {
                            buildSwitchPreview()
                        }
                        .disabled(rawSwitchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } else {
                        Button("Fetch") {
                            fetchPSNGames()
                        }
                        .disabled(isLoading || npssoInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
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
    }

    private var inputForm: some View {
        Form {
            if source == .switchList {
                Section {
                    TextEditor(text: $rawSwitchText)
                        .font(.subheadline)
                        .frame(minHeight: 190)

                    Button {
                        if let clip = UIPasteboard.general.string {
                            hapticCounter += 1
                            rawSwitchText = clip
                        }
                    } label: {
                        Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                    }
                } header: {
                    Text("Your Switch Games")
                } footer: {
                    Text("One game per line, Markdown bullets, or CSV (for example: Hades — Playing, or Zelda: Tears of the Kingdom, Completed, Physical). Matching games merge automatically.")
                }
            } else {
                Section("How to Get Your npsso Token") {
                    Link(destination: URL(string: "https://www.playstation.com")!) {
                        Label("1. Sign in at playstation.com", systemImage: "safari")
                    }
                    Link(destination: URL(string: "https://ca.account.sony.com/api/v1/ssocookie")!) {
                        Label("2. Open Sony ssocookie page & copy", systemImage: "key")
                    }
                    Text("3. Paste the full JSON or 64-character token below.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    SecureField("Paste npsso token or JSON", text: $npssoInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        if let clip = UIPasteboard.general.string {
                            hapticCounter += 1
                            npssoInput = clip
                        }
                    } label: {
                        Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                    }

                    Toggle("Save token in Keychain", isOn: $saveTokenInKeychain)
                } footer: {
                    Text("Pulls your played PS5 & PS4 games, playtime, and covers once. Tokens are never saved to SQLite.")
                }

                if isLoading {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Fetching your PlayStation games…")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private func previewForm(plan: ImportPlan) -> some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    summaryPill("\(plan.matched.count) merge", color: .green)
                    if !plan.needsReview.isEmpty {
                        summaryPill("\(plan.needsReview.count) review", color: .orange)
                    }
                    summaryPill("\(plan.newGames.count) new", color: .blue)
                }
            } footer: {
                Text("Merging adds \(source.platform.label) ownership without overwriting your status, rating, or notes.")
            }

            if !plan.needsReview.isEmpty {
                Section("Needs Review") {
                    ForEach(plan.needsReview) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.candidate.title)
                                .font(.subheadline.weight(.semibold))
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
                            .pickerStyle(.menu)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !plan.matched.isEmpty {
                Section("Merge Into Existing") {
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
                                    .font(.subheadline.weight(.medium))
                                Text("Adds \(item.candidate.platform.label): Owned")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if !plan.newGames.isEmpty {
                Section("New \(source.platform.label) Games") {
                    ForEach(plan.newGames) { candidate in
                        Toggle(isOn: Binding(
                            get: { decisions[candidate.id] != .skip },
                            set: { enabled in
                                decisions[candidate.id] = enabled ? .addAsNew : .skip
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.title)
                                    .font(.subheadline.weight(.medium))
                                let detail = candidateSubtitle(candidate)
                                if !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func buildSwitchPreview() {
        errorMessage = nil
        let candidates = SwitchListParser.parse(rawSwitchText, definitions: store.definitions)
        guard !candidates.isEmpty else {
            errorMessage = "No game titles found. Paste at least one game title per line."
            return
        }
        hapticCounter += 1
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
                hapticCounter += 1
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
        hapticCounter += 1
        let summary = store.applyMultiSourceImport(plan: plan, decisions: decisions)
        let coverCandidates = (plan.matched.map(\.candidate) + plan.needsReview.map(\.candidate) + plan.newGames)
            .filter { $0.coverURLString != nil && decisions[$0.id] != .skip }
        if !coverCandidates.isEmpty {
            store.downloadImportedCovers(from: coverCandidates)
        }
        store.showToast(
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

    private func summaryPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }
}
