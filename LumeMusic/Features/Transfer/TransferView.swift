import SwiftUI

struct TransferView: View {
    @Environment(\.accent) private var accent
    @Environment(TransferServer.self) private var server
    @Environment(Importer.self) private var importer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "wifi")
                        .font(.system(size: 52, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, isActive: server.isRunning)
                        .foregroundStyle(accent)
                        .padding(.top, 12)
                    Text(L("Open this address in a browser on your computer. Both devices must be on the same Wi-Fi."))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.secondaryText)
                    if let address = server.address {
                        card(L("Address")) {
                            Text(address).font(.title3.weight(.semibold).monospaced()).textSelection(.enabled)
                                .accessibilityIdentifier("transferAddress")
                        }
                        card(L("Access Code")) {
                            Text(server.code).font(.system(size: 44, weight: .bold, design: .rounded)).tracking(8)
                                .accessibilityIdentifier("transferCode")
                        }
                        HStack(spacing: 4) {
                            Text(L("Session ends in"))
                            Text(server.expires, style: .timer).monospacedDigit()
                        }
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                    } else if let message = server.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        Button(L("Retry")) { server.start() }.buttonStyle(.brand)
                    } else if server.isRunning {
                        ProgressView()
                    } else {
                        Button(L("Start Transfer")) { server.start() }.buttonStyle(.brand).controlSize(.large)
                    }
                    if importer.isRunning { ProgressView(Lf("Importing %d of %d", importer.completed, importer.total)) }
                    if !server.received.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(Lf("Received: %d", server.received.count)).font(.headline)
                            ForEach(server.received.reversed().prefix(50)) { file in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    Text(file.name).lineLimit(1)
                                    Spacer()
                                    Text(Storage.format(file.bytes)).foregroundStyle(Theme.secondaryText)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                    Text(L("Keep LUME open and the screen on until the transfer finishes. Transfers are not encrypted: use a trusted network."))
                        .font(.footnote).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                }
                .padding(22)
            }
            .screenBackground()
            .navigationTitle(L("Wi-Fi Transfer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        // The server exists only while this screen is visible.
        .onAppear { server.start() }
        .onDisappear { server.stop() }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            content()
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}
