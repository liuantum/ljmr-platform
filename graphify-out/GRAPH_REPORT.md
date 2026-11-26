# Graph Report - LJMR  (2026-11-19)

## Corpus Check
- 105 files · ~82,169 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 38 file(s) not represented in the graph (top: (none) 11, .xml 7, .plist 4)
- WARNING: 38 of 175 files seen (22%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 1525 nodes · 2294 edges · 76 communities (54 shown, 22 thin omitted)
- Extraction: 100% EXTRACTED · 0% INFERRED · 0% AMBIGUOUS · INFERRED: 2 edges (avg confidence: 0.9)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- package.json
- widgets.dart
- customer_shell.dart
- reports_page.dart
- settings_page.dart
- environment
- admin_pages.dart
- format.dart
- public_shell.dart
- auth_screens.dart
- vehicles_page.dart
- api.dart
- index.ts
- StatelessWidget
- messaging.dart
- people_pages.dart
- session.dart
- vehicle_form.dart
- management_shell.dart
- State
- dependencies
- profile_page.dart
- document-templates.ts
- renewals_page.dart
- push.dart
- fines_page.dart
- LJMR — Lalitha JMR Transport Services
- automation_settings.dart
- main.dart
- db.ts
- payment-links.ts
- compilerOptions
- otp.ts
- config.dart
- alerts-engine.ts
- perione.ts
- http_client_web.dart
- ../core/api.dart
- vehicle_files.dart
- analysis_options.yaml
- format_test.dart
- checkout.dart
- vehicles.dart
- ui.dart
- challans_page.dart
- AppDelegate
- setup_platforms.sh
- backend/README.md
- db-init.sh
- db-start.sh
- db-stop.sh
- pg-env.sh
- rc_fields.dart
- LJMR — notes for Claude
- notifications_page.dart
- integration-secrets.ts
- documents_page.dart
- manifest.json
- MaterialPageRoute
- MainActivity.kt
- LaunchImage.imageset/README.md
- AuthScreen
- ForgotPasswordScreen
- _LoginForm
- _RegisterForm
- Json
- migrate-from-php.ts
- _AdSlider
- document_templates.dart
- CustomerShell
- VehicleFormScreen

## God Nodes (most connected - your core abstractions)
1. `Json` - 20 edges
2. `pool` - 16 edges
3. `environment` - 13 edges
4. `pushToAccount()` - 12 edges
5. `cardBack()` - 11 edges
6. `LJMR — Lalitha JMR Transport Services` - 11 edges
7. `scripts` - 11 edges
8. `dependencies` - 10 edges
9. `latin()` - 9 edges
10. `callPeriOneApi()` - 9 edges

## Surprising Connections (you probably didn't know these)
- `LJMR — notes for Claude` --references--> `requireRole()`  [INFERRED]
  CLAUDE.md → backend/src/index.ts
- `sendOtpOrFail()` --calls--> `requestOtp()`  [EXTRACTED]
  backend/src/index.ts → backend/src/otp.ts
- `loadGateway()` --calls--> `decryptIntegrationSecret()`  [EXTRACTED]
  backend/src/index.ts → backend/src/integration-secrets.ts
- `refreshLinkPayment()` --calls--> `fetchPaymentLinkStatus()`  [EXTRACTED]
  backend/src/index.ts → backend/src/payment-links.ts
- `refreshLinkPayment()` --calls--> `pushToAccount()`  [EXTRACTED]
  backend/src/index.ts → backend/src/push.ts

## Import Cycles
- 2-file cycle: `backend/src/alerts-engine.ts -> backend/src/index.ts -> backend/src/alerts-engine.ts`
- 2-file cycle: `backend/src/index.ts -> backend/src/otp.ts -> backend/src/index.ts`

## Communities (76 total, 22 thin omitted)

### Community 0 - "package.json"
Cohesion: 0.05
Nodes (46): dependencies, cors@^2.8.5, dotenv@^16.4.5, express@^5.1.0, nodemailer@^7.0.0, pg@^8.13.0, tsx@^4.19.0, devDependencies (+38 more)

### Community 1 - "widgets.dart"
Cohesion: 0.04
Nodes (44): actions, build, _busy, child, children, color, columns, confirm (+36 more)

### Community 2 - "customer_shell.dart"
Cohesion: 0.05
Nodes (35): account, _addVehicle, _banner, _changed, color, _count, createState, _current (+27 more)

### Community 3 - "reports_page.dart"
Cohesion: 0.11
Nodes (18): account, build, _busy, _columns, createState, _dateTone, dispose, _download (+10 more)

### Community 4 - "settings_page.dart"
Cohesion: 0.03
Nodes (58): _b, _base, _body, build, _busy, _c, _challan, _challanPath (+50 more)

### Community 5 - "environment"
Cohesion: 0.05
Nodes (41): build, depends_on, environment, restart, condition, environment, healthcheck, image (+33 more)

### Community 6 - "admin_pages.dart"
Cohesion: 0.05
Nodes (44): ActivityLogsPage, _ActivityLogsPageState, build, _busy, _create, createState, _date, dispose (+36 more)

### Community 7 - "format.dart"
Cohesion: 0.04
Nodes (39): _amber, amount, background, bad, color, date, days, daysUntil (+31 more)

### Community 8 - "public_shell.dart"
Cohesion: 0.05
Nodes (42): build, _busy, ContactPage, _ContactPageState, createState, _designation, dispose, _error (+34 more)

### Community 9 - "auth_screens.dart"
Cohesion: 0.04
Nodes (43): _accept, BrandHero, _busy, _code, _codeSent, compact, createState, dispose (+35 more)

### Community 10 - "vehicles_page.dart"
Cohesion: 0.05
Nodes (39): account, _add, _approval, _assign, _bulkAssign, _busy, _changed, _copyComplianceLink (+31 more)

### Community 11 - "api.dart"
Cohesion: 0.06
Nodes (24): ApiException, asMap, asMaps, baseUrl, _client, delete, getBytes, getMap (+16 more)

### Community 12 - "index.ts"
Cohesion: 0.06
Nodes (26): Account, allowedOrigins, AuthRequest, buildReceipt(), customerChallanChecks, downloadLinks, gatewayForTransaction(), kDocumentTypes (+18 more)

### Community 13 - "StatelessWidget"
Cohesion: 0.06
Nodes (30): _BhashSmsSettings, _BrandingSettings, _ChannelSettings, _GatewaySettings, _LegalSettings, _PaymentSettings, _PerioneSettings, SettingsPage (+22 more)

### Community 14 - "messaging.dart"
Cohesion: 0.06
Nodes (35): account, _alertSettings, _bandTone, _body, _broadcast, _broadcastChannel, build, _bulkChannel (+27 more)

### Community 15 - "people_pages.dart"
Cohesion: 0.08
Nodes (28): account, _add, _AddStaffDialog, _AddStaffDialogState, _busy, context, createState, CustomerDetailScreen (+20 more)

### Community 16 - "session.dart"
Cohesion: 0.06
Nodes (28): ApiClient, _accept, Account, _api, AppSession, channel, email, expire (+20 more)

### Community 17 - "vehicle_form.dart"
Cohesion: 0.07
Nodes (26): account, build, _busy, createState, _dateInput, _dateRc, _dates, dispose (+18 more)

### Community 18 - "management_shell.dart"
Cohesion: 0.08
Nodes (15): account, _adminSections, build, createState, _go, icon, _index, label (+7 more)

### Community 19 - "State"
Cohesion: 0.08
Nodes (32): _BhashSmsForm, _BhashSmsFormState, _BrandingForm, _BrandingFormState, _ChannelForm, _ChannelFormState, _GatewayForm, _GatewayFormState (+24 more)

### Community 20 - "dependencies"
Cohesion: 0.08
Nodes (25): dependencies, file_picker, firebase_core, firebase_messaging, flutter, flutter_secure_storage, http, image_picker (+17 more)

### Community 21 - "profile_page.dart"
Cohesion: 0.10
Nodes (18): build, _busy, _c, createState, _current, dispose, _isCustomer, _next (+10 more)

### Community 22 - "document-templates.ts"
Cohesion: 0.08
Nodes (54): pdfkit@^0.17.2, qrcode@^1.5.4, buildDlCardPdf(), buildRcCardPdf(), buildTemplatePdf(), CARD, cardBack(), cardFields() (+46 more)

### Community 23 - "renewals_page.dart"
Cohesion: 0.11
Nodes (14): account, _BarChart, build, DashboardPage, items, account, build, createState (+6 more)

### Community 24 - "push.dart"
Cohesion: 0.13
Nodes (8): _available, instance, PushService, register, _send, _started, _token, unregister

### Community 25 - "fines_page.dart"
Cohesion: 0.15
Nodes (9): account, build, _busy, createState, dispose, initialVehicle, _lookup, _number (+1 more)

### Community 26 - "LJMR — Lalitha JMR Transport Services"
Cohesion: 0.15
Nodes (12): 10. Code memory with Graphify, 1. One-time setup on your Mac, 2. Start the backend and the local database, 3. Run the app, 4. Who sees what, 5. Deploy on Coolify, 6. Release the mobile apps, 7. Online payments (+4 more)

### Community 27 - "automation_settings.dart"
Cohesion: 0.05
Nodes (45): _addDay, AlertAutomationPanel, _AlertForm, _AlertFormState, _autoApprove, build, _busy, _channels (+37 more)

### Community 28 - "main.dart"
Cohesion: 0.17
Nodes (5): build, LjmrApp, main, RootGate, _UseWebPortal

### Community 29 - "db.ts"
Cohesion: 0.10
Nodes (20): bcryptjs@^3.0.3, ask(), askHidden(), rl, pool, app, fetchReportData(), generateReportCsv() (+12 more)

### Community 30 - "payment-links.ts"
Cohesion: 0.32
Nodes (11): call(), cashfreeBase(), cashfreeHeaders(), createPaymentLink(), fetchPaymentLinkStatus(), GatewayConfig, LinkRequest, LinkResult (+3 more)

### Community 31 - "compilerOptions"
Cohesion: 0.18
Nodes (10): compilerOptions, esModuleInterop, module, moduleResolution, noEmit, skipLibCheck, strict, target (+2 more)

### Community 32 - "otp.ts"
Cohesion: 0.24
Nodes (10): sendNotification(), sendOtpOrFail(), checkRateLimits(), ipRequestHistory, normalizeMobile(), OtpRequestResult, OtpVerifyResult, phoneRequestHistory (+2 more)

### Community 33 - "config.dart"
Cohesion: 0.22
Nodes (4): _apiBase, AppConfig, isMobileApp, pushEnabled

### Community 34 - "alerts-engine.ts"
Cohesion: 0.17
Nodes (19): AlertEngineStats, AlertPreviewItem, collectPendingAlerts(), dispatchAlerts(), getAlertSettings(), MONITORED_DOCUMENTS, pickTemplateForThreshold(), pruneOldMessageLogs() (+11 more)

### Community 35 - "perione.ts"
Cohesion: 0.16
Nodes (23): verifyInBackground(), callPeriOneApi(), cleanStringVal(), computeVerificationDiff(), FIELD_LABELS, getPeriOneBaseConfig(), locateRcRecord(), mapRcRecord() (+15 more)

### Community 37 - "../core/api.dart"
Cohesion: 0.33
Nodes (4): asMap, data, lookupVehicle, number

### Community 38 - "vehicle_files.dart"
Cohesion: 0.11
Nodes (13): allowUpload, build, _busy, canDeleteAll, createState, _delete, _mimeOf, _reload (+5 more)

### Community 39 - "analysis_options.yaml"
Cohesion: 0.33
Nodes (5): analyzer, exclude, include, linter, rules

### Community 41 - "checkout.dart"
Cohesion: 0.04
Nodes (45): build, _busy, _check, CheckoutScreen, _CheckoutScreenState, _checks, createState, didChangeAppLifecycleState (+37 more)

### Community 42 - "vehicles.dart"
Cohesion: 0.04
Nodes (44): _add, AddVehicleScreen, _AddVehicleScreenState, _altPhone, _busy, chosen, createState, _dates (+36 more)

### Community 43 - "ui.dart"
Cohesion: 0.05
Nodes (32): action, approval, at, best, build, child, color, d (+24 more)

### Community 44 - "challans_page.dart"
Cohesion: 0.12
Nodes (16): build, _busy, challan, _ChallanCard, ChallanList, _check, createState, go (+8 more)

### Community 45 - "AppDelegate"
Cohesion: 0.12
Nodes (6): AppDelegate, SceneDelegate, RunnerTests, Flutter, Testing, UIKit

### Community 52 - "rc_fields.dart"
Cohesion: 0.09
Nodes (20): build, _cell, extra, _heading, isLifetimeTax, key, kind, kRcFields (+12 more)

### Community 53 - "LJMR — notes for Claude"
Cohesion: 0.33
Nodes (5): requireRole(), Checks before finishing a change, Code memory (Graphify), graphify, LJMR — notes for Claude

### Community 54 - "notifications_page.dart"
Cohesion: 0.15
Nodes (8): build, createState, item, _look, _NotificationTile, onTap, _readAll, _reload

### Community 55 - "integration-secrets.ts"
Cohesion: 0.32
Nodes (5): syncChallansFromPerione(), decryptIntegrationSecret(), encryptIntegrationSecret(), encryptionKey(), secretEqualHex()

### Community 56 - "documents_page.dart"
Cohesion: 0.14
Nodes (10): createState, initialVehicleId, kDigiLocker, kParivahan, onPaid, RegistrationFeeBanner, _reload, _selected (+2 more)

### Community 57 - "manifest.json"
Cohesion: 0.18
Nodes (10): background_color, description, display, icons, name, orientation, prefer_related_applications, short_name (+2 more)

### Community 58 - "MaterialPageRoute"
Cohesion: 0.20
Nodes (9): build, build, _openNotifications, build, _open, build, _save, build (+1 more)

### Community 70 - "Json"
Cohesion: 0.12
Nodes (12): Json, build, clearDocumentTemplateCache, DownloadButtons, _icons, _loadTemplates, opened, openExternal (+4 more)

### Community 71 - "migrate-from-php.ts"
Cohesion: 0.21
Nodes (11): analyzeDump(), applyMigration(), cleanVal(), __dirname, __filename, MigrationSummary, normalizeBcryptHash(), normalizePhone() (+3 more)

### Community 73 - "document_templates.dart"
Cohesion: 0.07
Nodes (26): build, _busy, _c, _certificate, createState, _d, data, dispose (+18 more)

## Knowledge Gaps
- **762 isolated node(s):** `_gap`, `data`, `notice`, `_d`, `_key` (+757 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 1011 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **22 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Json` connect `Json` to `widgets.dart`, `settings_page.dart`, `public_shell.dart`, `auth_screens.dart`, `vehicles_page.dart`, `api.dart`, `messaging.dart`, `people_pages.dart`, `vehicle_form.dart`, `profile_page.dart`, `automation_settings.dart`, `vehicle_files.dart`, `checkout.dart`, `vehicles.dart`, `challans_page.dart`, `rc_fields.dart`, `notifications_page.dart`, `documents_page.dart`, `document_templates.dart`?**
  _High betweenness centrality (0.048) - this node is a cross-community bridge._
- **What connects `_gap`, `data`, `notice` to the rest of the system?**
  _762 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `package.json` be split into smaller, more focused modules?**
  _Cohesion score 0.0545790934320074 - nodes in this community are weakly interconnected._
- **Why does `dotenv` connect `db.ts` to `package.json`, `index.ts`, `migrate-from-php.ts`?**
  _High betweenness centrality (0.004) - this node is a cross-community bridge._
- **Should `widgets.dart` be split into smaller, more focused modules?**
  _Cohesion score 0.044444444444444446 - nodes in this community are weakly interconnected._
- **Should `customer_shell.dart` be split into smaller, more focused modules?**
  _Cohesion score 0.047619047619047616 - nodes in this community are weakly interconnected._
- **Should `reports_page.dart` be split into smaller, more focused modules?**
  _Cohesion score 0.10526315789473684 - nodes in this community are weakly interconnected._