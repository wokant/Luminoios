import SwiftUI

struct ContextActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: LocalizedStringKey
    let systemImage: String
    let identifier: String
    let iconColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.body)
                    .foregroundStyle(iconColor)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body)
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(LuminoColors.canvas(for: colorScheme), in: Capsule())
        .overlay {
            Capsule().stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

#Preview("Acción de contexto · claro") {
    ContextActionButton(
        title: "Seleccionar institución",
        systemImage: "building.2",
        identifier: "preview-context-action",
        iconColor: .blue,
        action: {}
    )
    .padding()
    .preferredColorScheme(.light)
}

#Preview("Acción de contexto · oscuro") {
    ContextActionButton(
        title: "Seleccionar institución",
        systemImage: "building.2",
        identifier: "preview-context-action-dark",
        iconColor: .blue,
        action: {}
    )
    .padding()
    .preferredColorScheme(.dark)
}
