/// Owns the active render handle without taking over the view model's document or preview state.
struct RenderTaskSlot {
    private(set) var task: Task<Void, Never>?

    mutating func install(_ task: Task<Void, Never>) {
        self.task = task
    }

    /// Keep the handle for callers that compare it across capture callbacks.
    func cancel() {
        task?.cancel()
    }

    /// The window forgets its handle only after stop has cancelled it.
    mutating func forget() {
        task = nil
    }
}
