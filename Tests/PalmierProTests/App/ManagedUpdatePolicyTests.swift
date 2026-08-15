import Testing
@testable import PalmierPro

struct ManagedUpdatePolicyTests {
    @Test func unmanagedBuildAllowsSparkleUpdates() {
        #expect(!ManagedUpdatePolicy.requiresValidatedInstall(infoDictionary: [:]))
        #expect(!ManagedUpdatePolicy.requiresValidatedInstall(infoDictionary: [
            "PalmierRequiresManagedUpdates": false,
        ]))
    }

    @Test func managedBuildRequiresValidatedInstaller() {
        #expect(ManagedUpdatePolicy.requiresValidatedInstall(infoDictionary: [
            "PalmierRequiresManagedUpdates": true,
        ]))
    }
}
