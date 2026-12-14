import Foundation

/// A project that already exists in LM Studio Bionic on this machine.
struct BionicProject: Identifiable, Hashable {
    let id: String
    let name: String
    let workingDirectory: URL
}

/// Reads Bionic's own project registry so BionicMetal can open the same
/// workspaces (Bionic stores them in ~/.lmstudio/apps/bionic).
enum BionicProjects {
    static func discover() -> [BionicProject] {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".lmstudio/apps/bionic", isDirectory: true)
        let registry = base.appendingPathComponent(".internal/projects-registry.json")
        guard let data = try? Data(contentsOf: registry),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let json = root["json"] as? [String: Any],
              let projects = json["projects"] as? [[Any]] else { return [] }

        var result: [BionicProject] = []
        for entry in projects {
            guard entry.count == 2,
                  let pid = entry[0] as? String,
                  let info = entry[1] as? [String: Any],
                  let wd = info["projectWorkingDirectoryPath"] as? String,
                  !wd.isEmpty else { continue }
            let directory = URL(fileURLWithPath: wd)
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }

            var name = pid == "default-project-identifier" ? "Default project" : pid
            let projectJSON = base.appendingPathComponent("projects/\(pid)/project.json")
            if let pdata = try? Data(contentsOf: projectJSON),
               let obj = try? JSONSerialization.jsonObject(with: pdata) as? [String: Any],
               let projectName = obj["name"] as? String, !projectName.isEmpty {
                name = projectName
            }
            result.append(BionicProject(id: pid, name: name,
                                        workingDirectory: directory.standardizedFileURL))
        }
        return result.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
