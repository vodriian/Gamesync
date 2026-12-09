import GameSyncCore
import SwiftUI

struct AddGameSheet: View {
    let store: AppStore

    @Environment(\.dismiss) private var dismiss
    @State private var steamInput = ""
    @State private var isFetchingSteam = false
    @State private var fetchedSteam: (details: SteamStoreDetails, protonTier: String?)?
    @State private var steamError: String?

    @State private var title = ""
    @State private var summary = ""
    @State private var statusID = "backlog"
    @State private var rating: Int?
    @State private var tagsText = ""
    @State private var selectedCollectionIDs: Set<UUID> = []
    @State private var notes = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add Game")
                    .font(.headline)
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Add") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            Form {
                Section("Steam Lookup (Optional)") {
                    HStack(spacing: 8) {
                        TextField("Steam Store URL or App ID", text: $steamInput, prompt: Text("e.g. 1145360 or store.steampowered.com/app/…"))
                            .onSubmit {
                                fetchFromSteam()
                            }
                        Button {
                            fetchFromSteam()
                        } label: {
                            if isFetchingSteam {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Fetch")
                            }
                        }
                        .disabled(steamInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isFetchingSteam)
                    }

                    if let steamError {
                        Text(steamError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if let fetchedSteam {
                        let protonText = fetchedSteam.protonTier.map { " · ProtonDB: \($0.capitalized)" } ?? ""
                        Text("Matched App \(fetchedSteam.details.appID)\(protonText)")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }

                Section("Basics") {
                    TextField("Title", text: $title, prompt: Text("e.g. Tunic"))
                    TextField("Short description", text: $summary, prompt: Text("Optional summary"))
                    Picker("Status", selection: $statusID) {
                        ForEach(store.definitions.statuses) { status in
                            Text(status.name).tag(status.id)
                        }
                    }

                    LabeledContent("Rating") {
                        HStack(spacing: 5) {
                            ForEach(1...5, id: \.self) { star in
                                let value = star * 2
                                Button {
                                    rating = (rating == value) ? nil : value
                                } label: {
                                    Image(systemName: (rating ?? 0) >= value ? "star.fill" : "star")
                                        .foregroundStyle((rating ?? 0) >= value ? .orange : .secondary.opacity(0.4))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Section("Organization") {
                    TextField("Tags", text: $tagsText, prompt: Text("Comma-separated, e.g. Cozy, Puzzle"))

                    if !store.definitions.collections.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(store.definitions.collections) { collection in
                                Toggle(
                                    collection.name,
                                    isOn: Binding(
                                        get: { selectedCollectionIDs.contains(collection.id) },
                                        set: { isOn in
                                            if isOn {
                                                selectedCollectionIDs.insert(collection.id)
                                            } else {
                                                selectedCollectionIDs.remove(collection.id)
                                            }
                                        }
                                    )
                                )
                            }
                        }
                    }
                }

                Section("Notes") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 68)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 500, height: 560)
        .onAppear {
            statusID = store.definitions.defaultStatusID
        }
    }

    private func fetchFromSteam() {
        steamError = nil
        isFetchingSteam = true
        let input = steamInput
        Task {
            defer { isFetchingSteam = false }
            do {
                let result = try await store.fetchSteamDetailsForAdd(input: input)
                fetchedSteam = result
                title = result.details.title
                summary = result.details.shortDescription
            } catch {
                steamError = error.localizedDescription
            }
        }
    }

    private func submit() {
        let tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let fetchedSteam {
            var details = fetchedSteam.details
            let customTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !customTitle.isEmpty {
                details = SteamStoreDetails(
                    appID: details.appID,
                    title: customTitle,
                    shortDescription: summary.trimmingCharacters(in: .whitespacesAndNewlines),
                    genres: details.genres,
                    releaseYear: details.releaseYear,
                    priceText: details.priceText,
                    discountPercent: details.discountPercent
                )
            }
            store.addSteamGame(
                details: details,
                protonTier: fetchedSteam.protonTier,
                statusID: statusID,
                rating: rating,
                tags: tags,
                collectionIDs: Array(selectedCollectionIDs),
                notes: notes
            )
        } else {
            store.addManualGame(
                title: title,
                summary: summary,
                statusID: statusID,
                rating: rating,
                tags: tags,
                collectionIDs: Array(selectedCollectionIDs),
                notes: notes
            )
        }
        dismiss()
    }
}
