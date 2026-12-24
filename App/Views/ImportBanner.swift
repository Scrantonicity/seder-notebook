import SwiftUI

/// At the top of a notebook that slides are still coming into, came into with some left out,
/// or stopped coming into when the app was closed.
struct ImportBanner: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    /// Writes the canvas' ink, before pages are added between the ones it shows.
    let flush: () -> Void

    var body: some View {
        if let job = store.imports[notebookID] {
            switch job.state {
            case .running(let done, let total):
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        ProgressView().controlSize(.small)
                        Text(job.progress).font(.app(.label, .medium)).foregroundStyle(Color.text).monospacedDigit()
                    }
                    // The share of the slides that are in, as a line that fills from the side the line starts.
                    Color.field.frame(height: Space.s1)
                        .overlay(alignment: .leading) {
                            GeometryReader { bar in
                                Color.keyFill.frame(width: bar.size.width * CGFloat(done) / CGFloat(max(total, 1)))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    Text("אפשר כבר לכתוב בעמודים שהגיעו").font(.app(.small)).foregroundStyle(Color.text3)
                }
                .frame(width: 260, alignment: .leading)
                .padding(.top, Space.s3)
                .padding(.bottom, Space.s3)
                .padding(.horizontal, Space.nudge)
                .modifier(BannerCard(lifted: true))
                .allowsHitTesting(false) // nothing to tap, and the pen goes through
            case .finished(let skipped) where skipped > 0:
                line(job.summary, action: "לנסות שוב", close: true) {
                    flush()
                    job.retrySkipped()
                }
            case .failed(let message):
                line(message, action: nil, close: true) {}
            case .finished:
                EmptyView()
            }
        } else if store.importWaits(in: notebookID) {
            line("הייבוא נעצר באמצע", action: "להמשיך את הייבוא", close: false) { store.resumeImports() }
        }
    }

    private func line(_ text: String, action: String?, close: Bool, perform: @escaping () -> Void) -> some View {
        HStack(spacing: Space.nudge) {
            Image(systemName: "exclamationmark.circle")
                .font(.iconSmall)
                .foregroundStyle(SaveChip.warningInk)
            Text(text)
                .foregroundStyle(Color.text2)
                .monospacedDigit()
                .padding(.horizontal, Space.s3)
            if let action {
                Button(action: perform) {
                    Text(action)
                        .font(.app(.label, .medium))
                        .foregroundStyle(Color.link)
                        .fixedSize() // in a narrow window the sentence wraps, not the button
                        .padding(.horizontal, Space.s3)
                        .modifier(TapTarget())
                }
                .accessibilityIdentifier("import.action")
            }
            if close {
                Button { store.imports[notebookID] = nil } label: {
                    Label("סגירה", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .font(.iconSmall)
                        .foregroundStyle(Color.text3)
                        .modifier(TapTarget())
                }
            }
        }
        .font(.app(.label))
        .frame(minHeight: Size.line)
        .padding(.trailing, -Space.s3)
        .modifier(BannerCard())
    }
}

private struct BannerCard: ViewModifier {
    /// What passes (slides coming in) floats over the page; what waits for an answer lies flat.
    var lifted = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Space.s4)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .shadow(color: Color.ink.opacity(lifted ? 0.2 : 0), radius: 14, y: 10)
    }
}
