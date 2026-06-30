import SwiftUI

struct CenterDividerView: View {
    @ObservedObject var viewModel: ConversationViewModel

    var body: some View {
        HStack(spacing: 20) {
            Button {
                viewModel.showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                viewModel.swapLanguages()
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Button {
                viewModel.toggle()
            } label: {
                Image(systemName: viewModel.isRunning ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(viewModel.isRunning ? .red : .blue)
                    .symbolRenderingMode(.hierarchical)
            }

            StatusDot(level: viewModel.statusLevel)

            Spacer()

            Text(viewModel.statusMessage)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .background(Color(.secondarySystemBackground))
    }
}
