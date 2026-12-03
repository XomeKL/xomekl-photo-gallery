import Foundation

/// Categories of long-running background work tracked across the application.
public enum ActiveJobKind: String, Sendable, Equatable {
    case processing
    case indexing
    case aiAnalysis
    case duplicateScan
    case faceBlur
    case slideshowExport
    case htmlExport
    case trashRestore
    case other
}

/// Sendable snapshot describing a registered active job.
public struct ActiveJobDescriptor: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let kind: ActiveJobKind
    public let title: String

    public init(id: UUID = UUID(), kind: ActiveJobKind, title: String) {
        self.id = id
        self.kind = kind
        self.title = title
    }
}

/// Active job entry holding metadata and an async cancellation handler.
public struct ActiveJob {
    public let id: UUID
    public let kind: ActiveJobKind
    public let title: String
    public let cancel: @MainActor @Sendable () async -> Void

    public init(
        id: UUID = UUID(),
        kind: ActiveJobKind,
        title: String,
        cancel: @escaping @MainActor @Sendable () async -> Void
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.cancel = cancel
    }

    var descriptor: ActiveJobDescriptor {
        ActiveJobDescriptor(id: id, kind: kind, title: title)
    }
}

/// Coordinates active background jobs and supports awaiting graceful cancellation of all jobs.
@MainActor
public final class ActivityCoordinator {
    public private(set) var activeJobs: [ActiveJobDescriptor] = []
    private var jobs: [ActiveJob] = []

    public init() {}

    public var hasActiveWork: Bool {
        !activeJobs.isEmpty
    }

    @discardableResult
    public func register(_ job: ActiveJob) -> UUID {
        if let index = jobs.firstIndex(where: { $0.id == job.id }) {
            jobs[index] = job
            activeJobs[index] = job.descriptor
        } else {
            jobs.append(job)
            activeJobs.append(job.descriptor)
        }
        return job.id
    }

    @discardableResult
    public func register(
        kind: ActiveJobKind,
        title: String,
        cancel: @escaping @MainActor @Sendable () async -> Void
    ) -> UUID {
        register(ActiveJob(kind: kind, title: title, cancel: cancel))
    }

    public func unregister(_ id: UUID) {
        jobs.removeAll { $0.id == id }
        activeJobs.removeAll { $0.id == id }
    }

    public func cancelAllAndWait() async {
        let snapshot = jobs
        guard !snapshot.isEmpty else { return }

        await withTaskGroup(of: Void.self) { group in
            for job in snapshot {
                group.addTask { @MainActor in
                    await job.cancel()
                }
            }
        }
    }
}

/// Decision for application termination based on currently active jobs.
public enum TerminateDecision: Sendable, Equatable {
    case immediate
    case ask(activeCount: Int)
}

/// Pure policy determining whether app termination can proceed immediately or requires confirmation.
public enum TerminatePolicy {
    public static func decide(activeJobs: [ActiveJobDescriptor]) -> TerminateDecision {
        activeJobs.isEmpty ? .immediate : .ask(activeCount: activeJobs.count)
    }
}
