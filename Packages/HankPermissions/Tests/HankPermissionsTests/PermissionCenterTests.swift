import HankKernel
import Testing

@testable import HankPermissions

@Suite struct PermissionCenterTests {
  @Test func everyPermissionHasASettingsDeepLink() {
    for kind in PermissionKind.allCases {
      #expect(PermissionCenter.settingsURL(for: kind) != nil)
    }
  }

  @Test func automationIsTrackedPerApplication() async {
    let center = PermissionCenter()
    #expect(
      await center.status(for: .automation, automationBundleIdentifier: "com.apple.Safari")
        == .notDetermined)
    #expect(
      await center.request(.automation, automationBundleIdentifier: "com.apple.Safari")
        == .authorized)
    #expect(
      await center.status(for: .automation, automationBundleIdentifier: "com.google.Chrome")
        == .notDetermined)
  }
}
