import SwiftUI

struct PersonHalfView: View {
    let languageLabel: String
    let lines: [DisplayLine]
    let draft: String
    let statusLevel: LiveStatusLevel
    let audioLevel: Float

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(languageLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                if statusLevel == .running {
                    WaveSoundBar(level: audioLevel)
                        .frame(width: 40, height: 16)
                }
                StatusDot(level: statusLevel)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(lines) { line in
                            TranscriptBubbleView(line: line)
                                .id(line.id)
                        }
                        if !draft.isEmpty {
                            Text(draft)
                                .font(.title3)
                                .foregroundStyle(.primary.opacity(0.5))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .onChange(of: lines.count) {
                    if let lastID = lines.last?.id {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(Color(.systemBackground))
    }
}
