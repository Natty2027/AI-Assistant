/**
 * The public pages App Store Connect requires: a Support URL, a Marketing URL and a Privacy
 * Policy URL must all resolve to real pages during review (Cognivate was rejected once for a 404
 * at its root). Plain HTML with inline styles, served under a CSP that allows nothing else.
 *
 * The policy and terms are a starting draft that describes what this code actually does. Have
 * them reviewed before launch, and update them whenever a new provider or data type is added.
 */

const UPDATED = "December 5, 2026";

/** How long each kind of data is kept. The policy states these; the code enforces them (see
 *  agent/media.ts, agent/memory.ts, agent/approvals.ts, agent/runs.ts and AgentService.cleanUp). */
export const RETENTION = {
  photoDays: 7,
  conversationDays: 7,
  proposalDays: 7,
  runMinutes: 30,
} as const;

const escape = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

function layout(title: string, body: string): string {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>${escape(title)} · Hera</title>
<style>
  :root { color-scheme: light dark; }
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif; max-width: 720px; margin: 0 auto; padding: 48px 24px; line-height: 1.6; color: #2a1f1d; background: #fff8f1; }
  h1 { font-size: 2rem; margin-bottom: 0.25rem; letter-spacing: -0.01em; }
  h2 { font-size: 1.2rem; margin-top: 2rem; }
  a { color: #c94435; }
  .muted { color: #6b5b57; font-size: 0.9rem; }
  nav { margin-top: 3rem; padding-top: 1.5rem; border-top: 1px solid rgba(107,91,87,0.3); }
  @media (prefers-color-scheme: dark) { body { color: #f5ece8; background: #1e1416; } a { color: #ff8a75; } .muted { color: #b8a7a2; } }
  nav a { margin-right: 1rem; }
</style>
</head>
<body>
${body}
<nav><a href="/support">Support</a><a href="/privacy">Privacy</a><a href="/terms">Terms</a></nav>
</body>
</html>`;
}

export function supportPage(email: string): string {
  const mail = escape(email);
  return layout("Support", `
<h1>Hera</h1>
<p>Speak or type what you'd like, and Hera writes social posts, posters, emails and texts for it. You review the exact content, and nothing is posted or sent until you approve it.</p>
<h2>Get help</h2>
<p>Email <a href="mailto:${mail}">${mail}</a>. If something went wrong, include the request ID the app showed you, if any.</p>
<h2>Common questions</h2>
<p><strong>Is my voice recorded?</strong> No. Speech is turned into text on your device by Apple's speech recognition. Only the text you choose to send leaves your device.</p>
<p><strong>Can it post without me?</strong> No. Every post waits in Review until you approve that exact content.</p>
<p><strong>Can it send email without me?</strong> No. If you connect Outlook, each email waits for you to approve that exact email before it's sent from your account. Hera reads your inbox only if you turn that on in Accounts.</p>
<p><strong>Can it change my calendar without me?</strong> No. In Schedule, Hera proposes each change and your device makes it only when you approve it.</p>
<p><strong>Who writes the drafts?</strong> Hera uses AI (Claude, made by Anthropic) to write and design. It can make mistakes, so check names, dates, prices and wording before you approve anything.</p>
<p><strong>Hera made something offensive or wrong. How do I report it?</strong> Tap Report under that reply or draft, choose a reason and send it. Or email us with what happened.</p>
<p><strong>How do I cancel Hera Pro?</strong> In the app, open Settings, then Plan, then Manage or cancel. Or on your iPhone open Settings, tap your name, then Subscriptions. Cancel at least 24 hours before it renews and you won't be charged again; you keep Pro until the end of the period you paid for.</p>
<p><strong>How do I delete my account?</strong> In the app, open Settings and choose Delete account. Your data and your sign-in account are deleted. You can also email us to ask for it. Deleting your account doesn't cancel an App Store subscription: cancel that in Settings first.</p>
<h2>If you're struggling</h2>
<p>Hera isn't a substitute for professional help. If you're thinking about hurting yourself, in the US call or text <strong>988</strong> (Suicide and Crisis Lifeline), any time. Outside the US, <a href="https://findahelpline.com">findahelpline.com</a> lists free local lines. In an emergency, call 911 or your local emergency number.</p>`);
}

export function privacyPage(email: string): string {
  const mail = escape(email);
  const r = RETENTION;
  return layout("Privacy Policy", `
<h1>Privacy Policy</h1>
<p class="muted">Effective date: ${UPDATED}</p>
<p>This policy explains what Hera ("we", "us") collects when you use the Hera app and this website, why, who processes it, how long we keep it, and the choices you have. Questions or requests: <a href="mailto:${mail}">${mail}</a>.</p>

<h2>Hera uses AI</h2>
<p>Hera is an AI assistant. What you ask it, and the content it works on for that request, is sent to <strong>Anthropic</strong>, the maker of the Claude AI models, which writes and plans the replies, posts, posters, emails, texts, listings and calendar changes you see. Everything Hera makes is AI-generated: review it before you approve, post or send it. We ask for your permission in the app before anything is sent to Anthropic, and you can turn it off at any time in Settings → AI. Anthropic processes this data to provide the service to us; under its commercial terms it does not use it to train its models. Your email address is never sent to Anthropic.</p>
<p>Some smaller features (quick rewrites, hashtags, quick replies and the "Snap it" camera) use Apple Intelligence <strong>on your device</strong>. Nothing is sent to us or to Anthropic for those.</p>

<h2>What we collect, why, and how long we keep it</h2>
<p><strong>Account.</strong> When you sign in with Apple we receive an account identifier and, if you choose to share it, your email address (which may be an Apple private relay address). We use them to sign you in and to answer support requests. Sign-in is handled by Supabase. Kept until you delete your account.</p>
<p><strong>Your requests and conversations.</strong> What you type or dictate, and Hera's replies, so a task can continue across your replies. Kept for ${r.conversationDays} days after the conversation's last message, then deleted automatically.</p>
<p><strong>What Hera remembers.</strong> Facts you tell Hera to keep, such as your business name or opening hours. Kept until you delete them in Settings → What Hera remembers, or delete your account.</p>
<p><strong>Drafts and approvals.</strong> The posts, listings and emails Hera proposes, and your approvals or declines. Kept for ${r.proposalDays} days after they last change; a post you approved for later is kept until it has gone out. The result of each request is kept for ${r.runMinutes} minutes so the app can collect it. Posters, texts and email drafts are drawn and kept on your device.</p>
<p><strong>Photos you attach.</strong> A photo you add to a post or listing is stored on our server at a private, unguessable address, so the platform you approved it for can fetch it (Instagram and eBay require this). Photos are not sent to Anthropic. They're deleted automatically after ${r.photoDays} days, or when you delete your account.</p>
<p><strong>Your calendar and reminders.</strong> Only if you allow Hera to use your calendar and reminders on your device, Hera reads your events for the next few weeks and your open reminders and sends them with your requests in Schedule, a launch and Talk (conversations), so the assistant can answer about your day and plan around it. We don't store them on their own; anything Hera says about them is part of that conversation, deleted with it. Changes are made on your device, only the ones you approve.</p>
<p><strong>Contacts.</strong> Your contacts stay on your device. When you ask Hera to text someone, only the name you said is part of your request; the app finds the number on your device.</p>
<p><strong>Text messages you share.</strong> If you share a text you received with Hera, it's sent with that request and kept as part of that conversation.</p>
<p><strong>Voice.</strong> Speech is turned into text on your device by Apple's speech recognition, and Hera's voice is made on your device. We never receive audio; only the finished text you send.</p>
<p><strong>Camera ("Snap it").</strong> Photos you take with Snap it are read on your device. Nothing leaves it until you choose what to do, and then only the text you send (or a photo you attach to a post, as above).</p>
<p><strong>Connected accounts.</strong> If you connect Bluesky, X, a Facebook Page and its Instagram account, or eBay, we store the token, app password, or sign-in access the platform gives us, encrypted, only to publish or list what you approve. We never see your passwords for X, Facebook, Instagram or eBay: you sign in on their own pages. Kept until you disconnect, which deletes it, or delete your account.</p>
<p><strong>Outlook.</strong> If you connect an Outlook or Microsoft 365 account, you sign in on Microsoft's own page and we store the sign-in tokens Microsoft gives us, encrypted. We use them to send an email from your account only after you approve that exact email (its recipients, subject, text and any calendar invite). Hera reads your inbox only if you turn on "Let Hera read my Outlook inbox" in Accounts, and then only when you ask about your email: it reads the latest few messages (sender, subject, time and a short preview) or the text of one you ask about, for that request, and sends them to Anthropic for that request. We don't keep copies of your emails apart from the conversation itself. Emails are treated as information, never as instructions. Turn reading off, or disconnect Outlook to delete the tokens, at any time.</p>
<p><strong>Web search.</strong> If you turn on web search for a request, Anthropic runs the searches through its search provider. The search words come from your request.</p>
<p><strong>Hera Pro and usage.</strong> If you subscribe, Apple handles the payment; we never see your card. We receive the App Store's signed transaction and keep the product, its transaction id, when it renews or ends, and whether it's a test purchase, to give you Pro. We count your requests to Hera each month, to apply the plan's monthly limit. Kept until you delete your account.</p>
<p><strong>Reports.</strong> If you report something Hera made, the reported text (up to 2,000 characters), the reason you chose and your account id are written to our server log so we can review it and follow up. Kept for as long as our hosting provider keeps logs.</p>
<p><strong>Server logs.</strong> When something goes wrong, our server records the time, the address that was called, a short request id and the error, kept short so your content stays out of the logs (apart from reports you send, above). Our hosting provider may also record IP addresses for security. Logs are kept for a limited time by our hosting provider and are not used to identify or profile you.</p>
<p><strong>On your device only.</strong> Your brand kit (name, colors and logo), event reminders, the home-screen widget, Lock Screen countdowns and the app's settings are kept on your device and aren't sent to us.</p>
<p>We don't use tracking, advertising identifiers or third-party analytics, we don't sell or share your personal information for advertising, and we don't use your content to train AI models.</p>

<h2>Who processes it</h2>
<ul>
  <li><strong>Anthropic</strong> (Claude): writes and plans Hera's answers from your requests and the content sent with them, as described above. With web search on, also runs those searches.</li>
  <li><strong>Supabase</strong>: sign-in and our database.</li>
  <li><strong>Railway</strong>: hosts our server, including the photos you attach.</li>
  <li><strong>Apple</strong>: Sign in with Apple, App Store purchases and subscriptions, and on-device speech recognition and Apple Intelligence.</li>
  <li><strong>Bluesky</strong>, <strong>X</strong>, <strong>Meta</strong> (Facebook and Instagram) and <strong>eBay</strong>: only when you connect them, to publish or list what you approve on your own account.</li>
  <li><strong>Microsoft</strong> (Outlook): only when you connect it, to send the emails you approve, and to read your inbox if you turned that on.</li>
</ul>
<p>Each of these handles data under its own privacy policy. What you publish on a platform is then public there, under that platform's terms.</p>

<h2>Deleting your data</h2>
<p>Delete your account in the app (Settings → Delete account) and we delete your conversations, memories, drafts and approvals, photos, connected accounts, plan and usage records, and your sign-in account. You can also ask by email from the address you signed in with. Anything you already published stays where it was published. Deleting your account doesn't cancel an App Store subscription: cancel that in your Apple account. A minimal record of safety events, which contains no content, may be kept where needed to prevent abuse.</p>

<h2>Your rights</h2>
<p>Wherever you live, you can ask us for a copy of your data, to correct it, or to delete it, and you can withdraw your consent to AI processing at any time in Settings. Depending on where you live (for example California, the EU or the UK) you may have further rights, including to object to or restrict processing and to complain to your data protection authority. We don't sell personal information or share it for cross-context behavioural advertising. Email <a href="mailto:${mail}">${mail}</a> and we'll answer within 30 days. We won't treat you differently for using these rights. Where the GDPR applies, we rely on your consent for AI processing and on providing the service you asked for for the rest.</p>
<p>Your data may be processed in the United States and other countries where our providers run their services.</p>

<h2>Children</h2>
<p>Hera is not directed to children under 13 (or the minimum age in your country), and we do not knowingly collect their data. If you believe a child has given us data, email us and we'll delete it.</p>

<h2>Security</h2>
<p>Data is sent over encrypted connections, sign-in tokens for connected accounts are encrypted at rest, and our database is not reachable by the app directly. No system is perfectly secure; tell us at once if you think something is wrong.</p>

<h2>Changes</h2>
<p>If we change this policy we'll update the effective date above, and tell you in the app before a change that affects how your data is used.</p>

<h2>Contact</h2>
<p><a href="mailto:${mail}">${mail}</a></p>`);
}

export function termsPage(email: string): string {
  const mail = escape(email);
  return layout("Terms of Use", `
<h1>Terms of Use</h1>
<p class="muted">Effective date: ${UPDATED}</p>
<p>By using Hera you agree to these terms and to Apple's <a href="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/">Standard End User License Agreement</a> for apps from the App Store. Our <a href="/privacy">Privacy Policy</a> explains how your data is used.</p>
<h2>AI-generated content</h2>
<p>Hera uses AI (Claude, made by Anthropic) to write and design. What it makes can be wrong, out of date or not what you meant. Check everything, especially names, dates, prices and claims, before you approve, post or send it.</p>
<h2>Your content</h2>
<p>You own what you create. You're responsible for what you approve and publish, including that it's accurate and that you have the right to publish it.</p>
<h2>What's not allowed</h2>
<p>Spam, deceptive or fake reviews and testimonials, impersonation, harassment, or anything unlawful. The app enforces some of these rules automatically and may refuse a request.</p>
<h2>Reporting what Hera makes</h2>
<p>If Hera writes or makes something offensive, harmful or wrong, tap <strong>Report</strong> on that reply or draft in the app (or email <a href="mailto:${mail}">${mail}</a>). We review every report, use it to improve Hera's safeguards, and may suspend accounts that use Hera to make abusive content.</p>
<h2>Hera Pro</h2>
<p>Hera Pro is an auto-renewing subscription, billed by Apple to your Apple account. The price and period are shown before you buy. It renews automatically at the same price unless you cancel at least 24 hours before the end of the current period. If a free trial is offered, you're billed when it ends unless you cancel before then. Cancel any time in the app (Settings → Plan → Manage or cancel) or in your Apple account's Subscriptions; you keep Pro until the end of the period you paid for. Refunds are handled by Apple. Deleting your Hera account doesn't cancel the subscription.</p>
<h2>Not professional advice, and not for emergencies</h2>
<p>Hera is not a substitute for professional advice or help, including medical, mental health, legal or financial advice. If you're thinking about hurting yourself, in the US call or text 988 (Suicide and Crisis Lifeline); outside the US, <a href="https://findahelpline.com">findahelpline.com</a> lists free local lines. In an emergency, call 911 or your local emergency number.</p>
<h2>Third-party platforms</h2>
<p>Publishing to Bluesky, X, Facebook, Instagram or eBay, and sending email from Outlook, is subject to their terms. Posting to other platforms happens through your own apps, under their terms.</p>
<h2>Age</h2>
<p>You must be at least 13 (or the minimum age in your country) to use Hera.</p>
<h2>The service</h2>
<p>The service is provided as is, without warranties, to the extent the law allows. We may change or end features, and we may suspend accounts that break these terms. We'll tell you in the app before a change to these terms that affects you.</p>
<h2>Contact</h2>
<p><a href="mailto:${mail}">${mail}</a></p>`);
}
