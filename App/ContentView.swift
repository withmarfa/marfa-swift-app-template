import AuthenticationServices
import Marfa
import MarfaConnection
import SwiftUI

struct ContentView: View {
    let root: AppRoot

    var body: some View {
        Group {
            if let connection = root.connection {
                ConnectionView(root: root, connection: connection)
            } else {
                #if DEBUG
                    ContentUnavailableView(
                        "No Marfa to open", systemImage: "externaldrive.badge.xmark",
                        description: Text(root.problem ?? "Set MARFA_API_URL and MARFA_API_KEY."))
                #else
                    AddressForm(root: root)
                #endif
            }
        }
        .frame(minWidth: 420, minHeight: 320)
    }
}

/// What the connection shows while it signs in and once it has opened the Marfa.
private struct ConnectionView: View {
    let root: AppRoot
    let connection: Connection
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        content
            .toolbar {
                ToolbarItem {
                    Button("Close Marfa") { Task { await root.disconnect() } }
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch connection.state {
        case .idle, .connecting:
            ProgressView("Opening \(connection.address.host() ?? "Marfa")…")
                .task { if case .idle = connection.state { await connection.open() } }
        case .needsSignIn:
            ContentUnavailableView {
                Label("Sign in to \(connection.address.host() ?? "Marfa")", systemImage: "person.badge.key")
            } description: {
                Text("You sign in in your browser, and the app never sees your password.")
            } actions: {
                Button("Sign In") { Task { await connection.signIn(using: webAuthenticationSession) } }
                    .keyboardShortcut(.defaultAction)
            }
        case .open(let instance, _):
            // Replace this view with the app. It receives the open connection and the instance it opened.
            ContentUnavailableView(
                instance.name, systemImage: "checkmark.circle",
                description: Text("Connected to \(instance.address.absoluteString)."))
        case .failed(let message):
            ContentUnavailableView {
                Label("Could not open the Marfa", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await connection.open() } }
            }
        }
    }
}

#if !DEBUG
    /// Asks for the address of the Marfa to open.
    private struct AddressForm: View {
        let root: AppRoot
        @State private var address = ""
        @State private var isInvalid = false

        var body: some View {
            Form {
                TextField("Marfa address", text: $address, prompt: Text("marfa.example.com"))
                    .onSubmit(submit)
                if isInvalid {
                    Text("That is not an address the app can open.").foregroundStyle(.red)
                }
                Button("Connect", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .formStyle(.grouped)
            .padding()
        }

        private func submit() {
            isInvalid = !root.connect(to: address)
        }
    }
#endif
