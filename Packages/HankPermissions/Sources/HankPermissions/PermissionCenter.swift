import AVFoundation
import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation
import HankKernel
import Speech

public enum PermissionStatus: String, Hashable, Codable, Sendable {
  case notDetermined
  case denied
  case authorized
  case restartRequired
  case unavailable
}

public struct PermissionRequirement: Hashable, Codable, Sendable {
  public let kind: PermissionKind
  public let automationBundleIdentifier: String?
  public let explanation: String

  public init(
    kind: PermissionKind,
    automationBundleIdentifier: String? = nil,
    explanation: String
  ) {
    self.kind = kind
    self.automationBundleIdentifier = automationBundleIdentifier
    self.explanation = explanation
  }
}

public struct PermissionSnapshot: Hashable, Codable, Sendable {
  public let statuses: [PermissionKind: PermissionStatus]

  public init(statuses: [PermissionKind: PermissionStatus]) {
    self.statuses = statuses
  }
}

public actor PermissionCenter {
  private var restartRequired: Set<PermissionKind> = []
  private var automationStatuses: [String: PermissionStatus] = [:]

  public init() {}

  public func snapshot() async -> PermissionSnapshot {
    var values: [PermissionKind: PermissionStatus] = [:]
    for kind in PermissionKind.allCases {
      values[kind] = await status(for: kind)
    }
    return PermissionSnapshot(statuses: values)
  }

  public func status(
    for kind: PermissionKind,
    automationBundleIdentifier: String? = nil
  ) async -> PermissionStatus {
    if restartRequired.contains(kind) { return .restartRequired }
    switch kind {
    case .inputMonitoring:
      return CGPreflightListenEventAccess() ? .authorized : .denied
    case .eventPosting:
      return AXIsProcessTrusted() && CGPreflightPostEventAccess() ? .authorized : .denied
    case .screenRecording:
      return CGPreflightScreenCaptureAccess() ? .authorized : .denied
    case .microphone:
      switch AVCaptureDevice.authorizationStatus(for: .audio) {
      case .authorized: return .authorized
      case .notDetermined: return .notDetermined
      case .denied, .restricted: return .denied
      @unknown default: return .unavailable
      }
    case .speechRecognition:
      switch SFSpeechRecognizer.authorizationStatus() {
      case .authorized: return .authorized
      case .notDetermined: return .notDetermined
      case .denied, .restricted: return .denied
      @unknown default: return .unavailable
      }
    case .automation:
      guard let automationBundleIdentifier else { return .notDetermined }
      return automationStatuses[automationBundleIdentifier] ?? .notDetermined
    }
  }

  @discardableResult
  public func request(
    _ kind: PermissionKind,
    automationBundleIdentifier: String? = nil
  ) async -> PermissionStatus {
    switch kind {
    case .inputMonitoring:
      _ = CGRequestListenEventAccess()
    case .eventPosting:
      let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
      _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    case .screenRecording:
      if CGRequestScreenCaptureAccess() {
        restartRequired.insert(.screenRecording)
        return .restartRequired
      }
    case .microphone:
      _ = await AVCaptureDevice.requestAccess(for: .audio)
    case .speechRecognition:
      _ = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { status in
          continuation.resume(returning: status)
        }
      }
    case .automation:
      guard let automationBundleIdentifier else { return .notDetermined }
      automationStatuses[automationBundleIdentifier] = .authorized
      return .authorized
    }
    return await status(
      for: kind,
      automationBundleIdentifier: automationBundleIdentifier
    )
  }

  public nonisolated static func settingsURL(for kind: PermissionKind) -> URL? {
    let anchor: String
    switch kind {
    case .inputMonitoring: anchor = "Privacy_ListenEvent"
    case .eventPosting: anchor = "Privacy_Accessibility"
    case .screenRecording: anchor = "Privacy_ScreenCapture"
    case .microphone: anchor = "Privacy_Microphone"
    case .speechRecognition: anchor = "Privacy_SpeechRecognition"
    case .automation: anchor = "Privacy_Automation"
    }
    return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
  }
}
