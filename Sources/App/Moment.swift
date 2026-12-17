// The time a view goes by. Pictures show one that stands still, so that two runs can be compared.

import SwiftUI

extension EnvironmentValues {
    /// Shown instead of the present; nil but in pictures.
    @Entry var moment: Date?
    /// On a desktop that isn't showing, where nothing has to move.
    @Entry var isStandIn = false
}
