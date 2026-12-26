import LumeCore
import SwiftUI

/// Paste a link, choose what to keep, and it goes into the library.
struct LinkImportView: View {
    @Environment(Importer.self) private var importer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var link = ""
    @State private var files: [RemoteFile] = []
    @State private var selection = Set<String>()
    @State private var status: String?
    @State private var work: Task<Void, Never>?

    private var busy: Bool { work != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(find)
                        .accessibilityIdentifier("linkField")
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in
                            link = strings.first ?? link
                            find()
                        }
                    }
                    Button(L("Find Music"), action: find)
                        .disabled(link.isEmpty || busy)
                        .accessibilityIdentifier("findMusic")
                } footer: {
                    Text(L("Works with direct files and ZIP, Internet Archive, Yandex Disk, Google Drive, Dropbox, podcast feeds and pages with download links. Download only what you have the right to keep."))
                }
                if busy || status != nil {
                    Section {
                        HStack(spacing: 12) {
                            if busy { ProgressView() }
                            if let status { Text(status) }
                        }
                    }
                }
                if !files.isEmpty {
                    Section {
                        Button(selection.count == files.count ? L("Deselect All") : L("Select All")) {
                            selection = selection.count == files.count ? [] : Set(files.map(\.id))
                        }
                        ForEach(files) { file in row(file) }
                    } header: {
                        Text(L("Found Files"))
                    }
                }
            }
            .navigationTitle(L("Download from Link"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { dismiss() }.accessibilityIdentifier("closeSheet")
                }
                if !files.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(Lf("Download %d", selection.count), action: downloadSelected)
                            .disabled(selection.isEmpty || busy)
                    }
                }
            }
            .onDisappear { work?.cancel() }
        }
    }

    private func row(_ file: RemoteFile) -> some View {
        Button {
            if selection.remove(file.id) == nil { selection.insert(file.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selection.contains(file.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selection.contains(file.id) ? accent : Theme.secondaryText)
                Text(file.name).foregroundStyle(.primary).lineLimit(2)
                Spacer()
                if let size = file.size { Text(Storage.format(size)).font(.caption).foregroundStyle(Theme.secondaryText) }
            }
        }
        .accessibilityAddTraits(selection.contains(file.id) ? .isSelected : [])
    }

    private func find() {
        guard !busy, !link.isEmpty else { return }
        files = []
        selection = []
        status = nil
        work = Task {
            defer { work = nil }
            do {
                switch try await LinkDownloader.open(link) {
                case .file(let url):
                    await add([url], failed: 0)
                case .list(let found):
                    files = found
                    // One file needs no choosing; a long feed should not start by itself.
                    selection = found.count <= 30 ? Set(found.map(\.id)) : []
                }
            } catch {
                if !Task.isCancelled { status = (error as? LinkError ?? .failed).message }
            }
        }
    }

    private func downloadSelected() {
        let chosen = files.filter { selection.contains($0.id) }
        work = Task {
            defer { work = nil }
            var downloaded: [URL] = []
            var failed = 0
            for (index, file) in chosen.enumerated() {
                status = Lf("Downloading %d of %d", index + 1, chosen.count)
                do { downloaded.append(try await LinkDownloader.download(file)) }
                catch { failed += 1 }
                if Task.isCancelled { break }
            }
            await add(downloaded, failed: failed)
        }
    }

    private func add(_ urls: [URL], failed: Int) async {
        guard !urls.isEmpty else {
            status = LinkError.failed.message
            return
        }
        importer.start(urls)
        await importer.wait()
        // Nothing new: say why instead of "0".
        status = importer.added == 0 ? importer.failures.first?.reason.message ?? Lf("Added %d songs", 0) : Lf("Added %d songs", importer.added)
        if failed > 0 { status = "\(status ?? ""). \(Lf("%d could not be downloaded", failed))" }
        files = []
        selection = []
        link = ""
    }
}
