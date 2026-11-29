import SwiftUI

struct TitleWithState<Title: View, State: View>: View {
    let note: InfoNote
    @ViewBuilder let title: Title
    @ViewBuilder let state: State

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            note
            title
            state
        }
    }
}
