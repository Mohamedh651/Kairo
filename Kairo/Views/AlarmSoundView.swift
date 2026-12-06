import SwiftUI
import UniformTypeIdentifiers

/// Pick a built-in alarm tone or import your own audio file.
struct AlarmSoundView: View {
    @Environment(AppModel.self) private var model
    @State private var tones = AlarmTones.shared
    @State private var importing = false
    @State private var working = false
    @State private var error: String?
    @State private var confirmRemove = false

    var body: some View {
        List {
            Section {
                ForEach(AlarmTone.builtIn) { tone in
                    Button { choose(tone) } label: { row(tone.name, tone.detail, selected: tones.selected == tone) }
                        .buttonStyle(.plain)
                }
            } header: {
                Text("Built-in")
            } footer: {
                Text("Tap a sound to hear it.")
            }

            Section {
                if tones.hasCustom {
                    Button { choose(.custom) } label: {
                        row(tones.customName ?? "Your sound", "Plays on repeat inside Kairo", selected: tones.selected == .custom)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Remove", role: .destructive) { confirmRemove = true }
                    }
                }
                Button {
                    importing = true
                } label: {
                    HStack {
                        Label(tones.hasCustom ? "Choose a different file" : "Choose an audio file", systemImage: "square.and.arrow.down")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(working)
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text("Your own sound")
            } footer: {
                Text("Pick a song or sound from Files, like an MP3, M4A, or WAV. Inside Kairo it plays up to 2 minutes on repeat. System alarms and notifications use the first 30 seconds, because that's the most iOS allows.")
            }
        }
        .navigationTitle("Alarm sound")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url): Task { await importFile(url) }
            case .failure(let e): error = e.localizedDescription
            }
        }
        .confirmationDialog("Remove your sound?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                tones.removeCustom()
                Task { await model.refreshSchedule() }
            }
        } message: {
            Text("Kairo will go back to Beep.")
        }
        .onDisappear { AlarmSound.shared.endPreview() }
    }

    private func row(_ title: String, _ detail: String, selected: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            if selected { Image(systemName: "checkmark").font(.body.weight(.semibold)) }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choose(_ tone: AlarmTone) {
        tones.selected = tone
        AlarmSound.shared.preview(tone)
        Task { await model.refreshSchedule() }
    }

    private func importFile(_ url: URL) async {
        working = true
        error = nil
        do {
            try await tones.importCustom(from: url)
            AlarmSound.shared.preview(.custom)
            await model.refreshSchedule()
        } catch {
            self.error = error.localizedDescription
        }
        working = false
    }
}
