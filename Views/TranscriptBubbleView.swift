import SwiftUI

struct TranscriptBubbleView: View {
    let line: DisplayLine

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.translatedText)
                .font(.title3.weight(.medium))
                .foregroundStyle(.primary)

            if let original = line.originalText, !original.isEmpty {
                Text(original)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
