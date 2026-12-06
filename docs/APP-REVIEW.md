# Hera: App Review submission package

Everything needed to submit Hera 1.0 for App Review on iPhone, iPad and Mac. It builds on
`docs/COMPLIANCE.md` (privacy, AI disclosure, subscriptions, crisis safety) and replaces the App
Store Connect parts of `docs/APP-STORE-READINESS.md` where they differ (the name, mainly).

Status: ✅ done in code · ⚠️ owner action · ℹ️ checked, nothing to change

Nothing here has been tried on a real iPhone, iPad or Mac in this pass. It was checked by building
for iOS and macOS (Release), by unit tests, and by reading the code. Section 6 lists what to try on
real devices before you press Submit.

---

## 1. Checklist by guideline

### 2.1 App completeness and 2.2 beta

| | What | Where |
|---|---|---|
| ✅ | **No "Coming soon".** Accounts shows Instagram & Facebook, X, eBay and Outlook only when the server can connect them (or one is already connected, so it can be disconnected). Today the production server can connect only Bluesky, so a reviewer sees Bluesky plus "You post these yourself" (LinkedIn). | `AccountsView.shows(_:)` |
| ✅ | **No eBay without eBay.** The "Sell this on eBay" idea on Create, and Snap it's "Sell it on eBay" button and note, show only when eBay can be connected. | `AppModel.canSellOnEbay`, `AssistantView.visibleSuggestions`, `SnapSheet.productView` |
| ✅ | **Outlook hidden when not configured.** The Accounts section already was; Settings → Email no longer mentions "Send from Outlook" unless Outlook can be connected. Settings → Email itself shows only when the Outlook app is installed (it picks which mail app opens). | `SettingsView.emailSection` |
| ℹ️ | **Developer token / staging access** is already compiled out of Release builds: the Advanced section is `#if DEBUG`, and `AppModel.init` ignores and clears any token in Release, so "Developer token" / "Staging access" can't appear. Real people sign in with Apple only. | `SettingsView`, `AppModel.init` |
| ℹ️ | **No "beta", "TestFlight", "staging", placeholder or test text** in any user-facing app string (searched all of `app/`). The website's "Get Hera" button shows TestFlight only if `TESTFLIGHT_URL` is set; production shows neither today. | `server/marketing.ts` |
| ℹ️ | **Settings → Voice → Talk diagnostics** stays: it's a support tool (copy the last steps of a conversation to send to support), not test UI. | |
| ✅ | "Instagram posts need one" removed from the Photo button's help text (Instagram isn't connectable yet). | `AssistantView` |

### 3.1.1 / 3.1.2 In-app purchase (Hera Pro)

| | What | Where |
|---|---|---|
| ✅ | **Hera Pro appears only when the App Store returns its products.** `HeraPro.loadProducts()` asks StoreKit at launch and again on each plan refresh. Until products load: no Upgrade button, no Plan section (unless the person already has Pro or limits are on), no upgrade card on Create, no "Get more requests with Hera Pro" after publishing, no "Remove Made with Hera with Hera Pro" under posters, and a used-up month never opens an empty plan sheet (`offerPlans()`). The account-deletion footer mentions Pro only when the Plan section shows. | `Billing/HeraPro.swift`, `SettingsView`, `AssistantView`, `ReviewView`, `PosterCard` |
| ℹ️ | When products do load: Apple's `SubscriptionStoreView` shows price and period; the sheet adds the auto-renew terms, Terms of Use and Privacy Policy buttons, Restore Purchases and "Manage or cancel" (COMPLIANCE.md §8). Not changed. | `PlanSheet` |
| ℹ️ | Posters still carry a small "Made with Hera" on the free plan; the line offering to remove it shows only when Pro is on sale. | `PosterView` |
| ⚠️ | **Decide: ship 1.0 with or without Hera Pro.** See section 3. | |

### 4.8 / 5.1.1 Sign-in, reviewer access and account deletion

| | What |
|---|---|
| ℹ️ | Sign in with Apple is the only sign-in, on iPhone, iPad and Mac (one entitlements file for both; the button is SwiftUI's `SignInWithAppleButton`). Sign-in failures are shown, never silent. |
| ℹ️ | A reviewer needs no demo account: they sign in with their own Apple Account. Everything main works without connecting a social account: Create (Studio, Launch, Schedule), Talk, posters, emails, texts, Snap it, Review, Settings. Bluesky publishing is optional. |
| ℹ️ | The server asks once for AI consent ("Allow AI" card on Create). With `BILLING` off nothing is limited by plan. There is a rate limit of **30 typed requests per hour** per account (Talk allows 240 turns an hour). A reviewer is unlikely to reach it; if they do, the message says to wait. |
| ℹ️ | **Delete account** is in Settings → Account (the first section): Settings tab → Delete account… → type DELETE → Permanently delete account. It deletes every table, photos, then the Supabase sign-in user. |
| ⚠️ | Make sure `SUPABASE_SERVICE_ROLE_KEY` is set on Railway, or the sign-in account isn't closed (the server returns `accountDeleted: false`). Try deleting a test account and check Supabase → Authentication. |

### 5.1.1 Permissions (iOS and macOS)

| Permission | Asked when | Purpose string |
|---|---|---|
| Microphone | First tap on the orb | ✅ reworded: "Speak your request or talk with Hera instead of typing. Your voice is recognized on this device and no audio is sent anywhere." |
| Speech recognition | First tap on the orb | ℹ️ unchanged |
| Calendars (full) | First Schedule request, Launch, "what's on my day", or "Let Hera see your calendar" | ℹ️ unchanged |
| Reminders (full) | With the calendar | ℹ️ unchanged |
| Contacts | First text Hera writes to a named person | ℹ️ unchanged |
| Camera | Snap it (iPhone and iPad only) | ✅ reworded: no longer mentions listings; says the photo is read on the device |
| **Photo library (add)** | Choosing "Save Image" in the share sheet for a poster | ✅ **added.** Without it, saving a poster to Photos from the share sheet crashes the app. |
| Notifications | First time event reminders are set up (not at launch: `mayAsk: false` on launch) | n/a |

Photos are picked with `PhotosPicker`, which needs no library permission. No Siri usage string is
needed (App Intents, not SiriKit). No location, Bluetooth, local network or tracking.

macOS App Sandbox: outgoing network ✅, microphone ✅, calendars (covers reminders) ✅, **contacts ✅
added** (`ENABLE_RESOURCE_ACCESS_CONTACTS`; looking up a name for a text on the Mac silently failed
before), camera off (Snap it is iPhone/iPad only), Sign in with Apple and the App Group are in
`CyberCompanion.entitlements`. Hardened Runtime on.

### 2.5 / 2.3 Technical and metadata

| | What |
|---|---|
| ℹ️ | `UIBackgroundModes` = `fetch` only, and it's used: a background app refresh (`com.natty2027.hera.reminders`) keeps event reminders current. No audio, location or processing modes. |
| ℹ️ | No private APIs found. Live Activities (`NSSupportsLiveActivities`), the widget extension and App Intents are declared normally. |
| ℹ️ | iPad: all four orientations, multitasking allowed (no `UIRequiresFullScreen`). iPhone: portrait and landscape. |
| ℹ️ | No `fatalError`, `try!` or reachable force unwraps in app code (three constant URLs/time zones only). |
| ✅ | `MARKETING_VERSION` 0.1.0 → **1.0** for the app, the widget and the share extension (they must match). The build number (30) is unchanged. |
| ✅ | Mac category: `LSApplicationCategoryType` productivity → **business**, to match the suggested primary category. If you choose Productivity in App Store Connect, set it back. |
| ⚠️ | **Name:** the App Store name is still "Hera: Sites & Posts", but building websites was removed (2.3.7, 2.3.1). Rename it (section 2). The home-screen name is "Hera" (`CFBundleDisplayName`), which matches. |
| ⚠️ | **Mac app file and menu name:** the product is called `CyberCompanion`, so on the Mac the file is `CyberCompanion.app` and the menu bar and About window say "CyberCompanion" (`CFBundleName` comes from the product name and can't be overridden in Info.plist with a generated plist). App Review can flag a name that doesn't match. To fix, in Xcode: CyberCompanion target → Build Settings → set **Product Name** to `Hera`, **Product Module Name** to `CyberCompanion` (so `@testable import CyberCompanion` keeps working), and in the CyberCompanionTests target set **Test Host** to `$(BUILT_PRODUCTS_DIR)/Hera.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Hera`. Then build and run the tests. Not done here because the project was open in Xcode. |
| ℹ️ | `ITSAppUsesNonExemptEncryption = NO` is right: Hera uses only HTTPS (TLS) and the Keychain, both Apple's; the envelope encryption of tokens happens on the server, not in the app. Answer "None of the algorithms mentioned above" if asked. |

### 1.1 / 1.2 AI-generated content

| | What |
|---|---|
| ✅ | **Report button** on: Hera's reply, the "Made with AI" line above everything a run made (posters, posts, emails, texts, schedule changes), the Conversation header in Talk, and each item in Review. It asks why (Offensive or harmful / Wrong or misleading / Something else), sends to `POST /agent/report`, and thanks the person. If it can't send, it offers the Support page. |
| ✅ | Server: `POST /agent/report` (signed in, rate-limited) writes `[content report] {id, user, at, kind, text ≤ 2,000 chars, reason}` to the Railway log. Terms ("Reporting what Hera makes"), Support (FAQ) and Privacy ("Reports") updated. |
| ℹ️ | Crisis handling, AI consent and "Made with AI" notes: COMPLIANCE.md §3 and §10. |
| ⚠️ | **Deploy the server** before submitting, or Report shows "The report didn't send" (with the Support link). Then check reports in Railway → Deployments → Logs, filter `content report`. Answer each within a day or two. |

### Tests and builds run

- iOS: Xcode build (Debug, simulator) succeeded with no warnings. App tests: `AppReviewTests` (new,
  4), `HeraProTests`, `ComplianceTests`, `ModelsTests`, `NetworkingTests`, `StudioTests`, `SnapAnalysisTests`: 69 passed (the voice/audio suites weren't run).
- macOS: `xcodebuild -scheme CyberCompanion -configuration Release -destination 'generic/platform=macOS' ARCHS=arm64` (unsigned) succeeded; the built Info.plist has version 1.0 and the new purpose strings.
- Server: `npm run typecheck && npm test`: 273 passed (2 new: report parsing; Terms/Support/Privacy wording).

---

## 2. App Store Connect fields (ready to paste)

**Name** (28/30): `Hera: AI Marketing Assistant`
Alternates: `Hera: Posts & Posters` (21), `Hera – Marketing by Voice` (25). Plain "Hera" is taken.

**Subtitle** (27/30): `Posts and posters, by voice`

**Promotional text** (152/170):
```
Just talk, or type. Hera writes your posts, designs posters in every size, drafts emails and plans your calendar. Nothing goes out until you approve it.
```

**Description** (about 2,700/4,000; every claim is true of this build with the production server as it is today):
```
Hera is a marketing assistant for anyone promoting their own business, class, event or products. Say what you need, or type it, and Hera writes it, designs it and plans it. You review the exact content, and nothing is posted, sent or changed until you approve it.

JUST TALK
• Tap the orb and talk to Hera, back and forth, like a conversation. She answers out loud.
• From anywhere, say "Siri, talk to Hera."
• Your voice is recognized on your device. Only the finished text is sent.

POSTS, POSTERS AND FLYERS
• Posts written for each platform: Instagram, Facebook, X, LinkedIn and Bluesky.
• Publish to Bluesky after you approve, or share any post in a tap.
• Posters in every size: a square post, a Story, a banner and a printable flyer.
• Four styles (Bold, Elegant, Playful, Minimal) in your brand kit's colors, with your logo.
• Add a photo and Hera builds the poster and posts around it.

LAUNCH KIT
One request for an event or a sale. Hera makes the posts, the poster, an email with a calendar invite, and the calendar changes and reminders, all ready together.

EMAILS AND TEXTS
• Hera writes emails and text messages in your voice and can read them to you.
• Emails can carry a calendar invite your guests can tap to add.
• You press Send, in your own email or Messages app.

YOUR SCHEDULE
• Hera proposes calendar events and reminders. They're made on your device, only when you approve them, and you can undo them.
• Ask "what's on my day?" and Hera reads you a rundown in her own voice.
• Event reminders: Hera says what's coming up, out loud.
• A widget shows today's schedule and what's waiting for you.

SNAP IT (iPhone and iPad)
Point the camera at something:
• A business card: save the contact and write a follow-up email.
• A flyer: add the event to your calendar, or make a poster and posts for it.
• A product: make a post about it.

ON-DEVICE HELPERS
Quick rewrites, hashtag ideas and reply suggestions run on your device with Apple Intelligence, so they're instant and private (on devices that support Apple Intelligence).

YOU'RE ALWAYS IN CHARGE
• Every post and email shows exactly what will go out, with Approve and Decline.
• Report anything Hera makes that's offensive or wrong, right where you see it.
• Your contacts stay on your device, and your calendar is shared only with the requests that need it. You can turn AI off, and delete your account and everything in it, at any time.

ON IPHONE, IPAD AND MAC
One app for all three.

Hera uses Claude, by Anthropic, to write and plan. Settings explains what is sent and when.

Privacy Policy: https://ai-assistant-production-e789.up.railway.app/privacy
Terms of Use: https://ai-assistant-production-e789.up.railway.app/terms
```
If you ship Hera Pro in 1.0, add before the links: `Hera Pro is an optional auto-renewing subscription for more requests each month. Payment is charged to your Apple Account; it renews unless cancelled at least 24 hours before the end of the period. Manage or cancel in your Apple Account settings.`

**Keywords** (98/100; words already in the name aren't repeated):
```
social media,poster,flyer,small business,caption,hashtag,launch,event,email,voice,planner,promo,ai
```

**What's New:** not shown for a first version.

**URLs** (all three return 200 today):
- Support URL: `https://ai-assistant-production-e789.up.railway.app/support`
- Marketing URL: `https://ai-assistant-production-e789.up.railway.app/`
- Privacy Policy URL: `https://ai-assistant-production-e789.up.railway.app/privacy`

**Copyright:** `2026 Nathan Johnson` ⚠️ use your legal name, or your business's.

**Category:** Primary **Business**, secondary **Productivity**. (Alternative: primary
Productivity; then set `LSApplicationCategoryType` back to productivity.)

**Content rights:** "Does your app contain, show, or access third-party content?" → **Yes**: it
shows web search results summarized by AI and posts to the person's own accounts on third-party
platforms. Hera's voice model (Kokoro-82M) is licensed Apache 2.0 and credited in Settings.

**Age rating.** Answer honestly; the honest answers point to **13+**:
- Violence, sexual content, profanity, horror, drugs, gambling, contests, medical: **None**.
  (Hera refuses to write that kind of content, but a free-form AI can occasionally produce mild
  crude language; if a question offers "Infrequent/Mild" for profanity or mature themes and you
  want to be conservative, choose it. It keeps the rating at 13+.)
- **Unrestricted web access: No.** Hera has no browser; web search results are read by the AI and
  summarized. Links (privacy, support, sign-in pages for connected accounts) open in Safari or a
  system sign-in sheet.
- **User-generated content: No** in the sense Apple means (content shared between users): nobody
  sees anyone else's content in Hera. What Hera writes goes only to the person's own accounts.
- **Messaging and chat: No** between people. If the questionnaire asks about an **AI chatbot or
  generative AI** (the 2025 questionnaire's capability questions), answer **Yes**: Talk is a
  free-form conversation with an AI.
- **Parental controls / age assurance: No.**
- Made for Kids: **No.** The Terms set a minimum age of 13.
Expect **13+**. If App Store Connect gives 16+ or 18+ because of the AI or web answers, accept it;
don't change answers to get a lower rating.

**App Privacy:** copy the table in `docs/COMPLIANCE.md` §2 ("App Store Connect App Privacy
label"). One addition: content reports are covered by **Other User Content** (already listed).

**Sign-in:** Hera does need an account, but only Sign in with Apple, which the reviewer does with
their own Apple Account. In App Review Information, **untick "Sign-in required"** (ticking it makes
App Store Connect demand a user name and password, which don't exist for Sign in with Apple) and
explain it in the notes below, as they do.

**App Review notes** (paste into App Review Information → Notes, 4,000 max):
```
Thank you for reviewing Hera, an AI marketing assistant for small businesses.

SIGN IN
Hera uses Sign in with Apple only. Please sign in with your own Apple Account; no demo account is needed. Account deletion: Settings > Account > Delete account.

WHAT TO TRY FIRST
1. On Create, tap "Allow AI" (Hera asks for consent before anything is sent to the AI provider).
2. Choose Studio and type: "Make a poster and posts for Saturday's open house, 10 AM to 2 PM". Hera returns posters in several sizes and posts. Tap Share on a poster or post.
3. Tap the orb (microphone) and talk to Hera. She answers out loud; speech is recognized on the device.
4. Choose Launch and type: "Launch my pottery workshop on the 20th at 6 PM: $40, 8 spots". Hera makes posts, a poster, an email with a calendar invite, and proposes calendar changes. Calendar changes are made on the device only when you approve them, and can be undone.
5. Choose Schedule and ask "What's on my schedule tomorrow?" (asks for calendar access).
6. On iPhone or iPad, "Snap it" reads a business card, flyer or product with the camera, on the device.

PUBLISHING IS OPTIONAL
Publishing to social networks needs the person's own accounts and is optional; every feature above works without connecting anything. Bluesky can be connected in Accounts with a Bluesky app password. Nothing is ever posted or sent without the person approving that exact content in Review. Posts for other networks are shared through the system share sheet by the person.

AI
Hera's text is generated by Claude (Anthropic) through our server. The consent card and Settings > AI say what is sent. Hera's voice, speech recognition, Snap it and quick rewrites run on the device. Hera gives crisis resources (988, findahelpline.com, 911) if someone says they may hurt themselves.

REPORTING
Every reply and draft has a Report button (flag icon). Reports go to our server for review; they're also described in the Terms of Use.

[ONLY IF SHIPPING HERA PRO] Hera Pro (auto-renewing subscription) is in Settings > Plan > Upgrade.

Contact: [your name], [support email], [phone]
```

---

## 3. Hera Pro: ship it or not

The app is safe either way: with no products, nothing about Pro shows.

- **Without Pro (simplest for 1.0):** don't create the subscriptions, or don't attach them to this
  version. Keep `BILLING` off on Railway. Leave the Pro sentences out of the description and notes.
- **With Pro:** follow `docs/HERA-PRO.md` (Paid Apps agreement, banking and tax, subscription group,
  products `com.natty2027.hera.pro.monthly` / `.yearly`, localizations, a review screenshot of the
  plan sheet). On the version page, under **In-App Purchases and Subscriptions**, add both products
  so they're reviewed with the binary; first subscriptions must be submitted with a new version.
  Keep `BILLING` off until the version is approved, so reviewers aren't limited, and only then turn
  it on. Add the Pro paragraph to the description and the line to the review notes.

---

## 4. Screenshots

| Platform | Needed | What we have |
|---|---|---|
| iPhone 6.9" (1290 × 2796 accepted) | Yes, 1–10 | `promo/appstore/iphone-6.9/01…06`. Upload all six in order. They show the current app (no websites). |
| iPad 13" (2064 × 2752 or 2752 × 2064) | Yes: the app runs on iPad | **New:** `promo/appstore/ipad-13/01-just-talk.png` (2752 × 2064), drawn by `promo/make-promo.swift` from the real iPad render `promo/screens/ipad-root.png`. One is the minimum; ⚠️ three or more real iPad captures (Studio result, a poster, Review) would be better. Take them in the iPad Pro 13" Simulator with `promo/tools/mock-promo-server.mjs`, as the iPhone set was. |
| Mac (2880 × 1800, 2560 × 1600, 1440 × 900 or 1280 × 800) | Yes, if you add the macOS platform | **New:** `promo/appstore/mac/01-just-talk.png` (2880 × 1800), from `promo/screens/mac-root.png`, an Xcode preview render whose title bar said "Xcode Previews"; the script paints "Hera" over it (as it already did for 06-everywhere). ⚠️ Replace with real Mac captures when you can (run the Release build, sign in, Cmd-Shift-4 then Space on the window, place on a 2880 × 1800 background). |

To redraw: `swift promo/make-promo.swift` from the repo root. Screenshot 06 shows the app on
iPhone, iPad and Mac together; that's allowed (it's the same app), but if a reviewer objects, drop
it: five is plenty.

---

## 5. Submit for Review, step by step

1. **Server:** merge and deploy to Railway (the Report endpoint is new). Check `/health`. Make sure
   `SUPPORT_EMAIL`, `SUPABASE_SERVICE_ROLE_KEY` are set and `TEST_ACCESS_TOKEN`, `TEST_USER_ID`,
   `DEV_USER_ID` and `BILLING` are not (unless shipping Pro after approval).
2. **Xcode:** set the build number (`CURRENT_PROJECT_VERSION`) above 30. Optionally rename the Mac
   product to Hera (section 1, 2.3). Archive iPhone and Mac (`npm run app:archive`) and upload both
   from Organizer → Distribute App → App Store Connect.
3. **App Store Connect → Apps → Hera → App Information:** Name, Subtitle, Category, Content Rights,
   Age Rating, Privacy Policy URL (section 2).
4. **App Privacy:** enter the label (COMPLIANCE.md §2) and Publish.
5. **Pricing and Availability:** Free; choose countries.
6. **iOS App → 1.0 Prepare for Submission:** screenshots (iPhone 6.9", iPad 13"), Promotional
   Text, Description, Keywords, Support URL, Marketing URL, Copyright. **Build:** pick the uploaded
   build; answer export compliance ("None of the algorithms…", already set in Info.plist).
7. **App Review Information:** contact name, phone and email; paste the notes; leave sign-in
   credentials empty (Sign in with Apple).
8. **Version release:** "Manually release this version" is safest for a first launch.
9. **macOS App → 1.0:** same text, Mac screenshot(s), its build. Each platform is reviewed; submit
   both together from the Add for Review step.
10. If shipping Pro: add the subscriptions on the version page (section 3).
11. Press **Add for Review**, then **Submit to App Review**. Watch for messages in App Store Connect
    → App Review; answer within a day.

---

## 6. Before you submit: try on real devices

Not tested in this pass on any device:

1. iPhone, Release build (TestFlight): sign in with a fresh Apple Account; Allow AI; one Studio,
   one Launch, one Talk turn; share a poster and choose **Save Image** (Photos permission prompt,
   no crash); tap **Report** on a reply (the thank-you shows, and the log line appears on Railway).
2. Accounts: only Bluesky (and "You post these yourself") is listed. No "Coming soon" anywhere.
3. Settings: no Plan section, no Upgrade, no Advanced section, no "Staging access".
4. Deny microphone, calendar and contacts once each: the app says how to turn them on and keeps
   working.
5. Airplane mode at launch: the offline banner shows, nothing crashes; turn the network back on and
   create something.
6. iPad: rotate, Split View and Slide Over with Create and Review open.
7. Mac (TestFlight): sign in with Apple, talk to Hera (microphone prompt), Schedule (calendar
   prompt), write a text to a named contact (Contacts prompt, new sandbox entitlement).
8. Delete the account; sign in again: a fresh, empty account.

## 7. Remaining risks

- **Mac name** "CyberCompanion" in the menu bar and Finder until the product is renamed (section 1).
- **iPad and Mac screenshots** are one marketing slide each from renders; reviewers accept them, but
  they show only the empty Create screen.
- **Rate limit**: raised from 10 to 30 typed requests per hour per account (Talk: 240 turns an
  hour), so a reviewer trying everything won't hit it. Lower it again in `server/routes.ts` later if needed.
- **AI output**: Hera can still write something wrong or off; the review notes, the "Made with AI"
  notes and the Report button are the mitigation. Read the reports.
- **Age rating** answers are yours to give; the guidance above is not legal advice.
