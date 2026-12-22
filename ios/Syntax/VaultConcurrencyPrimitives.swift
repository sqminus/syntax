import Foundation

/// Thread-safe single-slot capture box for synchronous `NSFileCoordinator` callbacks.
final class VaultCaptureBox<Value>: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Value?

  func set(_ value: Value) {
    lock.lock()
    self.value = value
    lock.unlock()
  }

  func get() -> Value? {
    lock.lock()
    defer { lock.unlock() }
    return value
  }
}

/// Thread-safe holder that lets timeout and cancellation tasks cancel an `NSFileCoordinator`.
final class VaultCoordinatorBox: @unchecked Sendable {
  private let lock = NSLock()
  private var coordinator: NSFileCoordinator?

  func store(_ coordinator: NSFileCoordinator) {
    lock.lock()
    self.coordinator = coordinator
    lock.unlock()
  }

  func cancel() {
    lock.lock()
    let coordinator = self.coordinator
    lock.unlock()
    coordinator?.cancel()
  }

  func clear() {
    lock.lock()
    coordinator = nil
    lock.unlock()
  }
}

/// Resumes a `CheckedContinuation` at most once across concurrent work and timeout callbacks.
final class VaultResumeOnce<Value>: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Value, Never>?

  init(_ continuation: CheckedContinuation<Value, Never>) {
    self.continuation = continuation
  }

  func resume(_ value: Value) {
    lock.lock()
    let continuation = self.continuation
    self.continuation = nil
    lock.unlock()
    continuation?.resume(returning: value)
  }
}
