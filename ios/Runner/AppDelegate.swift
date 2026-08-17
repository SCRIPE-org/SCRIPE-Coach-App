import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Channel name must match the Dart side (`ScreenPrivacy.channelName`)
  /// and the Android side (`MainActivity.CHANNEL_NAME`).
  private static let screenPrivacyChannelName = "com.scripe.coach/screen_privacy"

  /// The opaque cover shown over the app while backgrounded. `nil`
  /// whenever the app is in the foreground.
  private var privacyOverlay: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let screenPrivacyChannel = FlutterMethodChannel(
      name: AppDelegate.screenPrivacyChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    screenPrivacyChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      // Diagnostic only -- see ScreenPrivacy's Dart doc comment. The
      // protection itself does not depend on this ever being called.
      case "isEnabled":
        result(self?.privacyOverlay != nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Screenshot/backgrounding privacy (design spec 9.5)
  //
  // An opaque cover view is added over the key window the moment the app
  // enters the background, and removed just before it returns to the
  // foreground. Deliberately hooked on `applicationDidEnterBackground`/
  // `applicationWillEnterForeground` -- NOT `applicationWillResignActive`,
  // which also fires for transient interruptions (an incoming call,
  // Control Center, a system alert) and would flash the cover
  // unnecessarily on every one of those. `didEnterBackground` only fires
  // once the app has actually been backgrounded, which is when iOS takes
  // the app-switcher snapshot this cover exists to protect.

  override func applicationDidEnterBackground(_ application: UIApplication) {
    super.applicationDidEnterBackground(application)
    showPrivacyOverlay()
  }

  override func applicationWillEnterForeground(_ application: UIApplication) {
    hidePrivacyOverlay()
    super.applicationWillEnterForeground(application)
  }

  private func showPrivacyOverlay() {
    guard privacyOverlay == nil, let window = keyWindow() else { return }

    let overlay = UIView(frame: window.bounds)
    overlay.backgroundColor = .black
    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(overlay)
    privacyOverlay = overlay
  }

  private func hidePrivacyOverlay() {
    privacyOverlay?.removeFromSuperview()
    privacyOverlay = nil
  }

  /// Scene-based lookup (not the deprecated `UIApplication.shared.windows`
  /// / `.keyWindow`) -- this app's `Info.plist` declares a `SceneDelegate`
  /// (`FlutterSceneDelegate`) that owns window creation, so `self.window`
  /// on this `FlutterAppDelegate` is not populated.
  private func keyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow })
  }
}
