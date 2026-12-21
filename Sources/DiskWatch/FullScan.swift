import Observation

/// Lives outside the panel, so a scan keeps going when the panel closes.
@MainActor @Observable
final class FullScan {
    private(set) var progress: (done: Int, total: Int)?
    private(set) var folders: [FolderSize] = []
    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        progress = (0, 0)
        task = Task {
            let result = try? await Scanner.fullScan { done, total in
                Task { @MainActor in if self.task != nil { self.progress = (done, total) } }
            }
            if let result { folders = result }
            task = nil
            progress = nil
        }
    }

    func cancel() { task?.cancel() }
}
