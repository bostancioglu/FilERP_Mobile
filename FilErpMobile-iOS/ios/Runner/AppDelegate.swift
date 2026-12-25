import Flutter
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var bildirimKanali: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    bildirimKanali = FlutterMethodChannel(
      name: "filerp/bildirim",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    bildirimKanali?.setMethodCallHandler { call, result in
      switch call.method {
      case "anahtarOku":
        result(AnahtarDeposu.oku())
      case "anahtarYaz":
        let oldu = AnahtarDeposu.yaz(call.arguments as? String ?? "")
        result(oldu ? nil : FlutterError(code: "bildirim", message: "Keychain", details: nil))
      case "anahtarSil":
        AnahtarDeposu.sil()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Bildirim gönderim anahtarı yalnızca bu telefonun Keychain'inde durur.
private enum AnahtarDeposu {
  private static let kimlik: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "filerp_bildirim",
    kSecAttrAccount: "gonderim_anahtari",
  ]

  static func oku() -> String? {
    var sorgu = kimlik
    sorgu[kSecReturnData] = true
    var sonuc: CFTypeRef?
    guard SecItemCopyMatching(sorgu as CFDictionary, &sonuc) == errSecSuccess,
      let veri = sonuc as? Data
    else { return nil }
    return String(data: veri, encoding: .utf8)
  }

  static func yaz(_ metin: String) -> Bool {
    sil()
    var kayit = kimlik
    kayit[kSecValueData] = Data(metin.utf8)
    kayit[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(kayit as CFDictionary, nil) == errSecSuccess
  }

  static func sil() {
    SecItemDelete(kimlik as CFDictionary)
  }
}
