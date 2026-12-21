import Foundation

struct FolderSize: Codable, Equatable, Sendable {
    var name: String
    var bytes: Int64
    /// Some of the folder could not be read, so the real size is larger.
    var partial: Bool
}

/// What the disk looked like after a scan. Later readings are compared with it.
struct Baseline: Codable, Equatable, Sendable {
    var date: Date
    var free: Int64
    var swap: Int64
    var folders: [FolderSize]
}

/// The most free space seen since the baseline. Higher than the baseline after a cleanup.
struct Peak: Equatable, Sendable {
    var date: Date
    var free: Int64
}

struct Change: Codable, Equatable, Sendable {
    var name: String
    var bytes: Int64
    var partial: Bool
}

struct DropReport: Codable, Equatable, Sendable {
    var start: Date
    var end: Date
    var lost: Int64
    var changes: [Change]
    /// Lost space not found in any measured folder. Negative when other space was freed.
    var unexplained: Int64
    /// Space freed after the previous scan and then used again, so no folder comparison can show it.
    var refilled: Int64?
    var tools: [String]
}

struct History: Codable, Equatable, Sendable {
    var version = 1
    var baseline: Baseline?
    var reports: [DropReport] = []
}
