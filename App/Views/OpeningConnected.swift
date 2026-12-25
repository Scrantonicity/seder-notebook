import PDFKit
import SwiftUI

/// What comes of signing in: the student's courses, landing one after another, and the next lesson
/// with its notebook ready.
struct OpeningConnected: View {
    let fit: OpeningFit
    let desk: SederDesk
    let open: (PenToday.Lesson) -> Void
    let library: () -> Void
    /// The first of the lecturer's slides, once it was drawn.
    @State private var slide: UIImage?

    var body: some View {
        let lesson = desk.next, courses = desk.kept.me?.courses ?? []
        OpeningEndScreen(fit: fit) {
            Text(courses.isEmpty ? "החיבור הצליח" : "הקורסים שלך כאן").modifier(OpeningTitle(fit: fit))
            Text(courses.isEmpty ? "הקורסים יופיעו כאן כשיגיעו." : Words.coursesHere(courses.count))
                .font(fit.type(.line)).foregroundStyle(Color.text2).openingWords().padding(.top, Space.s1)
            if !courses.isEmpty { OpeningCoverRow(fit: fit, covers: courses.map(cover)).padding(.top, fit.at(26)) }
        } card: {
            if let lesson {
                let brought = desk.brought(for: lesson)
                OpeningCard(fit: fit, tones: tones(of: lesson), key: "לפתוח את השיעור",
                            page: OpeningPage(title: desk.name(of: lesson.course), squared: false, slide: brought == nil ? nil : slide)) { open(lesson) } words: {
                    Text("הכנו לך את השיעור הקרוב").font(fit.type(.card, .bold)).openingWords()
                    Text(Words.meeting(lesson, course: desk.name(of: lesson.course), now: desk.now())).font(fit.type(.line, .medium)).openingWords()
                    if brought != nil { Text("המצגת של המרצה כבר במחברת.").font(fit.type(.line)).openingWords() }
                }
                .task(id: brought) { slide = await Self.first(of: brought) }
            }
        } under: {
            if lesson != nil {
                Button(action: library) { Text("לכל המחברות").modifier(OpeningLink(fit: fit)) }.buttonStyle(PressStyle()).accessibilityIdentifier("opening.library")
            } else {
                Button("לכל המחברות", action: library).buttonStyle(OpeningKeyStyle(fit: fit)).frame(maxWidth: max(fit.at(420), 240)).accessibilityIdentifier("opening.library")
            }
        }
    }

    private func cover(_ course: PenMe.Course) -> OpeningCoverRow.Cover {
        let subject = desk.subject(of: course.id)
        return .init(name: desk.name(of: course.id), colour: subject == nil ? SederDesk.colour(course.colour) : subject?.colour, shade: subject?.shade)
    }

    private func tones(of lesson: PenToday.Lesson) -> CourseTones {
        desk.subject(of: lesson.course)?.tones ?? CourseTones(colour: desk.kept.me?.courses.first { $0.id == lesson.course }.flatMap { SederDesk.colour($0.colour) }, shade: nil)
    }

    @concurrent private static func first(of pdf: URL?) async -> UIImage? {
        guard let pdf, let page = PDFDocument(url: pdf)?.page(at: 0) else { return nil }
        return page.thumbnail(of: CGSize(width: 1040, height: 1040), for: .cropBox)
    }
}
