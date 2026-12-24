import MetricKit

/// Hears from the system, at a launch, that the app stopped in the middle in a run before it, and notes
/// it (`Troubles`): what kind of stop, and where in the code by its addresses. The system hands this to
/// the app itself; nothing is sent from here.
nonisolated final class CrashWatch: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = CrashWatch()

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                let kind = [crash.exceptionType.map { "exception \($0)" }, crash.exceptionCode.map { "code \($0)" }, crash.signal.map { "signal \($0)" }]
                let detail = (kind.compactMap(\.self) + [Self.places(in: crash.callStackTree.jsonRepresentation())]).joined(separator: " ")
                let version = "\(crash.applicationVersion) (\(crash.metaData.applicationBuildVersion))", date = payload.timeStampEnd
                Task { @MainActor in Troubles.shared.note(.crashed, detail: detail, version: version, at: date) }
            }
        }
    }

    /// Where the thread that stopped was: the first places of its stack and those in the app's own code,
    /// each as the binary and how far into it, "SederNotebook+4096". The symbols of a build turn these
    /// into lines of code.
    static func places(in stack: Data, own: String = "SederNotebook") -> String {
        struct Frame: Decodable {
            let binaryName: String?
            let offsetIntoBinaryTextSegment: Int?
            let subFrames: [Frame]?
        }
        struct Stack: Decodable {
            let threadAttributed: Bool?
            let callStackRootFrames: [Frame]
        }
        struct Tree: Decodable { let callStacks: [Stack] }
        guard let stacks = (try? JSONDecoder().decode(Tree.self, from: stack))?.callStacks,
              var frame = (stacks.first { $0.threadAttributed == true } ?? stacks.first)?.callStackRootFrames.first else { return "" }
        var places: [String] = [], depth = 0
        while places.count < 12, depth < 200 {
            if depth < 4 || frame.binaryName == own { places.append("\(frame.binaryName ?? "?")+\(frame.offsetIntoBinaryTextSegment ?? 0)") }
            guard let next = frame.subFrames?.first else { break }
            (frame, depth) = (next, depth + 1)
        }
        return places.joined(separator: " ")
    }
}
