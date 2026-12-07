import SwiftUI
import OffhandCore

struct NewMacroView: View {
    @ObservedObject var model: NewMacroModel
    @ObservedObject var runs = RunManager.shared
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            targetRow
            VStack(alignment: .leading, spacing: 6) {
                Text("What should it do?")
                TextEditor(text: $model.instruction)
                    .font(.body)
                    .frame(height: 70)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
                HStack {
                    Text("For example: keep clicking Queue every 3 seconds until the page says Match Found")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !model.busy.isEmpty {
                        ProgressView().controlSize(.small)
                        Text(model.busy).font(.caption)
                    }
                    Button("Generate") { model.generate() }
                        .disabled(!model.canGenerate)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }

            if !model.error.isEmpty {
                Text(model.error)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !model.json.isEmpty {
                preview
            }
        }
        .padding(20)
        .frame(width: 620)
        .frame(minHeight: 260)
    }

    var targetRow: some View {
        HStack {
            Picker("Target", selection: $model.choice) {
                Text("Choose an app or tab").tag(TargetChoice?.none)
                Section("Apps") {
                    ForEach(model.apps, id: \.processIdentifier) { app in
                        Text(app.localizedName ?? "App").tag(TargetChoice?.some(.app(app.processIdentifier)))
                    }
                }
                Section("Offhand's Chrome") {
                    ForEach(model.tabs) { tab in
                        Text(tabLabel(tab)).tag(TargetChoice?.some(.tab(tab.id)))
                    }
                }
            }
            Button("Refresh") { model.refreshTargets() }
            if !model.chromeRunning {
                Button("Open Chrome") { model.openChrome() }
                    .help("Web pages need Offhand's own Chrome window, which it can control in the background.")
            }
        }
    }

    var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            TextField("Name", text: $model.name)
            if let warning = model.warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                Text(model.outline.joined(separator: "\n"))
                    .font(.system(.body, design: .default))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 60, maxHeight: 140)

            DisclosureGroup("JSON (editable)") {
                TextEditor(text: $model.json)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 180)
            }
            if let problem = model.jsonProblem {
                Text(problem).foregroundStyle(.red).font(.caption)
            }

            HStack {
                Spacer()
                if isRunning {
                    Button("Stop") { runs.stop(model.savedURL?.path ?? model.runKey) }
                } else {
                    Button("Run") { model.run() }
                        .disabled(model.finished == nil)
                        .help("Try it now without saving. Save first if you want repairs kept.")
                }
                Button("Save") {
                    if model.save() {
                        close()
                    }
                }
                .disabled(model.finished == nil)
                .keyboardShortcut("s", modifiers: .command)
            }
        }
    }

    var isRunning: Bool {
        runs.isRunning(model.savedURL?.path ?? model.runKey)
    }

    func tabLabel(_ tab: ChromeTab) -> String {
        var title = tab.title
        if title.isEmpty {
            title = tab.url
        }
        if title.count > 60 {
            title = String(title.prefix(59)) + "…"
        }
        return title
    }
}
