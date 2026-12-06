import Foundation
#if canImport(UIKit) && !os(watchOS)
import UIKit

/// Bridges UIApplication notifications into the pipeline. The background flush (`$background` + `$session_end`)
/// runs inside a background task (≈5 s budget); the server's session timeout is authoritative if it does not finish.
@MainActor
final class AppLifecycleObserver {
    private let pipeline: EventPipeline
    /// The reporter is told about foreground/background directly rather than through the pipeline:
    /// `in_foreground` is a field the handler reads from a byte, and it has to be right at the moment
    /// the process dies — not after an actor hop that a crash can happen in the middle of.
    private let crash: CrashReporter?
    private let flags: FlagController?
    // Written once in init on the main actor, read in deinit; NotificationCenter tokens are safe to remove from any thread.
    nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

    init(pipeline: EventPipeline, crash: CrashReporter?, flags: FlagController? = nil) {
        self.pipeline = pipeline
        self.crash = crash
        self.flags = flags
        crash?.setForeground(UIApplication.shared.applicationState == .active)
        let nc = NotificationCenter.default
        tokens.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.crash?.setForeground(false)
                self?.background()
            }
        })
        tokens.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.crash?.setForeground(true)
            Task { await self.pipeline.willEnterForeground() }
            // A return to the app is when a kill switch should land; at most every 5 minutes.
            if let flags = self.flags { Task { await flags.refresh() } }
        })
        tokens.append(nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            Task { await self.pipeline.willTerminate() }
        })
    }

    private func background() {
        let app = UIApplication.shared
        var taskId = UIBackgroundTaskIdentifier.invalid
        taskId = app.beginBackgroundTask(withName: "Tapll.flush") {
            app.endBackgroundTask(taskId)
            taskId = .invalid
        }
        Task {
            await pipeline.didEnterBackground()
            await MainActor.run {
                if taskId != .invalid { app.endBackgroundTask(taskId) }
            }
        }
    }

    deinit {
        for t in tokens { NotificationCenter.default.removeObserver(t) }
    }
}
#endif
