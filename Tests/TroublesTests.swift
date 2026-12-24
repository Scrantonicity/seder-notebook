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

    @Test func aStopInTheMiddleIsToldOnce() {
        let log = Troubles(), date = Date(timeIntervalSince1970: 1_796_000_000)
        #expect(!CrashLine.isDue(log.lastCrash, toldAt: 0))
        log.note(.crashed, detail: "signal 6", version: "0.7.0 (10)", at: date)
        #expect(CrashLine.isDue(log.lastCrash, toldAt: 0) && !CrashLine.isDue(log.lastCrash, toldAt: date.timeIntervalSince1970))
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
