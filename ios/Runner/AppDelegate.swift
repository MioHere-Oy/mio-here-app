import Flutter
import UIKit
import Security
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    RecoveryVaultBridge.install(engineBridge.applicationRegistrar.messenger())
    let key = FlutterDartProject.lookupKey(forAsset: "assets/maps/helsinki.tmap")
    MioHereTmapBridge.install(
      messenger: engineBridge.applicationRegistrar.messenger(),
      bundledMapPath: Bundle.main.path(forResource: key, ofType: nil)
    )
  }
}

private enum RecoveryVaultBridge {
  private static let queue = DispatchQueue(label: "miohere.recovery-vault")
  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "miohere.device-recovery.v1",
     kSecAttrAccount as String: "credentials"]
  }
  static func install(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "miohere/recovery-vault", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      queue.async {
        do {
          var output: String? = nil
          switch call.method {
          case "read":
            var request = query
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            let status = SecItemCopyMatching(request as CFDictionary, &item)
            if status != errSecItemNotFound {
              guard status == errSecSuccess, let data = item as? Data,
                    data.count <= 1048576, let text = String(data: data, encoding: .utf8) else {
                throw NSError(domain: "MioHereRecoveryVault", code: 1)
              }
              output = text
            }
          case "write":
            guard let args = call.arguments as? [String: Any], let text = args["value"] as? String,
                  let data = text.data(using: .utf8), data.count <= 1048576 else {
              throw NSError(domain: "MioHereRecoveryVault", code: 2)
            }
            let update = [kSecValueData as String: data]
            var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            if status == errSecItemNotFound {
              var request = query
              request[kSecValueData as String] = data
              request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
              status = SecItemAdd(request as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw NSError(domain: "MioHereRecoveryVault", code: 3) }
          default:
            throw NSError(domain: "MioHereRecoveryVault", code: 4)
          }
          let value = output
          DispatchQueue.main.async { result(value) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "RECOVERY_VAULT", message: "Saved recovery credentials are unavailable", details: nil))
          }
        }
      }
    }
  }
}
