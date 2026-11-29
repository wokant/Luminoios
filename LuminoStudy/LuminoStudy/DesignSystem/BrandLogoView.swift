import SwiftUI

struct BrandLogoView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image("BrandLogo")
            .resizable()
            .scaledToFit()
            .padding(colorScheme == .dark ? 8 : 0)
            .background(colorScheme == .dark ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityLabel("Lumino Study")
    }
}
