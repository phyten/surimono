/// Owns the active render handle without taking over the view model's document or preview state.
struct RenderTaskSlot {
    final class Identity {}

    private var identity: Identity?
    private(set) var task: Task<Void, Never>?

    mutating func install(_ task: Task<Void, Never>, as identity: Identity) {
        self.identity = identity
        self.task = task
    }

    /// No result from a cancelled task can be admitted, even if a producer returned a late success.
    func accepts(_ identity: Identity) -> Bool {
        self.identity === identity && !Task.isCancelled
    }

    /// Keep the handle for callers that compare it across capture callbacks.
    func cancel() {
        task?.cancel()
    }

    /// The window forgets its handle only after stop has cancelled it.
    mutating func forget() {
        identity = nil
        task = nil
    }
}
