# Personal Finance Companion (iOS)

Native Swift 6 / SwiftUI companion app for iOS 18+ (tailored for iPhone 17 Pro Max) that authenticates with Google, syncs `mobile_catalog.json` from `My Drive / PersonalFinanceApp/`, and appends logged transactions to `mobile_transactions.json`.

## Project Structure

- `PersonalFinanceCompanion/PersonalFinanceCompanion.xcodeproj` — Xcode 27 project with `GoogleSignIn-iOS` (`10.1.0+`) wired via Swift Package Manager.
- `PersonalFinanceCompanion/Info.plist` — Target `Info.plist` with `GIDClientID` and `CFBundleURLTypes` (`REVERSED_CLIENT_ID`) placeholders.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/PersonalFinanceCompanionApp.swift` — `@main` SwiftUI entry point, `.onOpenURL` OAuth callback handler, and session restoration.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Models/FinanceModels.swift` — `Codable` models for `mobile_catalog.json` and `mobile_transactions.json`, currency/date formatters, and sample preview data.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Services/GoogleAuthService.swift` — `GoogleSignIn-iOS` async/await authentication, token refresh, and Drive scope verification.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Services/GoogleDriveService.swift` — `URLSession` Google Drive REST API v3 client for folder lookup, catalog download, and `mobile_transactions.json` creation/append.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/ViewModels/AppViewModel.swift` — Root `@Observable` state coordinator for authentication, Drive sync, Demo Mode, alerts, and confirmation toast banners.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/ViewModels/AddTransactionViewModel.swift` — Dynamic form state, category filtering, internal/external transfer rules, validation, and transaction payload builder.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/FinanceTheme.swift` — Hex color parser, category color badges, and toast confirmation banner.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/LoginView.swift` — Sign-in landing screen with Demo Mode, sync progress, and missing-catalog recovery.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/HomeView.swift` — Dashboard with user greeting, sync status, account/category counts, Demo Mode JSON preview, and thumb-reachable **Add Transaction** button.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/AddTransactionView.swift` — Dynamic `Form` for `debit` (Expense), `credit` (Income), and `transfer` (Internal / External).
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Models/AIFinanceModels.swift` — Receipt split/merge penny-exact calculator, fuzzy account/category matching, and deterministic fallback parser.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Services/ReceiptOCRService.swift` — Spatial row-clustering `Vision` OCR for bill/receipt photos.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Services/OnDeviceAIService.swift` — Native iOS `FoundationModels` (`@Generable`) parser for receipts and multilingual voice/natural-language JSON generation.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Services/SpeechTranscriberService.swift` — On-device `Speech` + `AVAudioEngine` live voice transcription.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/ReceiptScannerSheet.swift` — Camera/photo bill scanner with **Split by Category** vs **Merge into Single** toggle before Drive upload.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/VoiceQuickEntrySheet.swift` — Voice & natural-language transaction translator with live JSON preview.
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Services/ProfileStorageService.swift` — Per-profile `UserDefaults` cache (`activeProfileId`, `profiles.json`, per-profile catalogs, and isolated offline pending queues).
- `PersonalFinanceCompanion/PersonalFinanceCompanion/Views/ProfileSwitcherSheet.swift` — Read-only profile switcher sheet with currency badges and refresh action.
- `Config/profiles.sample.json` — Sample multi-profile manifest (`US Finances` USD & `India Finances` INR).
- `Config/Info.plist.example` — Template `Info.plist` keys for `GIDClientID` and `CFBundleURLTypes`.
- `Config/mobile_catalog.sample.json` — Sample `mobile_catalog.json` payload for seeding `My Drive / PersonalFinanceApp /` during live Drive testing.

## Google Cloud Console Setup

1. Open [Google Cloud Console](https://console.cloud.google.com/) and select (or create) your project.
2. Enable the **Google Drive API** (`APIs & Services > Library > Google Drive API`).
3. Configure the **OAuth Consent Screen** (`APIs & Services > OAuth consent screen`):
   - Add the Google Drive scope: `https://www.googleapis.com/auth/drive` (recommended so the iOS app can locate and read the existing `PersonalFinanceApp` folder created by the companion web app).
   - If both the web app and iOS app share the same Google Cloud project and OAuth client ownership permits it, `https://www.googleapis.com/auth/drive.file` is also accepted by `GoogleAuthService`.
   - Add your Google account under **Test users** while the app is in Testing mode.
4. Create an **iOS OAuth 2.0 Client ID** (`APIs & Services > Credentials > Create Credentials > OAuth client ID > Application type: iOS`):
   - Set **Bundle ID** to match your Xcode target (e.g., `com.example.PersonalFinanceCompanion`).
   - Copy the generated **Client ID** (`<PREFIX>.apps.googleusercontent.com`) and **iOS URL scheme** (`com.googleusercontent.apps.<PREFIX>`).

## Xcode Setup

The Xcode project at `PersonalFinanceCompanion/PersonalFinanceCompanion.xcodeproj` is already configured with folder synchronization, **Swift 6.0**, **iOS 18.0+** deployment target, and **GoogleSignIn-iOS** (`10.1.0+`).

1. Open `PersonalFinanceCompanion/PersonalFinanceCompanion.xcodeproj` in Xcode.
2. To test **Demo Mode** immediately without Google OAuth, select an iPhone simulator and press **`Cmd + R`**.
3. To enable **Live Google Sign-In & Drive Sync**, update `PersonalFinanceCompanion/Info.plist`:
   - Set `GIDClientID` (`String`) to `YOUR_IOS_CLIENT_ID.apps.googleusercontent.com`.
   - Set `CFBundleURLTypes > Item 0 > CFBundleURLSchemes > Item 0` to `com.googleusercontent.apps.YOUR_IOS_CLIENT_ID`.

## Testing the App

### Instant Simulator Testing (Demo Mode — No OAuth Required)

1. Run the app on an **iPhone 17 Pro Max** simulator in Xcode.
2. Tap **Try Demo Mode (No OAuth Needed)** on `LoginView`.
3. The dashboard loads `MobileCatalog.sample` (`USD`, 2 accounts, 3 categories).
4. Tap **Add Transaction** to test **Expense** (`debit`), **Income** (`credit`), **Internal Transfer**, and **External Transfer** forms.
5. Each saved transaction updates the **Inbox** count and renders the exact generated `mobile_transactions.json` payload directly on `HomeView`.

### Live Google Drive Testing

1. Complete the **Google Cloud Console Setup** and `Info.plist` configuration above.
2. In your Google Drive, create a folder named `PersonalFinanceApp` and upload `Config/mobile_catalog.sample.json` renamed to `mobile_catalog.json` (or sync it from your companion web app).
3. Run on Simulator or device, tap **Sign in with Google**, and verify that saving transactions creates and appends `My Drive / PersonalFinanceApp / mobile_transactions.json`.
