import Testing
@testable import LuminoStudy

@MainActor
struct OfflineInvalidationTaskTests {
    @Test func failedAttemptRemainsFailClosedUntilAnExplicitRetry() async {
        let invalidation = OfflineInvalidationTask()
        var attempts = 0

        let failedAttempt = invalidation.startIfNeeded {
            attempts += 1
            return false
        }
        #expect(await failedAttempt.value == false)
        #expect(invalidation.hasTask)
        #expect(await invalidation.task?.value == false)

        invalidation.retryAfterExplicitInvalidationRequest()
        #expect(!invalidation.hasTask)

        let successfulAttempt = invalidation.startIfNeeded {
            attempts += 1
            return true
        }
        #expect(await successfulAttempt.value)
        #expect(attempts == 2)
        #expect(invalidation.hasTask)
    }
}
