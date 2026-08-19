import Testing
@testable import PalmierPro

struct ManagedUpdatePolicyTests {
    @Test func stableForkPublishesMachineIdentityAndRequiresManagedUpdates() {
        #expect(ManagedUpdatePolicy.forkBuildIdentity == "wood-video")
        #expect(ManagedUpdatePolicy.requiresValidatedInstall)
        #expect(ManagedUpdatePolicy.errorDomain == "io.palmier.pro.managed-update")
    }

    @Test func stableForkNeverStartsSparkleInstallation() {
        #expect(!ManagedUpdatePolicy.allowsSparkleInstallation)
    }
}
