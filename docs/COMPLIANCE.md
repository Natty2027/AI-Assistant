# Compliance checklist

This is compliance hygiene, not legal advice. Have a lawyer review the Privacy Policy and Terms
(`server/pages.ts`) before launch, and whenever a new provider or kind of data is added.

Status: ✅ already fine · 🔧 fixed in this pass · ⚠️ owner action needed

| # | Item | Status |
|---|------|--------|
| 1 | Privacy policy exists and is linked | ✅ + ⚠️ (App Store Connect URL) |
| 2 | Policy says what data is collected | 🔧 |
| 3 | Policy and app say Hera uses AI | 🔧 |
| 4 | Third parties named | 🔧 |
| 5 | Uploads deleted on schedule | 🔧 |
| 6 | No public storage | ✅ + ⚠️ (Supabase dashboard check) |
| 7 | No fake testimonials | ✅ |
| 8 | Easy to cancel; account deletion | 🔧 |
| 9 | Free trial reminder | ✅ (no trial set) + ⚠️ |
| 10 | Self-harm / crisis response | 🔧 |

## 1. Privacy policy

- **Public pages:** `GET /privacy`, `/terms` and `/support` (`server/routes.ts` → `server/pages.ts`). On
  production that's `https://ai-assistant-production-e789.up.railway.app/privacy`.
- **Effective date and contact:** the policy now says "Effective date" (December 5, 2026) and gives
  `SUPPORT_EMAIL` as a mailto link.
- **Linked from:** the sign-in screen (`SignInView.legalLinks`), Settings → About, the "Allow AI"
  card (new), Apple's subscription sheet (new: `PlanSheet` policy buttons), and the home page footer.
  The home page's privacy line now links it too (new).
- ⚠️ In App Store Connect, fill in **App Information → Privacy Policy URL** with the `/privacy`
  address above. Also add the `/terms` link to the App Store description, or set a custom EULA (see 8).

## 2. What is collected (traced in code)

| Data | Where it goes | Stored? | Retention |
|------|---------------|---------|-----------|
| Apple account id, email (maybe a relay address) | Supabase Auth | Yes | Until account deletion |
| Requests and Hera's replies | Server → Anthropic; `agent_conversations` | Yes | 7 days after the last message (new: hourly clean-up for everyone, `MemoryStore.sweepExpired`) |
| Memories | `agent_memories`; sent to Anthropic with each request | Yes | Until deleted in Settings, or account deletion |
| Proposals (posts, listings, emails waiting for approval) | `agent_proposals` | Yes | 7 days after the last change; a scheduled post is kept until it goes out (new; this used to be deleted after 7 days on a restart, even if it was scheduled for later) |
| Finished run results | `agent_runs` | Yes | 30 minutes |
| Posters, texts, email drafts | Drawn and kept on the device | No (on the server) | n/a |
| Attached photos | Server volume `MEDIA_DIR`, served at `/media/<id>.jpg` for Meta and eBay. Not sent to Anthropic | Yes | 7 days (new: hourly clean-up, `MediaStore.sweep`), and on account deletion |
| Calendar events and reminders | Device → server → Anthropic, with Schedule, Launch and **every Talk turn** once calendar access is allowed | Not on their own; can appear in the conversation | With the conversation (7 days) |
| Contacts | Stay on the device (`ContactLookup`); only the spoken name is in the request | No | n/a |
| Text messages the person shares | Sent with that request, kept as part of the conversation | Yes | 7 days |
| Voice | On-device `SpeechAnalyzer`; Hera's voice is made on the device | No audio leaves the device | n/a |
| Snap it camera | On-device Vision and Foundation Models | No | n/a |
| Apple Intelligence rewrites and quick replies | On the device | No | n/a |
| Outlook tokens; inbox content when reading is on | Encrypted in `action_connections`; emails go to Anthropic for that request | Tokens yes; emails only in the conversation | Until disconnect or deletion |
| Bluesky, X, Meta, eBay tokens | Encrypted in `action_connections` | Yes | Until disconnect or deletion |
| App Store transaction (product, original transaction id, expiry, environment) | `user_plans` | Yes | Until account deletion |
| Monthly request count | `agent_usage` | Yes | Until account deletion |
| Server logs | Railway logs: time, path, short request id, error message (trimmed by `loggable`). No request content on purpose | Railway retention | Railway's |
| Analytics, ads, tracking | None | n/a | n/a |
| Push | None (Live Activities use `pushType: nil`) | n/a | n/a |
| Widget, Live Activity, brand kit, reminders, settings | App Group or app UserDefaults and files on the device | Device only | n/a |

**Privacy manifests**
- `app/CyberCompanion/PrivacyInfo.xcprivacy`: added **Purchase History** and **Product Interaction**,
  and commented that Other User Content covers the calendar data. UserDefaults reasons CA92.1 and 1C8F.1
  were already there.
- `app/HeraShare/PrivacyInfo.xcprivacy`: **new**. The share extension uses App Group UserDefaults
  (1C8F.1) and had no manifest. Its synchronized folder picks the file up, so the project file wasn't
  touched.
- `app/HeraToday/PrivacyInfo.xcprivacy`: fine as it was.

### App Store Connect App Privacy label (copy this in)

Answer **"Yes, we collect data"**. **Tracking: No** for every type. **Linked to the user: Yes** for
every type. **Purpose: App Functionality** only.

| Category → Data type | Linked | Tracking | Purpose | What it is |
|---|---|---|---|---|
| Contact Info → Email Address | Yes | No | App Functionality | Sign in with Apple email |
| Identifiers → User ID | Yes | No | App Functionality | Account id |
| User Content → Photos or Videos | Yes | No | App Functionality | Photos attached to posts and listings |
| User Content → Emails or Text Messages | Yes | No | App Functionality | Outlook emails sent or read; texts the person shares |
| User Content → Other User Content | Yes | No | App Functionality | Requests, conversations, memories, drafts, calendar and reminders sent with requests |
| Purchases → Purchase History | Yes | No | App Functionality | Hera Pro subscription |
| Usage Data → Product Interaction | Yes | No | App Functionality | Monthly request count for the plan limit |

Not collected: Contacts, Location, Health and Fitness, Financial Info (Apple takes the payment),
Audio Data, Browsing History, Search History, Diagnostics, Sensitive Info, Other Data.

## 3. AI disclosure (guideline 5.1.2(i))

- ✅ The server refuses every assistant request until consent is recorded (`requireAiConsent`, read
  from the database on every run). Consent can be withdrawn in Settings → AI.
- 🔧 The "Allow AI" card (`AssistantView.consentNotice`) and Settings → AI now use one shared text
  (`app/CyberCompanion/Components/AIDisclosure.swift`). It names **Anthropic (Claude)** and lists
  what is sent: the request, memories, calendar and reminders if allowed, shared texts, and Outlook
  emails if reading is on. It says what isn't sent to Anthropic (photos, contacts, audio), mentions
  the on-device Apple Intelligence features, and links the Privacy Policy. The card shows before the
  first request; Talk stops before sending anything while consent is off.
- 🔧 "Made with AI. Check names, dates, prices and wording before you post or send it." now appears
  above Hera's results (`RunOutputsView`) and next to Approve in Review (`ReviewView`).
- 🔧 The policy has a "Hera uses AI" section; the Terms and Support pages say drafts are AI-generated.
  The home page now says Hera uses Claude by Anthropic.

## 4. Third parties

The policy now names **Anthropic** (including web search run through its search provider),
**Supabase**, **Railway** (named; it used to say only "our hosting provider"), **Apple** (Sign in
with Apple, StoreKit, on-device speech and Apple Intelligence), **Bluesky**, **X**, **Meta**,
**eBay** (this was missing) and **Microsoft**. The code has no Netlify, Google, analytics or email
services. `'netlify'` is still allowed by the `action_connections` provider check, but only so old
rows can be deleted; it's not a live integration and isn't listed.

## 5. Uploads and retention

- Photos used to be deleted only when someone uploaded another photo. Now `AgentService.cleanUp()`
  runs from the scheduler once an hour (the first run a minute after start; `routes.ts
  startScheduler`). It deletes photos older than 7 days, conversations 7 days after their last
  message (for every user, not only people who come back), and proposals older than 7 days that
  aren't scheduled. A photo older than 7 days is never served, even before it's deleted.
- **Account deletion** (`POST /account/delete`) deletes every user table (`USER_DATA_TABLES`,
  checked by `test/schema.test.ts`), then the photos and any old site folder, in-memory proposals,
  sign-ins and memory (`AgentService.forget`), then the Supabase Auth user. `audit_log` keeps its
  rows with the `user_id` set to null; the server never writes to it. One gap: finished run results
  in server memory (30 minutes) aren't cleared at deletion, but they expire on their own.
- The policy states each retention period. The numbers live in `RETENTION` in `server/pages.ts`, and
  the tests check that the page shows them.

## 6. Public storage

- ✅ No Supabase Storage is used: no buckets in the schema, migrations or code.
- ✅ Every public table has RLS on, and every policy is limited to `auth.uid()`. A new test checks
  this against the real schema. The app talks to Supabase only to sign in; all data goes through the
  server.
- `/media/:file` is public on purpose (Meta and eBay download from it). Addresses carry 128 random
  bits, the file name must match exactly, nothing can list the files, and photos expire after 7 days.
  🔧 It now also sends `Cache-Control: private, no-store`, `X-Robots-Tag: noindex` and
  `Referrer-Policy: no-referrer`.
- ⚠️ **Supabase dashboard checks** (project `ozleskfpkntrfkzalczf`):
  1. Storage → Buckets: there should be none. If any exist, make them private or delete them.
  2. Database → Tables (or Advisors → Security Advisor): RLS should be on for every table, with no
     "RLS disabled" or "policy allows anon" warnings. Run the Security Advisor and fix what it reports.
  3. Authentication → Providers: only Apple should be enabled (and Email only if you use it).
     Authentication → Settings: turn off "Allow new users to sign up" for any provider you don't use.
  4. Project Settings → API: the service-role key should be only in Railway variables, never in the app.
  5. Run migrations 001–010 in order if you haven't. **There's no new migration in this pass.**

## 7. Testimonials

✅ None. `server/marketing.ts`, `promo/COPY.md`, `promo/make-promo.swift` and `make-video.swift`
have no reviews, ratings, user counts, "trusted by" lines, logos or quotes. COPY.md already says
not to invent any. The model is also told never to write testimonials, and posters are checked for
them (`postContentChecks`). The home-page test now fails if any appear.

🔧 One misleading claim was fixed: the home page and the App Store description said "your contacts
and calendar stay on your device", but the calendar is sent with Schedule, Launch and Talk requests.
The new wording: contacts stay on the device; the calendar is shared only with the requests that need
it. Changed in `server/marketing.ts`, `promo/COPY.md` and `~/Downloads/Hera Promo/Captions and
Copy.md`. The TikTok guide didn't have the claim.

## 8. Cancelling and deletion

- 🔧 Settings → Plan: the button is now **"Manage or cancel"** (Apple's subscriptions page).
- 🔧 Plan sheet (`PlanSheet`): Apple's `SubscriptionStoreView` shows the price, the period and any
  trial. It now also shows:
  - the renewal terms in plain words (`HeraPro.renewalTerms`: renews automatically, charged when a
    trial ends, cancel 24 hours before);
  - a "Manage or cancel subscription" link;
  - Terms of Use and Privacy Policy buttons pointing at Hera's pages (`.storeButton(.visible,
    for: .policies)` and `subscriptionStorePolicyDestination`);
  - Restore Purchases (already there).
- 🔧 The Terms now have a Hera Pro section (auto-renewal, 24 hours, trial billing, how to cancel,
  refunds through Apple, deleting the account doesn't cancel) and link Apple's standard EULA. The
  Support page explains how to cancel.
- ✅ Delete account is in Settings → Account, and the sheet asks for confirmation. Its footer now says
  it doesn't cancel Hera Pro.
- ⚠️ In App Store Connect, either keep Apple's standard EULA (the Terms link it) or paste the Terms
  as a custom EULA. Add "Terms of Use: <server>/terms" to the App Store description.

## 9. Free trial

✅ No trial or intro offer is set up in code or in the copy (COPY.md says not to mention one).
`SubscriptionStoreView` would show an offer's length and price automatically, and the new renewal
text says when billing starts.

No local reminder was added: the app can't tell cheaply and reliably that a trial is running without
more StoreKit status work.

⚠️ If you add an intro offer: keep it short, use the paywall wording as it is, and ask for a reminder
notification a day before it ends (using `Product.SubscriptionInfo.Status` / `RenewalInfo.offerType`).
Don't count on Apple's emails as the reminder.

## 10. Crisis and self-harm

- 🔧 Every mode's system prompt now ends with `CRISIS_RULES` (`server/agent/safety.ts`, added in
  `systemPrompt` in `loop.ts`). Hera puts the task aside, answers warmly, encourages reaching out to
  someone the person trusts, and gives **988** (call or text, US), **findahelpline.com**, and
  **911 / the local emergency number**. Figures of speech are explicitly left alone.
- 🔧 Server safety net: `mentionsCrisis` checks a tight list of first-person phrases ("kill
  myself", "suicidal", "end my life", "self-harm", "want to hurt myself", "want to die", "better off
  dead", …). It looks only at the person's own words, never a text they shared. If the reply has no
  988 or findahelpline, `AgentService.run` adds the resource line. In Talk the added line is spoken
  after the streamed reply. Nothing is blocked and nothing about it is stored (no `safety_events` row
  is written: that would itself be sensitive).
- 🔧 Turned away while in crisis: when a request is refused because AI is off or a limit is reached,
  the error message gets the resources too (`crisisAware` in `routes.ts`). In the app, Talk's early
  stops (not signed in, AI off, offline) do the same (`CrisisSupport` in `AIDisclosure.swift`).
- 🔧 The Terms and Support pages say Hera is not a substitute for professional help, with 988,
  findahelpline.com and 911.
- Phrases that don't trigger it (tested): "this sale is killing it", "suicide prevention walk",
  "the commute is going to kill me", "cutting myself some slack", "die-cut stickers".

## 11. Reporting what Hera makes (guidelines 1.1, 1.2)

🔧 A **Report** button sits on Hera's reply, under everything a run made, in Talk and on each
proposal in Review (`ReportButton`, `Components/ReportContent.swift`). It asks why (offensive,
wrong, something else) and posts to `POST /agent/report`, which writes the text (up to 2,000
characters), the reason and the account id to the server log as `[content report]`. The Privacy
Policy, Terms and Support page say so. If it can't send, the app offers the Support page. See
`docs/APP-REVIEW.md` for the rest of the App Review work.

## Also checked

- **Terms of Use:** exists at `/terms` and is linked from sign-in, Settings, the plan sheet and the
  home page (🔧 now includes AI content, Pro, age, emergencies and the EULA).
- **Children:** the policy says Hera isn't directed to under-13s and explains how to have their data
  deleted; the Terms set a minimum age of 13.
- **Deleting data by request:** the policy says people can ask by email, as well as deleting in the app.
- **California and GDPR basics:** access, correction, deletion and withdrawing consent; no selling or
  sharing for ads; no discrimination; 30-day response; legal basis; international transfers.
- ⚠️ **Age rating:** Hera is a free-form AI chat with web search. Answer App Store Connect's
  age-rating questions honestly (including the ones about user-generated content, unrestricted web
  access and AI chat). Expect 13+ or higher, and don't pick 4+.

## Owner to-do list

1. App Store Connect → App Information → **Privacy Policy URL** = `<server>/privacy`.
   **Support URL** = `<server>/support`. **Marketing URL** = `<server>/`.
2. App Store Connect → **App Privacy**: enter the label table above (tracking No, linked Yes,
   App Functionality).
3. App Store Connect → subscription group: check the display names and prices. Keep the standard EULA
   or add `/terms` as a custom EULA, and put the Terms link in the description. Decide on a free trial
   (see 9).
4. Answer the **age rating** questionnaire honestly (see above).
5. Do the **Supabase dashboard checks** in section 6.
6. Set `SUPPORT_EMAIL` on Railway to a mailbox you read; the policy promises answers within 30 days.
7. Deploy the server. There's **no migration** to run in this pass.
8. Have a **lawyer** review `server/pages.ts`: the operator's legal name and address (not stated
   yet), the claim that Anthropic doesn't train on API data (check it against your current Anthropic
   terms and sign their DPA), the GDPR and CCPA wording, data transfers, disclaimers, and the
   crisis-response wording.
9. When you add a provider or a new kind of data: update `server/pages.ts`, the manifests, this file
   and the App Privacy label together.
