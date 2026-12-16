import SwiftUI

/// Drives the "Import from Bionic..." sheet. Scanning and importing run off the
/// main actor; only results are published back to it.
@MainActor
final class BionicImportModel: ObservableObject {
    @Published var candidates: [BionicImportCandidate] = []
    @Published var selection: Set<String> = []
    @Published var isBusy = false
    @Published var reportText = ""
    @Published var errorText: String?

    private let workspaceURL: URL

    init(workspaceURL: URL) {
        self.workspaceURL = workspaceURL
    }

    func scan() {
        guard !isBusy else { return }
        isBusy = true
        errorText = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let found = try BionicImporter.scan()
                await MainActor.run {
                    guard let self else { return }
                    self.candidates = found
                    self.selection = Set(found.map(\.id))
                    self.isBusy = false
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.errorText = error.localizedDescription
                    self.isBusy = false
                }
            }
        }
    }

    func run(dryRun: Bool, onImported: @escaping () -> Void) {
        guard !isBusy else { return }
        let selected = candidates.filter { selection.contains($0.id) }
        guard !selected.isEmpty else {
            errorText = "Select at least one session"
            return
        }
        isBusy = true
        errorText = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let report = try BionicImporter.importSessions(
                    selected, workspaceURL: self?.workspaceURL ?? URL(fileURLWithPath: "."),
                    dryRun: dryRun)
                await MainActor.run {
                    guard let self else { return }
                    self.reportText = Self.describe(report)
                    self.isBusy = false
                    if !dryRun && report.importedCount > 0 { onImported() }
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.errorText = error.localizedDescription
                    self.isBusy = false
                }
            }
        }
    }

    private static func describe(_ report: BionicImportReport) -> String {
        var lines: [String] = []
        if report.dryRun {
            lines.append("Dry run - would import \(report.importedCount) session(s), "
                         + "\(report.messageCount) message(s)")
        } else {
            lines.append("Imported \(report.importedCount) session(s), "
                         + "\(report.messageCount) message(s); "
                         + "skipped \(report.skippedExisting) already present")
        }
        if !report.skippedEntries.isEmpty {
            let skipped = report.skippedEntries.sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value)" }.joined(separator: ", ")
            lines.append("Skipped Bionic entries - \(skipped)")
        }
        if !report.errors.isEmpty {
            lines.append("Errors (\(report.errors.count)): "
                         + report.errors.prefix(5).joined(separator: "; "))
        }
        return lines.joined(separator: "\n")
    }

    /// Candidates grouped by project name, projects sorted alphabetically.
    var groupedCandidates: [(project: String, candidates: [BionicImportCandidate])] {
        Dictionary(grouping: candidates, by: \.projectName)
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { (project: $0.key, candidates: $0.value.sorted { $0.updated > $1.updated }) }
    }
}

struct BionicImportView: View {
    @StateObject private var model: BionicImportModel
    let onImported: () -> Void
    @Environment(\.dismiss) private var dismiss

    init(workspaceURL: URL, onImported: @escaping () -> Void = {}) {
        _model = StateObject(wrappedValue: BionicImportModel(workspaceURL: workspaceURL))
        self.onImported = onImported
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.white.opacity(0.2))
            content
            Divider().overlay(Color.white.opacity(0.2))
            footer
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(AppTheme.surface)
        .tint(AppTheme.accent)
        .task { model.scan() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            SheetTitle(systemImage: "square.and.arrow.down", title: "Import from Bionic")
            Text("\(model.candidates.count) session(s) available - \(model.selection.count) selected")
                .font(.system(size: 11, design: .monospaced))
                .opacity(0.7)
            if let error = model.errorText {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
                    .lineLimit(2)
            }
            Spacer()
            Button("Refresh") { model.scan() }
                .disabled(model.isBusy)
            Button("Close") { dismiss() }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var content: some View {
        Group {
            if model.candidates.isEmpty && !model.isBusy {
                VStack(spacing: 8) {
                    Text("No importable Bionic sessions found")
                        .foregroundStyle(.secondary)
                    Text("Bionic keeps visible chats in its project databases; "
                         + "transient and temporary sessions are skipped.")
                        .font(.system(size: 10, design: .monospaced))
                        .opacity(0.7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.groupedCandidates, id: \.project) { group in
                        Section {
                            ForEach(group.candidates) { candidate in
                                Toggle(isOn: binding(for: candidate.id)) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.title)
                                            .font(.system(size: 12, weight: .semibold))
                                        Text("\(candidate.updated.formatted(date: .abbreviated, time: .shortened))"
                                             + " - \(candidate.messageCount) messages"
                                             + (candidate.model.isEmpty ? "" : " - \(candidate.model)"))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Toggle(isOn: groupBinding(for: group.candidates)) {
                                    Text(group.project)
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .toggleStyle(.checkbox)
                                Spacer()
                                Text("\(group.candidates.count)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .opacity(0.7)
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if model.isBusy { ProgressView("Reading Bionic...") }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reads Bionic's databases read-only and writes only into "
                 + "<workspace>/.bionic-metal. Existing imported sessions are skipped; "
                 + "nothing is deleted.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            if !model.reportText.isEmpty {
                Text(model.reportText)
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Dry Run") { model.run(dryRun: true, onImported: {}) }
                    .disabled(model.isBusy || model.selection.isEmpty)
                Button("Import Selected") { model.run(dryRun: false, onImported: onImported) }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy || model.selection.isEmpty)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { model.selection.contains(id) },
                set: { selected in
                    if selected { model.selection.insert(id) }
                    else { model.selection.remove(id) }
                })
    }

    private func groupBinding(for candidates: [BionicImportCandidate]) -> Binding<Bool> {
        let ids = Set(candidates.map(\.id))
        return Binding(get: { !ids.isDisjoint(with: model.selection) },
                       set: { selected in
                            if selected { model.selection.formUnion(ids) }
                            else { model.selection.subtract(ids) }
                       })
    }
}
