import AppKit
import AVFoundation
import SwiftUI

private final class WelcomeState: ObservableObject {
    @Published var token = Settings.token
    @Published var checking = false
    @Published var connection: String?
    @Published var connected = false
    @Published var tryText = ""
}

/// First run: three permissions and one field to try it in. Shown until everything is in place.
struct WelcomeView: View {
    @ObservedObject private var readiness = Readiness.shared
    @AppStorage("endpoint") private var endpoint = ""
    @StateObject private var state = WelcomeState()
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Wordmark(size: 24)
                Text("Speak in any app, in Kannada, English or both. The text lands where your cursor is.")
                    .font(.title3).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 20)

            VStack(spacing: 0) {
                Step(number: 1, title: "Connect your gateway", done: readiness.gateway && state.connected) {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Gateway address", text: $endpoint, prompt: Text("https://maatu.example.workers.dev")).textFieldStyle(.roundedBorder)
                        SecureField("Token", text: $state.token, prompt: Text("Token")).textFieldStyle(.roundedBorder)
                            .onChange(of: state.token) { Settings.token = state.token; readiness.refresh() }
                        HStack {
                            Button(state.checking ? "Checking…" : "Connect") { connect() }
                                .disabled(endpoint.isEmpty || state.token.isEmpty || state.checking)
                            if let connection = state.connection {
                                Text(connection).font(.callout).foregroundStyle(state.connected ? Ink.tint : Ink.held).lineLimit(2)
                            }
                        }
                    }
                }
                Step(number: 2, title: "Allow the microphone", done: readiness.microphone) {
                    HStack {
                        Note("Maatu listens only while you hold the key, and keeps no audio.")
                        Spacer()
                        Button("Allow") {
                            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                                AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in Readiness.shared.refresh() } }
                            } else {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                            }
                        }
                    }
                }
                Step(number: 3, title: "Allow Accessibility", done: readiness.accessibility) {
                    HStack {
                        Note("This is how Maatu hears the key from any app and puts the text at your cursor.")
                        Spacer()
                        Button("Open Settings") {
                            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                Step(number: 4, title: "Try it", done: !state.tryText.isEmpty, last: true) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Click the box, hold \(HotKey.dictate.symbol) and say: “Testing Maatu, one, two, three.” Release when you finish.")
                            .font(.callout).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                        TextEditor(text: $state.tryText)
                            .font(.body)
                            .frame(height: 60)
                            .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                            .padding(6)
                            .background(Ink.paper, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Ink.rule))
                    }
                }
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 16)
            HStack {
                Note("Maatu lives in the menu bar. Open it there any time.")
                Spacer()
                Button(readiness.missing == nil ? "Done" : "Finish later", action: close).keyboardShortcut(.defaultAction)
            }
            .padding(20)
            .background(Ink.sheet)
        }
        .frame(width: 560, height: 640)
        .paper()
        .onAppear {
            readiness.watch(true)
            // An address and token already in place are checked straight away.
            if readiness.gateway { connect() }
        }
        .onDisappear { readiness.watch(false) }
    }

    private func connect() {
        state.checking = true
        Task {
            defer { state.checking = false }
            do {
                _ = try await Gateway.current().object("GET", "stats")
                state.connected = true
                state.connection = "Connected"
                Library.shared.loadModes()
            } catch {
                state.connected = false
                state.connection = error.localizedDescription
            }
        }
    }
}

/// A numbered setup step: its number becomes a check when done, and its controls fold away.
private struct Step<Content: View>: View {
    let number: Int
    let title: LocalizedStringKey
    let done: Bool
    var last = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(done ? Ink.tint : Color.clear)
                    Circle().strokeBorder(done ? Ink.tint : Ink.rule, lineWidth: 1.5)
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.paper)
                    } else {
                        Text("\(number)").font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.secondary)
                    }
                }
                .frame(width: 24, height: 24)
                if !last { Rectangle().fill(Ink.rule).frame(width: 1.5).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).foregroundStyle(done ? Ink.secondary : Ink.text).padding(.top, 2)
                if !done || number == 4 { content }
            }
            .padding(.bottom, last ? 0 : 18)
            Spacer(minLength: 0)
        }
        // Each step takes only the height it needs; the connector line must not make it grow.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(number), \(title)\(done ? ", done" : "")")
    }
}
