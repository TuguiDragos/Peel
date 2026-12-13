import PeelCore
import SwiftUI

/// Over a page that needs the helper: the step the helper asks for, in the words and with the button of Home, and what
/// the page needs it for behind the circled i. Nothing until the helper is checked.
struct HelperRequiredBanner: View {
    @Environment(HelperModel.self) private var helper
    @Environment(HomeModel.self) private var home
    @State private var failure: HelperModel.Failure?

    /// What the page needs the helper for.
    enum Need {
        /// Moving this many of its items to the Trash.
        case moving(Int)
        case forgettingThisReceipt
        /// Starting, stopping, enabling or disabling the job on the page, or moving its file.
        case changingThisJob
    }

    let need: Need

    var body: some View {
        if let step = home.helperStep {
            Notice(
                title: Text(step.title), detail: need.words, step: step.line(on: home.release).map { Text($0) },
                commandLines: step.command.map { [$0] } ?? []
            ) {
                if let button = step.button {
                    Button { Task { failure = await home.act(on: step) } } label: { Text(button) }
                        .disabled(helper.isChanging)
                }
            }
            .noticeRoom()
            .listRowSeparator(.hidden)
            .helperFailureAlert($failure)
        }
    }
}

extension HelperRequiredBanner.Need {
    var words: Text {
        switch self {
        case .moving(let count): Text("Moving ^[\(count) item](inflect: true) needs administrator access")
        case .forgettingThisReceipt: Text("Forgetting this receipt needs administrator access")
        case .changingThisJob: Text("Changing this job needs administrator access")
        }
    }
}

extension PrivilegedHelper.Standing {
    /// Never while another copy's registration stands: every copy shares one helper label and one background item
    /// record, and a second registration from another bundle is what keeps the helper from starting.
    func offersInstall(registeredByAnotherCopy: Bool) -> Bool {
        self == .notInstalled && !registeredByAnotherCopy
    }
}
