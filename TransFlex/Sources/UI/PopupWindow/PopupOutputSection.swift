import SwiftUI

/// The Translation column: its label, then the streamed or finished text,
/// straight on the popup material. Notices never render here.
struct PopupOutputSection: View {
    @ObservedObject var viewModel: PopupViewModel

    // Updating the streamed text scrolls to this anchor so the newest tokens
    // stay visible while the model streams.
    private let bottomAnchor = "popup-output-bottom"
    /// The Markdown view reads the streamed text up to 100 ms after it
    /// arrives, so its growth follows the readings, not the text's length.
    @State private var markdownReads = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ColumnLabel(title: "Translation", color: .accentText, note: note)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        content
                        Color.clear.frame(height: 1).id(bottomAnchor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The Output-only popup grows from these two heights.
                    .background(HeightReporter { viewModel.reportOutputHeight(content: $0, from: .translationColumn) })
                }
                .background(HeightReporter { viewModel.reportOutputHeight(visible: $0, from: .translationColumn) })
                .onChange(of: streamingLength) { _ in
                    // Not animated: the Output-only popup grows while the text streams,
                    // and a scroll still animating when it grows lands past the top
                    // of text that now fits, and stays there.
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
                .onChange(of: markdownReads) {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .readingText:
            HStack(spacing: Spacing.s) {
                // The text says what is happening; the indicator's own label says "Translating".
                TypingIndicator().fixedSize().accessibilityHidden(true)
                Text("Reading text…").foregroundStyle(.secondary)
            }
            .padding(.top, Spacing.s)
        case .streaming(let accumulated):
            if accumulated.isEmpty {
                TypingIndicator().padding(.top, Spacing.s)
            } else {
                result(accumulated, isStreaming: true)
            }
        case .done(let text, _):
            result(text, isStreaming: false)
        case .error(_, let partial?):
            result(partial, isStreaming: false)
        case .idle, .error, .missingKey, .keyRejected, .secretFound, .accessibilityRequired, .screenRecordingRequired:
            EmptyView()
        }
    }

    @ViewBuilder
    private func result(_ text: String, isStreaming: Bool) -> some View {
        if viewModel.isMarkdownViewOn {
            MarkdownView(text: text, isStreaming: isStreaming) { markdownReads += 1 }
        } else {
            StreamingTextView(text: text, isStreaming: isStreaming)
        }
    }

    private var note: String? {
        switch viewModel.state {
        case .error(_, .some): return "incomplete"
        case .done(_, stopped: true): return "stopped"
        default: return nil
        }
    }

    /// Length alone drives auto-scroll: it grows with every token, while the
    /// full string would re-fire `onChange` on identical re-renders.
    private var streamingLength: Int {
        if case .streaming(let acc) = viewModel.state { return acc.count }
        return 0
    }
}

/// Reports its own height on appear and on every change. Preference keys do
/// not reliably leave the AppKit-backed `ScrollView`, so this writes directly.
/// Reports its parent's height; the Output-only popup grows from it.
struct HeightReporter: View {
    let report: (CGFloat) -> Void

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { report(proxy.size.height) }
                .onChange(of: proxy.size.height) { report($0) }
        }
    }
}
