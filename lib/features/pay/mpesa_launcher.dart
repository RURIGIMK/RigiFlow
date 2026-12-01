import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

enum HandoffResult { mpesaApp, mySafaricomApp, ussdDialer, failed }

/// Hands a payment over to Safaricom. RigiFlow never moves money: it
/// opens the M-PESA app (or the *334# menu) and you confirm with your PIN
/// there. Safaricom publishes no deep link that pre-fills a payment, so
/// the details are copied for pasting instead.
class MpesaLauncher {
  static const mpesaPackage = 'com.safaricom.mpesa.lifestyle';
  static const mySafaricomPackage = 'com.safaricom.mysafaricom';
  static const _channel = MethodChannel('rigiflow/launcher');

  static Future<HandoffResult> openMpesa({bool preferUssd = false}) async {
    if (!preferUssd) {
      try {
        final opened = await _channel.invokeMethod<String>('openFirstInstalled', {
          'packages': [mpesaPackage, mySafaricomPackage],
        });
        if (opened == mpesaPackage) return HandoffResult.mpesaApp;
        if (opened == mySafaricomPackage) return HandoffResult.mySafaricomApp;
      } on PlatformException {
        // Fall through to USSD.
      } on MissingPluginException {
        // Not on Android.
      }
    }
    return dialUssd();
  }

  /// Opens the dialer with *334# typed in; you press call.
  static Future<HandoffResult> dialUssd() async {
    final ok = await launchUrl(Uri(scheme: 'tel', path: '*334#'));
    return ok ? HandoffResult.ussdDialer : HandoffResult.failed;
  }

  static Future<bool> isMpesaInstalled() async {
    try {
      return await _channel.invokeMethod<bool>('isInstalled', {'package': mpesaPackage}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
