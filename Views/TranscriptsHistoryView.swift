import SwiftUI

struct TranscriptsHistoryView: View {
    @EnvironmentObject var viewModel: ConversationViewModel
    @State private var searchText = ""
    @State private var selectedSession: TranscriptSession?
    @State private var viewMode: TranscriptViewMode = .both

    private var filteredSessions: [TranscriptSession] {
        if searchText.isEmpty { return viewModel.transcriptSessions }
        return viewModel.transcriptSessions.filter { session in
            session.displayTitle.localizedCaseInsensitiveContains(searchText)
            || session.targetLanguage.localizedCaseInsensitiveContains(searchText)
            || session.lines.contains { $0.text.localizedCaseInsensitiveContains(searchText) }
        }
    }

    var body: some View {
        Group {
            if viewModel.transcriptSessions.isEmpty {
                ContentUnavailableView(
                    "No Conversations",
                    systemImage: "text.bubble",
                    description: Text("Your conversation history will appear here.")
                )
            } else {
                List {
                    ForEach(filteredSessions) { session in
                        NavigationLink {
                            sessionDetailView(session)
                        } label: {
                            sessionRow(session)
                        }
                    }
                    .onDelete { indices in
                        let sessions = filteredSessions
                        for index in indices {
                            viewModel.deleteTranscriptSession(sessions[index])
                        }
                    }
                }
                .searchable(text: $searchText, prompt: "Search conversations")
            }
        }
        .navigationTitle("History")
        .toolbar {
            if !viewModel.transcriptSessions.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear All", role: .destructive) {
                        viewModel.deleteAllTranscriptSessions()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sessionRow(_ session: TranscriptSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(session.displayTitle)
                    .font(.headline)
                Spacer()
                if session.endedAt == nil {
                    Text("LIVE")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.red)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
            HStack {
                Text(session.targetLanguage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(session.formattedDuration)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("\(session.lines.count) lines")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let firstLine = session.lines.first {
                Text(firstLine.text)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func sessionDetailView(_ session: TranscriptSession) -> some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(session.targetLanguage)
                        .font(.subheadline.weight(.medium))
                    Text("\(session.formattedDuration) · \(session.wordCount) words · \(session.lines.count) lines")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ShareLink(item: session.shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = session.textForMode(viewMode)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
            }
            .padding()

            Picker("View", selection: $viewMode) {
                Text("Both").tag(TranscriptViewMode.both)
                Text("Original").tag(TranscriptViewMode.original)
                Text("Translated").tag(TranscriptViewMode.translated)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            List(session.lines) { line in
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.formattedTime)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)

                    switch viewMode {
                    case .both:
                        if let original = line.originalText, !original.isEmpty {
                            Text(original)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text(line.text)
                            .font(.body)
                    case .original:
                        Text(line.originalText ?? line.text)
                            .font(.body)
                    case .translated:
                        Text(line.text)
                            .font(.body)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle(session.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}
