import Foundation

/// Maps `[behavior] file_presenter` and current registration to add/remove actions (FR3).
func presenterRegistrationAction(
    filePresenter: Bool,
    currentlyRegistered: Bool
) -> (remove: Bool, add: Bool) {
    switch (filePresenter, currentlyRegistered) {
    case (false, false):
        return (false, false)
    case (false, true):
        return (true, false)
    case (true, false):
        return (false, true)
    case (true, true):
        return (true, true)
    }
}
