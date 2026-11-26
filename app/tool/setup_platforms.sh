#!/usr/bin/env bash
# Generates the android/, ios/ and web/ folders with `flutter create` and applies the LJMR settings.
# Safe to run again: it only adds what is missing.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v flutter >/dev/null || { echo "Flutter is not installed. See https://docs.flutter.dev/get-started/install"; exit 1; }

flutter create --platforms=android,ios,web --org in.ljmr --project-name ljmr .
# `flutter create` adds a counter-app test and a placeholder README that don't belong to this project.
if grep -q 'MyApp' test/widget_test.dart 2>/dev/null; then rm test/widget_test.dart; fi
if grep -q 'A new Flutter project' README.md 2>/dev/null; then rm README.md; fi
flutter pub get

python3 - <<'PY'
import re, pathlib

# ---- Android: internet access, links/PDFs open in other apps, plain HTTP only in debug builds.
main = pathlib.Path('android/app/src/main/AndroidManifest.xml')
s = main.read_text()
if 'android.permission.INTERNET' not in s:
    s = s.replace('<manifest xmlns:android="http://schemas.android.com/apk/res/android">',
                  '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <uses-permission android:name="android.permission.INTERNET"/>', 1)
if '<data android:scheme="https"/>' not in s:
    block = ('    <queries>\n'
             '        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>\n'
             '        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="http"/></intent>\n'
             '    </queries>\n')
    intents = ''.join(line + '\n' for line in block.splitlines()[1:-1])
    if '<queries>' in s:
        s = s.replace('<queries>', '<queries>\n' + intents, 1)
    else:
        s = s.replace('</manifest>', block + '</manifest>')
s = re.sub(r'android:label="[^"]*"', 'android:label="JMR Transport"', s, count=1)
main.write_text(s)

debug = pathlib.Path('android/app/src/debug/AndroidManifest.xml')
d = debug.read_text()
if 'usesCleartextTraffic' not in d:
    d = d.replace('</manifest>', '    <application android:usesCleartextTraffic="true"/>\n</manifest>')
    debug.write_text(d)

# ---- Android: flutter_local_notifications needs minSdk 24 and core library desugaring.
for name in ('android/app/build.gradle.kts', 'android/app/build.gradle'):
    g = pathlib.Path(name)
    if g.exists():
        t = g.read_text()
        t = re.sub(r'minSdk\s*=\s*(flutter\.minSdkVersion|\d+)', 'minSdk = 24', t)
        t = re.sub(r'minSdkVersion\s+(flutter\.minSdkVersion|\d+)', 'minSdkVersion 24', t)
        t = re.sub(r'compileSdk\s*=\s*flutter\.compileSdkVersion', 'compileSdk = 37', t)
        if name.endswith('.kts') and 'isCoreLibraryDesugaringEnabled' not in t:
            t = t.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
            t += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
        g.write_text(t)

# ---- Android: scheduled expiry reminders (permission prompt on Android 13+, re-scheduled after a restart).
s = main.read_text()
if 'POST_NOTIFICATIONS' not in s:
    s = s.replace('<uses-permission android:name="android.permission.INTERNET"/>',
                  '<uses-permission android:name="android.permission.INTERNET"/>\n'
                  '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
                  '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>', 1)
if 'ScheduledNotificationReceiver' not in s:
    s = s.replace('</application>',
                  '    <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />\n'
                  '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
                  '            <intent-filter>\n'
                  '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
                  '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
                  '                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>\n'
                  '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
                  '            </intent-filter>\n'
                  '        </receiver>\n'
                  '    </application>', 1)
main.write_text(s)

# ---- iOS: show reminders while the app is open.
delegate = pathlib.Path('ios/Runner/AppDelegate.swift')
if delegate.exists():
    a = delegate.read_text()
    if 'UNUserNotificationCenter' not in a:
        a = a.replace('import UIKit', 'import UIKit\nimport UserNotifications', 1)
        a = a.replace('    return super.application(', '    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate\n    return super.application(', 1)
        delegate.write_text(a)
    a = delegate.read_text()
    if 'workmanager_apple' not in a:
        a = a.replace('import UserNotifications', 'import UserNotifications\nimport workmanager_apple', 1)
        a = a.replace('    return super.application(',
                      '    WorkmanagerPlugin.setPluginRegistrantCallback { registry in\n      GeneratedPluginRegistrant.register(with: registry)\n    }\n'
                      '    WorkmanagerPlugin.registerLaunchHandlers()\n'
                      '    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "in.ljmr.ljmr.reminder_refresh", frequency: NSNumber(value: 12 * 60 * 60))\n'
                      '    return super.application(', 1)
        delegate.write_text(a)

# ---- iOS: background refresh of expiry reminders.
p = plist.read_text()
if 'BGTaskSchedulerPermittedIdentifiers' not in p:
    p = p.replace('<dict>', '<dict>\n\t<key>BGTaskSchedulerPermittedIdentifiers</key>\n\t<array>\n\t\t<string>in.ljmr.ljmr.reminder_refresh</string>\n\t</array>'
                  '\n\t<key>UIBackgroundModes</key>\n\t<array>\n\t\t<string>fetch</string>\n\t</array>', 1)
    plist.write_text(p)

# ---- iOS: photo library permission text for payment screenshots; allow plain HTTP to the local API in debug.
plist = pathlib.Path('ios/Runner/Info.plist')
p = plist.read_text()
if 'NSPhotoLibraryUsageDescription' not in p:
    p = p.replace('<dict>', '<dict>\n\t<key>NSPhotoLibraryUsageDescription</key>\n\t<string>Choose a payment screenshot to send to JMR.</string>'
                  '\n\t<key>NSAppTransportSecurity</key>\n\t<dict>\n\t\t<key>NSAllowsLocalNetworking</key>\n\t\t<true/>\n\t</dict>', 1)
p = re.sub(r'(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)', r'\1JMR Transport\2', p)
plist.write_text(p)

# ---- Web: page title and description.
index = pathlib.Path('web/index.html')
h = index.read_text()
h = re.sub(r'<title>.*?</title>', '<title>JMR Transport Services</title>', h, flags=re.S)
h = re.sub(r'<meta name="description" content="[^"]*">', '<meta name="description" content="Track vehicle insurance, fitness, PUC, tax and permit dates with Lalitha JMR Transport Services.">', h)
index.write_text(h)
manifest = pathlib.Path('web/manifest.json')
if manifest.exists():
    m = manifest.read_text().replace('"name": "ljmr"', '"name": "JMR Transport Services"').replace('"short_name": "ljmr"', '"short_name": "JMR"')
    manifest.write_text(m)
print('Platform settings applied.')
PY
echo "Done. Next: flutter run -d chrome   (or an Android/iOS device)"
