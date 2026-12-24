import SwiftUI

extension View {
    /// Something was done or refused: the device answers with a short tap. Setting the value back to nil stays silent.
    public func haptics<Success: Equatable>(success: Success?) -> some View {
        sensoryFeedback(trigger: success) { _, value in value == nil ? nil : SensoryFeedback.success }
    }

    public func haptics<Failure: Equatable>(failure: Failure?) -> some View {
        sensoryFeedback(trigger: failure) { _, value in value == nil ? nil : SensoryFeedback.error }
    }
}
