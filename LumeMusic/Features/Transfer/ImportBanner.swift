import SwiftUI

/// Progress and result of the running import.
struct ImportBanner: View {
    @Environment(Importer.self) private var importer
    @State private var dismissed = true
    @State private var showFailures = false

    var body: some View {
        Group {
            if importer.isRunning || !dismissed {
                HStack(spacing: 12) {
                    if importer.isRunning {
                        ProgressView(value: Double(importer.completed), total: Double(max(importer.total, 1)))
                            .progressViewStyle(.circular)
                        Text(Lf("Importing %d of %d", importer.completed, importer.total)).monospacedDigit()
                        Spacer()
                        Button(L("Cancel")) { importer.cancel() }
                    } else {
                        Image(systemName: importer.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(importer.failures.isEmpty ? Color.green : Color.orange)
                        Text(Lf("Added %d songs", importer.added))
                        Spacer()
                        if !importer.failures.isEmpty { Button(Lf("Skipped: %d", importer.failures.count)) { showFailures = true } }
                        Button(L("Close"), systemImage: "xmark") { dismissed = true }.labelStyle(.iconOnly)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring, value: importer.isRunning)
        .animation(.spring, value: dismissed)
        .onChange(of: importer.isRunning) { _, running in
            dismissed = false
            if !running && importer.failures.isEmpty {
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    if !importer.isRunning { dismissed = true }
                }
            }
        }
        .sheet(isPresented: $showFailures) {
            NavigationStack {
                List(importer.failures) { failure in
                    VStack(alignment: .leading) {
                        Text(failure.url.lastPathComponent).lineLimit(1)
                        Text(failure.reason.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle(L("Skipped Files"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Close")) { showFailures = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Retry")) {
                            importer.retryFailed()
                            showFailures = false
                        }
                    }
                }
            }
        }
    }
}
