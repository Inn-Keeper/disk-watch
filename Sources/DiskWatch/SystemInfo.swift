import Foundation

enum SystemInfo {
    /// Matches `df`. The "important usage" variant also counts purgeable space, which hides real drops.
    static func freeBytes() throws -> Int64 {
        // A new URL each time: resource values are cached per URL.
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let free = try home.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity else {
            throw CocoaError(.fileReadUnknown)
        }
        return Int64(free)
    }
}
