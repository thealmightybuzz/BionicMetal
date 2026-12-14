import SwiftUI

/// Owns the chat panes shown side by side. Each pane is an independent
/// ChatModel (its own session, model and stream), sharing one workspace.
@MainActor
final class PaneStore: ObservableObject {
    let primary = ChatModel()
    @Published private(set) var secondary: ChatModel?

    private static let splitKey = "BionicMetalSplit"
    private static let legacySplitKey = "MetalBionicSplit"

    @Published var bionicProjects: [BionicProject] = []

    func refreshBionicProjects() {
        bionicProjects = BionicProjects.discover()
    }

    init() {
        bionicProjects = BionicProjects.discover()
        if UserDefaults.standard.bool(forKey: Self.splitKey)
            || UserDefaults.standard.bool(forKey: Self.legacySplitKey) {
            UserDefaults.standard.set(true, forKey: Self.splitKey)
            secondary = ChatModel()
        }
    }

    var isSplit: Bool { secondary != nil }

    var panes: [ChatModel] {
        if let secondary { return [primary, secondary] }
        return [primary]
    }

    func toggleSplit() {
        if secondary == nil {
            let model = ChatModel()
            secondary = model
            Task {
                await model.refreshWorkspaces()
                await model.refreshModels()
            }
        } else {
            secondary = nil
        }
        UserDefaults.standard.set(secondary != nil, forKey: Self.splitKey)
    }

    /// Workspace switches apply to every visible pane so they stay aligned.
    func changeWorkspaceFolder(_ url: URL) {
        for pane in panes { pane.changeWorkspaceFolder(url) }
    }

    func switchWorkspace(_ id: String) {
        for pane in panes where pane.activeWorkspaceID != id {
            pane.switchWorkspace(id)
        }
    }

    func refreshAll() async {
        for pane in panes {
            await pane.refreshWorkspaces()
            await pane.refreshModels()
        }
    }
}
