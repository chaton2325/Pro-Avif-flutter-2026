import Flutter
import UIKit

// Cycle de vie UIScene (obligatoire à partir d'iOS 27 pour une app compilée avec le SDK
// iOS 27 : sans lui, elle ne se lance pas). Code du migrateur officiel de Flutter
// (flutter_tools/lib/src/migrations/uiscene_migration.dart). Les plugins s'enregistrent
// quand le moteur Flutter implicite est prêt, plus dans didFinishLaunchingWithOptions.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
