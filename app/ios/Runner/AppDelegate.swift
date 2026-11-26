import Flutter
import UIKit
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Show expiry reminders even while the app is open.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    // Background refresh of expiry reminders (task name in Info.plist and lib/src/core/reminders.dart).
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerLaunchHandlers()
    // iOS must know every background task at launch; without this, scheduling it from Dart aborts the app.
    // The identifier matches Info.plist (BGTaskSchedulerPermittedIdentifiers) and LocalReminders.backgroundTask.
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "in.ljmr.ljmr.reminder_refresh", frequency: NSNumber(value: 12 * 60 * 60))
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
