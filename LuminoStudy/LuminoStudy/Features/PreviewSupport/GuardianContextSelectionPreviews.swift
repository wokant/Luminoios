#if DEBUG
import SwiftUI

enum GuardianChildSelectionPreviewFixtures {
    static let institutionName = "Institución de ejemplo"

    static let content = GuardianContextSelectionState.content(
        GuardianMobileContext(
            institution: GuardianMobileInstitution(id: "preview-school", name: institutionName),
            children: [
                GuardianChild(studentID: "preview-child-1", firstName: "Alex", lastName: "Estudiante"),
                GuardianChild(studentID: "preview-child-2", firstName: "Sam", lastName: "Estudiante")
            ]
        ),
        selectedChildID: "preview-child-1"
    )
}

struct GuardianChildSelectionPreviewHost: View {
    let state: GuardianContextSelectionState

    var body: some View {
        GuardianChildSelectionScreenContent(
            institutionName: GuardianChildSelectionPreviewFixtures.institutionName,
            state: state,
            onSelect: { _ in },
            onRetry: {},
            onChangeInstitution: {},
            onChangeRole: {},
            onLogout: {}
        )
    }
}
#endif
