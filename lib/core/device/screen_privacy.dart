import 'package:flutter/services.dart';

/// Dart-side handle for the native screenshot/background-snapshot
/// protection described in design spec 9.5 ("Screenshot/backgrounding
/// policy").
///
/// Both platforms' actual protection is applied entirely by native code,
/// unconditionally, with **no Dart round trip required** for the
/// protection itself to be active:
/// - **Android**: `FLAG_SECURE` is set exactly once in
///   `MainActivity.onCreate` -- before any Dart code runs -- and is never
///   cleared or re-applied. Deliberately never toggled: Flutter renders
///   the whole app inside a single Android window, so toggling the flag
///   around specific screens (e.g. "only protect the evaluation screen")
///   is OWASP's documented failure mode for this control -- the flag can
///   end up off during exactly the transition frame a screen recording
///   would capture. Blanket, permanent protection for the whole app is
///   the safe choice for youth-sports data.
/// - **iOS**: `AppDelegate` adds/removes an opaque cover view in response
///   to `applicationDidEnterBackground`/`applicationWillEnterForeground`
///   -- deliberately not `applicationWillResignActive`, which also fires
///   for transient interruptions (an incoming call, Control Center, a
///   system alert) and would flash the cover unnecessarily on every one
///   of those.
///
/// This class is the method-channel *skeleton* on the Dart side: own code
/// only, no third-party package (`screen_protector`/`no_screenshot`
/// candidates were rejected -- their native source is not yet audited,
/// design spec 9.5). There is currently nothing for the app to actively
/// call for the protection to work, since both platforms self-manage; the
/// channel exists so [isEnabled] has something real to query for
/// diagnostics/QA, and so a future feature that *does* need a Dart->native
/// call (e.g. a settings toggle) has a channel to extend instead of
/// needing one added from scratch.
class ScreenPrivacy {
  const ScreenPrivacy([MethodChannel? channel])
    : _channel = channel ?? _defaultChannel;

  static const _defaultChannel = MethodChannel(channelName);

  /// Must match the channel name registered natively in both
  /// `MainActivity.kt` (`configureFlutterEngine`) and `AppDelegate.swift`
  /// (`didInitializeImplicitFlutterEngine`).
  static const channelName = 'com.scripe.coach/screen_privacy';

  final MethodChannel _channel;

  /// Whether the native screenshot/recording protection is confirmed
  /// active right now. Diagnostic only -- nothing in the app depends on
  /// this returning `true` for the protection itself to work, since both
  /// platforms apply it unconditionally on their own (see class doc
  /// comment).
  ///
  /// On Android this reports the real, current `FLAG_SECURE` state of the
  /// window, which is `true` any time after `onCreate` has run. On iOS
  /// this reports whether the cover view happens to be present at the
  /// moment of the call -- which in practice means `false` whenever Dart
  /// is actually able to answer a method channel call, since the cover
  /// only exists while backgrounded (and the app is normally suspended,
  /// not running Dart, while backgrounded). That asymmetry is expected,
  /// not a bug: iOS's real protection is the background/foreground hook
  /// itself, not something this query can usefully observe from the
  /// foreground.
  ///
  /// Returns `false` on any [PlatformException]/[MissingPluginException]
  /// (e.g. every host `flutter test` runs under, which has no native
  /// platform at all) rather than throwing -- this is a diagnostic, not a
  /// security-critical read, so callers should not need a try/catch.
  Future<bool> isEnabled() async {
    try {
      final result = await _channel.invokeMethod<bool>('isEnabled');
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
