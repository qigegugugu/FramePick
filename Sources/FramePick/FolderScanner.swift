import Foundation

/// Pure filesystem scanning helpers shared by AppState, the folder tree and file
/// manager. No UI/state dependencies so they can be unit tested directly.
enum FolderScanner {
    static func scan(_ url: URL) -> (files: [URL], folders: [URL]) {
        let wantedExtensions: Set<String> = RAWFormats.allExtensions
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return ([], []) }
        var files: [URL] = []
        var folders: [URL] = []
        if Task.isCancelled { return ([], []) }
        for entry in entries {
            if Task.isCancelled { return ([], []) }
            let name = entry.lastPathComponent
            if name.hasPrefix("._") { continue }
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory { folders.append(entry) }
            else if wantedExtensions.contains(entry.pathExtension.lowercased()) { files.append(entry) }
        }
        files.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        folders.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        return (files, folders)
    }

    static func listSubfolders(_ url: URL) -> [URL] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        var folders: [URL] = []
        for entry in entries {
            if entry.lastPathComponent.hasPrefix("._") { continue }
            if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { folders.append(entry) }
        }
        return folders.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func treeRoot(for url: URL) -> URL {
        let components = url.pathComponents
        if components.count >= 4, components[0] == "/", components[1] == "Volumes" {
            return URL(fileURLWithPath: "/Volumes/" + components[2], isDirectory: true)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        if url.path == home.path || url.path.hasPrefix(home.path + "/") { return home }
        return url
    }
}
