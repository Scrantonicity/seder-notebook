import MetricKit

/// Hears from the system that the app stopped in the middle, or stood still, and notes it (`Troubles`):
/// what kind of stop or how long, and where in the code by its addresses. The system hands this to the
/// app itself, mostly at a launch after it. Which freezes it tells of is the system's choice.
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
            for freeze in payload.hangDiagnostics ?? [] {
                let detail = Self.freeze(lasting: freeze.hangDuration, in: freeze.callStackTree.jsonRepresentation())
                let version = "\(freeze.applicationVersion) (\(freeze.metaData.applicationBuildVersion))", date = payload.timeStampEnd
                Task { @MainActor in Troubles.shared.note(.froze, detail: detail, version: version, at: date) }
            }
        }
    }

    /// "3.2 s SederNotebook+4096"
    static func freeze(lasting time: Measurement<UnitDuration>, in stack: Data) -> String {
        let seconds = String(format: "%.1f s", locale: Locale(identifier: "en_US_POSIX"), time.converted(to: .seconds).value)
        return "\(seconds) \(places(in: stack, end: 6))".trimmingCharacters(in: .whitespaces)
    }

    /// Where the thread that stopped was: the first places of its stack and those in the app's own code,
    /// each as the binary and how far into it, "SederNotebook+4096". The symbols of a build turn these
    /// into lines of code. `end`: how many of the last places too. A freeze is seen many times over, and
    /// its way through the code is told from the outside in: what it was at is at the end.
    static func places(in stack: Data, own: String = "SederNotebook", end: Int = 0) -> String {
        struct Frame: Decodable {
            let binaryName: String?
            let offsetIntoBinaryTextSegment: Int?
            let sampleCount: Int?
            let subFrames: [Frame]?
        }
        struct Stack: Decodable {
            let threadAttributed: Bool?
            let callStackRootFrames: [Frame]
        }
        struct Tree: Decodable { let callStacks: [Stack] }
        /// Where it was most of the times it was looked at; the first when that is not known.
        func most(_ frames: [Frame]?) -> Frame? { frames?.max { $0.sampleCount ?? 0 < $1.sampleCount ?? 0 } }
        guard let stacks = (try? JSONDecoder().decode(Tree.self, from: stack))?.callStacks else { return "" }
        var way: [Frame] = [], next = most((stacks.first { $0.threadAttributed == true } ?? stacks.first)?.callStackRootFrames)
        while let frame = next, way.count < 200 {
            way.append(frame)
            next = most(frame.subFrames)
        }
        let places = way.enumerated().filter { $0.offset < 4 || $0.element.binaryName == own || $0.offset >= way.count - end }
            .map { "\($0.element.binaryName ?? "?")+\($0.element.offsetIntoBinaryTextSegment ?? 0)" }
        return (places.prefix(12) + places.dropFirst(12).suffix(end)).joined(separator: " ")
    }
}
