import SwiftUI

struct BrandLogoView: View {
    var body: some View {
        Image("BrandLogo")
            .resizable()
            .scaledToFit()
            .accessibilityLabel("Lumino Study")
    }
}
