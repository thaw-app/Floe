//
//  DiskReads.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Where the listing reads the disk and asks Spotlight: on Dispatch's threads, which it adds to while one waits, not on
/// the few that Swift's tasks share. A read of a share that stopped answering never ends, and a few stuck on the shared
/// threads would hold up every task in the process. Work run here is still a task, so it sees its cancellation.
nonisolated final class DiskReads: TaskExecutor {
    static let shared = DiskReads()

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        DispatchQueue.global(qos: .userInitiated).async {
            job.runSynchronously(on: executor)
        }
    }
}

/// Questions to a disk that may never answer, one at a time about each thing: a share that stopped answering holds the
/// thread it was asked on, and coming back to it must not take another. Off the main thread, so that a busy launcher
/// does not use up the time an answer has.
actor DiskQuestions {
    static let shared = DiskQuestions()

    /// What is being asked about, each with what tells those who wait that the answer came.
    private var underWay: [String: [UUID: AsyncStream<Never>.Continuation]] = [:]

    /// Asked on the disk's own threads. Nil once the task is cancelled or the deadline passes, without waiting for an
    /// answer that is stuck. The question sees the cancellation.
    func answer<Value: Sendable>(
        about subject: String,
        until deadline: ContinuousClock.Instant? = nil,
        _ ask: @escaping @Sendable () -> Value
    ) async -> Value? {
        let asking = Task { await answer(inTurnAbout: subject, ask) }
        let timeout = deadline.map { deadline in
            Task {
                try? await Task.sleep(until: deadline, clock: .continuous)
                asking.cancel()
            }
        }
        defer { timeout?.cancel() }
        return await withTaskCancellationHandler { await asking.value } onCancel: { asking.cancel() }
    }

    private func answer<Value: Sendable>(inTurnAbout subject: String, _ ask: @escaping @Sendable () -> Value) async -> Value? {
        while underWay[subject] != nil, !Task.isCancelled {
            await end(of: subject)
        }
        guard !Task.isCancelled else { return nil }
        underWay[subject] = [:]
        let task = Task.detached(executorPreference: DiskReads.shared, operation: ask)
        Task {
            _ = await task.value
            for waiting in (underWay.removeValue(forKey: subject) ?? [:]).values {
                waiting.finish()
            }
        }
        await withTaskCancellationHandler { await end(of: subject) } onCancel: { task.cancel() }
        return Task.isCancelled ? nil : await task.value
    }

    /// Waits for the answer, or for the task that waits to be cancelled, which ends the stream and leaves nothing behind.
    private func end(of subject: String) async {
        guard underWay[subject] != nil else { return }
        let (end, waiting) = AsyncStream.makeStream(of: Never.self)
        let id = UUID()
        underWay[subject]?[id] = waiting
        for await _ in end {
            // Nothing comes before the end.
        }
        underWay[subject]?[id] = nil
    }

    /// How many wait for the answer. Nil when it is not being asked.
    func waiting(for subject: String) -> Int? {
        underWay[subject]?.count
    }
}
