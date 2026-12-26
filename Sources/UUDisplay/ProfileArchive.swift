import Foundation

struct ArchiveEntry: Encodable {
    let id: String
    let date: Double
    let count: Int
}

/// Back up display profiles only. No machine settings or display recovery credentials are portable.
enum ProfileArchive {
    static var folder: URL { ConfigStore.dir.appendingPathComponent("ProfileBackups", isDirectory: true) }

    static func list(in folder: URL = folder) -> [ArchiveEntry] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return [] }
        return urls.compactMap { path -> ArchiveEntry? in
            guard path.pathExtension == "json", UUID(uuidString: path.deletingPathExtension().lastPathComponent) != nil,
                let info = try? path.resourceValues(forKeys: [.contentModificationDateKey, .isSymbolicLinkKey]),
                info.isSymbolicLink == false, let date = info.contentModificationDate,
                let rows = try? ProfileTransfer.decode(ProfileTransfer.read(path)), !rows.isEmpty
            else { return nil }
            return ArchiveEntry(id: path.lastPathComponent, date: date.timeIntervalSince1970, count: rows.count)
        }.sorted { $0.date > $1.date }
    }

    static func save(_ devices: [DeviceConfig], in folder: URL = folder) throws {
        let profiles = ProfileTransfer.portable(devices)
        guard !profiles.isEmpty else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let target = folder.appendingPathComponent(UUID().uuidString + ".json")
        let data = try JSONEncoder().encode(ProfileFile(format: 2, devices: profiles))
        try data.write(to: target, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        for entry in list(in: folder).dropFirst(10) where entry.id != target.lastPathComponent {
            try? fm.removeItem(at: folder.appendingPathComponent(entry.id))
        }
    }

    static func checkDestination(_ url: URL) throws {
        let target = url.resolvingSymlinksInPath().standardizedFileURL
        let root = ConfigStore.dir.resolvingSymlinksInPath().standardizedFileURL
        guard !target.path.hasPrefix(root.path + "/"), target != root,
            target != ConfigStore.original.resolvingSymlinksInPath().standardizedFileURL else {
            throw DashboardError(tr("profile.outside"))
        }
    }
}
