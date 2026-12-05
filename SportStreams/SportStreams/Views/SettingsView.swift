import SwiftUI

/// Picks the feed source and URL, and manages the offline cache.
struct SettingsView: View {
    @Environment(FeedStore.self) private var feed
    @Environment(\.dismiss) private var dismiss

    @State private var source: FeedSource = .bundledSample
    @State private var urlString = ""
    @State private var validationError: ScheduleError?
    @State private var didClearCache = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Source", selection: $source) {
                        ForEach(FeedSource.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text(footer(for: source))
                }

                if source == .remote {
                    Section {
                        TextField("https://example.com/schedule.json", text: $urlString)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: urlString) { validationError = nil }
                    } header: {
                        Text("Feed URL")
                    } footer: {
                        if let validationError {
                            Label(validationError.localizedDescription, systemImage: validationError.systemImage)
                                .foregroundStyle(.red)
                        } else {
                            Text("http, https or file. Plain-HTTP feeds work because the app allows arbitrary loads.")
                        }
                    }
                }

                Section {
                    Button("Clear offline cache", role: .destructive) {
                        Task {
                            await feed.clearCache()
                            didClearCache = true
                        }
                    }
                } footer: {
                    Text(didClearCache
                         ? "Cache cleared. The next failed load will have nothing to fall back on."
                         : "The last schedule loaded from a URL is kept on disk and used when the network fails.")
                }
            }
            .navigationTitle("Feed Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .onAppear {
                source = feed.source
                urlString = feed.remoteURLString
            }
        }
    }

    private func footer(for source: FeedSource) -> String {
        switch source {
        case .mock: "Generated on device with live and upcoming matches. No network or cache."
        case .bundledSample: "sample-schedule.json from the app bundle, loaded and cached like a remote feed."
        case .remote: "Downloaded with URLSession and cached on disk for offline use."
        }
    }

    private func save() {
        if source == .remote {
            do {
                _ = try ScheduleService.validatedURL(urlString)
            } catch {
                validationError = error
                return
            }
        }
        let changed = source != feed.source
            || (source == .remote && urlString.trimmingCharacters(in: .whitespacesAndNewlines) != feed.remoteURLString)
        feed.source = source
        feed.remoteURLString = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
        if changed {
            Task { await feed.sourceDidChange() }
        }
    }
}

#Preview {
    SettingsView()
        .environment(FeedStore())
}
