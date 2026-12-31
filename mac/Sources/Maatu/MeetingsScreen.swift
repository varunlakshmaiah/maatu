import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MeetingsScreen: View {
    @ObservedObject private var meetings = Meetings.shared
    @AppStorage("meetingTemplate") private var customTemplate = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List {
                    ForEach(meetings.past.indices, id: \.self) { index in
                        let meeting = meetings.past[index]
                        let id = meeting["id"] as? Int ?? 0
                        Button { Task { await meetings.open(id: id) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(meeting["title"] as? String ?? "").foregroundStyle(Ink.text).lineLimit(1)
                                Text(gatewayDate(meeting["created_at"])?.formatted(date: .abbreviated, time: .shortened) ?? "")
                                    .font(.caption).foregroundStyle(Ink.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete", role: .destructive) {
                                guard confirmDelete("Delete this meeting?", "Its transcript and summary are deleted from your gateway. This cannot be undone.") else { return }
                                Task { await meetings.delete(id: id) }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay {
                    if meetings.past.isEmpty { Note("Recorded meetings appear here.").padding() }
                }
            }
            .frame(width: 240)
            .background(Ink.sheet)
            Divider().overlay(Ink.rule)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    TextField("Title", text: $meetings.title, prompt: Text("Untitled meeting"))
                        .textFieldStyle(.roundedBorder)
                    Picker("Summary", selection: $meetings.template) {
                        Text("Summary").tag("summary"); Text("Follow-up email").tag("email"); Text("Action items").tag("actions"); Text("My template").tag("custom")
                    }
                    .fixedSize()
                    Button {
                        meetings.recording ? meetings.stop() : meetings.start()
                    } label: {
                        Label(meetings.recording ? "Stop" : "Record", systemImage: meetings.recording ? "stop.fill" : "record.circle")
                            .frame(minWidth: 80)
                    }
                    .buttonStyle(.borderedProminent)
                    // A meeting being recorded is the live microphone, so it takes the live red.
                    .tint(meetings.recording ? Ink.live : Ink.tint)
                    .keyboardShortcut(.defaultAction)
                }
                if !meetings.status.isEmpty { StatusLine(text: meetings.status, color: meetings.recording ? Ink.live : Ink.secondary) }
                if meetings.template == "custom" {
                    TextField("What the summary should contain", text: $customTemplate, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                }
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Transcript").font(.headline).foregroundStyle(Ink.text)
                        ScrollView {
                            if meetings.lines.isEmpty {
                                Note("Press Record. Your microphone is written as “Me” and the Mac's sound as “Them”, a piece every 20 seconds.")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(meetings.lines.indices, id: \.self) { index in TranscriptLine(line: meetings.lines[index]) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                            }
                        }
                        Text("My notes").font(.headline).foregroundStyle(Ink.text)
                        TextEditor(text: $meetings.notes)
                            .frame(height: 90)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Ink.sheet, in: RoundedRectangle(cornerRadius: 6))
                        Note("The summary treats your notes as facts.")
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Summary").font(.headline).foregroundStyle(Ink.text)
                            Spacer()
                            Button("Regenerate") { Task { await meetings.summarize() } }.disabled(meetings.recording || meetings.lines.isEmpty)
                            Button("Copy") { copyToClipboard(meetings.summary) }.disabled(meetings.summary.isEmpty)
                            Button("Export…") {
                                let panel = NSSavePanel()
                                panel.nameFieldStringValue = "\(meetings.title).md"
                                if panel.runModal() == .OK, let url = panel.url { try? meetings.markdown.write(to: url, atomically: true, encoding: .utf8) }
                            }
                            .disabled(meetings.lines.isEmpty)
                        }
                        .controlSize(.small)
                        TextEditor(text: $meetings.summary)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Ink.sheet, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .frame(maxWidth: .infinity)
                }
                Note("Only text is kept. Tell the other people you are recording: nothing announces it for you.")
            }
            .padding(20)
        }
        .navigationTitle("Meetings")
        .task { await meetings.loadPast() }
    }
}

/// "Me: …" or "Them: …", with the speaker set apart from what they said.
private struct TranscriptLine: View {
    let line: String

    var body: some View {
        let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, ["Me", "Them"].contains(parts[0]) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(parts[0]).font(.callout.weight(.semibold)).foregroundStyle(parts[0] == "Me" ? Ink.tint : Ink.stamp).frame(width: 40, alignment: .leading)
                Text(parts[1].trimmingCharacters(in: .whitespaces)).foregroundStyle(Ink.text)
            }
        } else {
            Text(line).foregroundStyle(Ink.text)
        }
    }
}
