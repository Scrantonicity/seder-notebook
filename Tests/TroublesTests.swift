import Foundation
import Testing
@testable import SederNotebook

/// What is written down of faults, and the report that is made of it.
struct TroublesTests {
    @Test func linesAreKeptBetweenLaunchesAndRepeatsAreCounted() throws {
        let file = tempDirectory().appending(path: "troubles.json"), first = Troubles()
        first.note(.pageUnreadable) // before the file is known
        first.keep(in: file)
        for _ in 0..<3 { first.note(.backupFailed, CocoaError(.fileWriteOutOfSpace)) }
        #expect(first.lines.map(\.times) == [1, 3])

        let next = Troubles()
        next.keep(in: file)
        #expect(next.lines == Array(first.lines))
        for i in 0..<200 { next.note(.saveFailed, detail: "\(i)") }
        #expect(next.lines.count == Troubles.most && next.lines.last?.detail == "199")
    }

    /// The system's words for an error hold the name of the file, which may be the name of a notebook.
    @Test func anErrorIsWrittenByItsNumberAndNotItsWords() {
        let secret = "יומן אישי.pdf"
        let error = CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "/a/\(secret)", NSUnderlyingErrorKey: POSIXError(.ENOENT)])
        let log = Troubles()
        log.note(.backupFailed, error, count: 2)
        let report = log.report("  משהו נתקע ", details: [("דפים", "12")])
        #expect(report.hasPrefix("משהו נתקע\n") && report.contains("דפים: 12") && report.contains("backupFailed | NSCocoaErrorDomain 4 (NSPOSIXErrorDomain 2) 2"))
        #expect(!report.contains(secret))
        #expect(log.report("רק מילים", details: nil) == "רק מילים")
    }

    @Test func theReportGoesIntoAMailWhole() throws {
        let report = "שורה & עוד + 100%?\nשנייה=2"
        let mail = try #require(Troubles.mail(report))
        #expect(mail.scheme == "mailto")
        #expect(URLComponents(url: mail, resolvingAgainstBaseURL: false)?.queryItems?.last?.value == report)
        #expect(!mail.absoluteString.contains("\n"))
    }

    /// What did not get through is sent again, and what did is not. A repeat counts only the new times.
    @Test func theTeamIsToldOfEachFaultOnce() async throws {
        let file = tempDirectory().appending(path: "troubles.json"), log = Troubles()
        log.keep(in: file)
        var sent: [[[String: Any]]] = [], works = false
        func tell(_ log: Troubles, key: String = "k") async {
            await log.tell(key: key, model: "iPad14,3", system: "26.1") { data in
                let letter = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                sent.append((letter?["batch"] as? [[String: Any]] ?? []).compactMap { $0["properties"] as? [String: Any] })
                return works
            }
        }
        await tell(log)
        #expect(sent.isEmpty) // nothing to tell
        for _ in 0..<2 { log.note(.saveFailed, CocoaError(.fileWriteOutOfSpace)) }
        await tell(log, key: "")
        #expect(sent.isEmpty) // nowhere to tell it
        await tell(log)
        works = true
        await tell(log)
        await tell(log)
        #expect(sent.map { $0.map { $0["times"] as? Int } } == [[2], [2]])
        log.note(.saveFailed, CocoaError(.fileWriteOutOfSpace))
        let next = Troubles()
        next.keep(in: file)
        await tell(next)
        #expect(sent.last?.map { $0["times"] as? Int } == [1])
    }

    /// All that is sent, by its name: a new one has to be added here, and to what the app says of it.
    @Test func whatIsSentHoldsNothingOfTheStudent() throws {
        let log = Troubles()
        log.note(.backupFailed, CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "/a/יומן אישי.pdf"]))
        log.note(.crashed, detail: "signal 6")
        log.note(.froze, detail: "3.2 s SederNotebook+9")
        let data = try JSONEncoder().encode(Troubles.Letter(log.lines, key: "k", model: "iPad14,3", system: "26.1"))
        #expect(!String(decoding: data, as: UTF8.self).contains("יומן"))
        let batch = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["batch"] as? [[String: Any]])
        #expect(batch.count == 3 && Set(batch.compactMap { $0["distinct_id"] as? String }).count == 3)
        for event in batch {
            #expect(Set(event.keys) == ["event", "distinct_id", "timestamp", "properties"])
            let properties = try #require(event["properties"] as? [String: Any])
            #expect(Set(properties.keys) == ["kind", "detail", "version", "model", "system", "times", "$process_person_profile", "$geoip_disable", "$ip"])
        }
    }

    @Test func aStopInTheMiddleIsToldOnce() {
        let log = Troubles(), date = Date(timeIntervalSince1970: 1_796_000_000)
        #expect(!CrashLine.isDue(log.lastCrash, toldAt: 0))
        log.note(.crashed, detail: "signal 6", version: "0.7.0 (10)", at: date)
        #expect(CrashLine.isDue(log.lastCrash, toldAt: 0) && !CrashLine.isDue(log.lastCrash, toldAt: date.timeIntervalSince1970))
    }

    /// A freeze is said in words, and many of them push out neither a crash nor another fault.
    @Test func aFreezeIsWrittenDownAsAStopIs() throws {
        let file = tempDirectory().appending(path: "troubles.json"), log = Troubles()
        log.keep(in: file)
        log.note(.crashed, detail: "signal 6")
        for i in 0..<100 { log.note(.froze, detail: "\(i).0 s SederNotebook+9", version: "0.9.0 (12)") }
        #expect(log.lines.count == 1 + Troubles.mostFreezes && log.lastCrash != nil && log.lines.last?.detail == "99.0 s SederNotebook+9")
        #expect(log.report("", details: []).hasSuffix("| \u{2068}האפליקציה נתקעה\u{2069} | 99.0 s SederNotebook+9 | 0.9.0 (12)"))
        let next = Troubles()
        next.keep(in: file)
        #expect(next.lines == log.lines)
    }

    /// The file as an earlier version wrote it.
    @Test func anOlderFileIsStillRead() throws {
        let file = tempDirectory().appending(path: "troubles.json")
        let old = #"[{"date":788000000,"kind":"saveFailed","detail":"NSCocoaErrorDomain 640","version":"0.4.0 (128)","times":2},{"date":788000100,"kind":"crashed","detail":"signal 6","version":"0.4.0 (128)","times":1}]"#
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: file)
        let log = Troubles()
        log.keep(in: file)
        #expect(log.lines.map(\.kind) == ["saveFailed", "crashed"] && log.lines.map(\.times) == [2, 1] && log.lastCrash != nil)
    }

    /// A freeze is looked at many times: the way it was at most of them, with its end, where it stood.
    @Test func howLongAFreezeWasAndWhereAreReadFromTheSystemsAccount() {
        func frame(_ name: String, _ at: Int, seen: Int, _ inner: [String]) -> String {
            #"{"binaryName":"\#(name)","offsetIntoBinaryTextSegment":\#(at),"sampleCount":\#(seen),"subFrames":[\#(inner.joined(separator: ","))]}"#
        }
        var stack = frame("Ink", 77, seen: 9, [])
        for i in (0..<8).reversed() { stack = frame("System", i, seen: 9, [stack]) }
        stack = frame("SederNotebook", 5, seen: 12, [frame("Other", 1, seen: 3, []), stack])
        for i in (10..<20).reversed() { stack = frame("System", i, seen: 12, [stack]) }
        let tree = Data(#"{"callStacks":[{"callStackRootFrames":[\#(stack)]}],"callStackPerThread":false}"#.utf8)
        #expect(CrashWatch.freeze(lasting: Measurement(value: 3240, unit: .milliseconds), in: tree)
            == "3.2 s System+10 System+11 System+12 System+13 SederNotebook+5 System+3 System+4 System+5 System+6 System+7 Ink+77")
        #expect(CrashWatch.freeze(lasting: Measurement(value: 2, unit: .seconds), in: Data()) == "2.0 s")
    }

    @Test func thePlaceOfAStopIsReadFromTheSystemsAccount() {
        func frame(_ name: String, _ at: Int, _ inner: String?) -> String {
            #"{"binaryName":"\#(name)","offsetIntoBinaryTextSegment":\#(at)"# + (inner.map { #","subFrames":[\#($0)]}"# } ?? "}")
        }
        var stack = frame("SederNotebook", 9, nil)
        for i in (0..<6).reversed() { stack = frame("System", i, stack) }
        let tree = #"{"callStacks":[{"threadAttributed":false,"callStackRootFrames":[]},{"threadAttributed":true,"callStackRootFrames":[\#(stack)]}],"callStackPerThread":true}"#
        #expect(CrashWatch.places(in: Data(tree.utf8)) == "System+0 System+1 System+2 System+3 SederNotebook+9")
        #expect(CrashWatch.places(in: Data("{}".utf8)).isEmpty)
    }
}
