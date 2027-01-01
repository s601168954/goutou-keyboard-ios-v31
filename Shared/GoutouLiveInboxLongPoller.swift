import Foundation

/// v5.0.21 (4.1)：PC 收件箱长轮询。键盘可见且空闲时始终挂一个请求，电脑端一有新消息立刻返回。
/// 约定只在主线程调用 `start / stop`；回调也都在主线程。
final class GoutouLiveInboxLongPoller {
    struct Request: Equatable {
        /// 0 = 要全量，电脑端会立即返回、不挂起
        let sinceRevision: Int
        /// 已锁定的联系人；空 = 跟随电脑当前关注的人
        let contact: String?

        var waitSeconds: Int { sinceRevision > 0 ? 15 : 0 }
        /// 请求超时必须长于服务端挂起时间
        var timeoutSeconds: TimeInterval { waitSeconds > 0 ? TimeInterval(waitSeconds) + 7 : 5 }
    }

    typealias Response = (snapshot: GoutouLiveInboxSnapshot?, statusCode: Int)
    typealias Fetch = (Request) async -> Response

    /// 失败退避：2 / 5 / 15 秒，成功后归零
    static func backoffSeconds(afterFailures failures: Int) -> Double {
        switch failures {
        case ..<2: return 2
        case 2: return 5
        default: return 15
        }
    }

    /// 老版电脑端不认 `wait` 会立刻返回；这时至少歇一会儿，绝不空转
    static func restSeconds(request: Request, snapshot: GoutouLiveInboxSnapshot, elapsed: Double) -> Double {
        let nothingNew = snapshot.unchanged || snapshot.revision == request.sinceRevision
        return nothingNew && elapsed < 1.0 ? 1.5 : 0
    }

    private var task: Task<Void, Never>?
    private var generation = 0

    var isRunning: Bool { task != nil }

    /// 已在跑则不重复启动。`nextRequest` 返回 nil 表示不该再轮询，循环自行结束。
    func start(
        fetch: @escaping Fetch,
        nextRequest: @escaping @MainActor () -> Request?,
        onResponse: @escaping @MainActor (Request, Response) -> Void
    ) {
        guard task == nil else { return }
        generation += 1
        let current = generation
        task = Task { @MainActor [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let request = nextRequest() else { break }
                let startedAt = ProcessInfo.processInfo.systemUptime
                let response = await fetch(request)
                if Task.isCancelled { break }
                let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
                onResponse(request, response)
                if Task.isCancelled { break }
                let pause: Double
                if let snapshot = response.snapshot {
                    failures = 0
                    pause = Self.restSeconds(request: request, snapshot: snapshot, elapsed: elapsed)
                } else {
                    failures += 1
                    pause = Self.backoffSeconds(afterFailures: failures)
                }
                if pause > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                }
            }
            if let self, self.generation == current { self.task = nil }
        }
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
    }

    deinit {
        task?.cancel()
    }
}
