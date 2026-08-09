import AppKit
import SwiftUI

public struct WelcomeView: View {
  private let onContinue: () -> Void
  private let onOpenSettings: () -> Void

  public init(onContinue: @escaping () -> Void, onOpenSettings: @escaping () -> Void) {
    self.onContinue = onContinue
    self.onOpenSettings = onOpenSettings
  }

  public var body: some View {
    VStack(spacing: 20) {
      Image(nsImage: HankArtwork.monogramImage(size: 86))
        .resizable()
        .frame(width: 86, height: 86)
        .shadow(color: .orange.opacity(0.22), radius: 18, y: 8)

      VStack(spacing: 7) {
        Text("Meet Hank")
          .font(.system(size: 30, weight: .bold, design: .rounded))
        Text("A fast, local launcher for your Mac.")
          .font(.title3)
          .foregroundStyle(.secondary)
      }

      HStack(spacing: 9) {
        Text("⌥")
        Text("Space")
      }
      .font(.system(size: 16, weight: .semibold, design: .rounded))
      .padding(.horizontal, 17)
      .padding(.vertical, 10)
      .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))

      Text(
        "Hank keeps launcher and AI history on this Mac and asks for protected access only when you invoke a related feature. AI stays on-device unless you configure and choose an external provider. Use the menu-bar H for Settings or Quit."
      )
      .multilineTextAlignment(.center)
      .foregroundStyle(.secondary)
      .frame(maxWidth: 420)

      HStack(spacing: 12) {
        Button("Settings", action: onOpenSettings)
        Button("Get Started", action: onContinue)
          .keyboardShortcut(.defaultAction)
      }
    }
    .padding(38)
    .frame(width: 520, height: 430)
  }
}
