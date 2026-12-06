/**
 * Promo-only stand-in server: like scripts/mock-app-server.mjs, but every run returns a full,
 * realistic Launch Kit (poster, posts, email with invite, calendar changes) so the real app can be
 * screenshotted in the Simulator with rich content. Not used by the app or the real server.
 *
 *   node promo/tools/mock-promo-server.mjs      then launch the app with
 *   SIMCTL_CHILD_CC_SERVER_URL=http://localhost:4481 SIMCTL_CHILD_CC_ACCESS_TOKEN=dev xcrun simctl launch booted <bundle id>
 */
import http from "node:http";
import crypto from "node:crypto";

const PORT = Number(process.env.PORT ?? 4481);
const connections = [
  { id: "c-bsky", kind: "social", provider: "bluesky", platform: "bluesky", label: "Bluesky (@claycorner.bsky.social)" },
];
let n = 0;
const iso = (days, h, m = 0) => { const d = new Date(); d.setDate(d.getDate() + days); d.setHours(h, m, 0, 0); return d.toISOString(); };
// "This Saturday": the next Saturday after today (a week out when today is Saturday), and the Friday before it.
const toSat = ((6 - new Date().getDay() + 7) % 7) || 7;
function proposal(kind, label, summary, payload, extra = {}) {
  return { id: `p${++n}`, kind, label, summary, payload, payloadHash: `hash${n}`, checks: [], tainted: false,
    status: "pending", expiresAt: new Date(Date.now() + 86_400_000).toISOString(), result: null, canBeCarriedOut: true, ...extra };
}
const bsky = proposal("social.post", "Publish a social post", "Announce the open house on Bluesky", {
  connectionId: "c-bsky", text: "Open house at Clay Corner this Saturday, 10 to 2! Tour the studio, try the wheel and meet our teachers. Free, all ages. 🏺", link: "https://claycorner.example/", sponsored: false, mediaRefs: [], postAt: iso(1, 9),
}, { scheduledFor: iso(1, 9) });
const bsky2 = proposal("social.post", "Publish a social post", "Countdown post on Bluesky", {
  connectionId: "c-bsky", text: "Two days until our open house! Bring a friend and leave with a mug you made yourself. Saturday 10 to 2.", link: null, sponsored: false, mediaRefs: [],
});
const listing = proposal("marketplace.listing", "List an item on eBay", "Hand-thrown stoneware mug, speckled glaze", {
  title: "Handmade Stoneware Mug, Speckled Cream Glaze, 12 oz", description: "Wheel-thrown in our studio and glazed in a speckled cream. Holds about 12 oz. Dishwasher safe.",
  price: "28.00", categoryName: "Pottery & Glass > Mugs", condition: "NEW", quantity: 1, postalCode: "95819",
  aspects: { Material: ["Stoneware"], Color: ["Cream"], Capacity: ["12 oz"] },
});
let proposals = [bsky, bsky2, listing];

function run(mode) {
  const posters = [{ id: "poster1", style: "bold", headline: "Open House", subheadline: "Tour the studio, meet the team",
    details: ["Saturday · 10 AM – 2 PM", "Clay Corner, 12 Main St", "Free · All ages"], callToAction: "RSVP today", footer: "claycorner.com", emoji: "🏺", usePhoto: false, problems: [] }];
  const drafts = [
    { id: "d1", connectionId: "c-bsky", platform: "bluesky", text: bsky.payload.text, link: bsky.payload.link, sponsored: false, problems: [], postAt: iso(1, 9) },
    { id: "d2", connectionId: null, platform: "instagram", text: "Ever wanted to try the wheel? 🏺 Our open house is this Saturday, 10 to 2. Tour the studio, meet the teachers and make something with your hands. Free for all ages. #pottery #openhouse", link: null, sponsored: false, problems: [] },
    { id: "d3", connectionId: null, platform: "facebook", text: "You're invited! Clay Corner's open house is this Saturday from 10 AM to 2 PM at 12 Main St. Free studio tours, wheel demos and snacks. Bring the whole family.", link: "https://claycorner.example/", sponsored: false, problems: [] },
  ];
  const emailDrafts = [{ id: "e1", to: ["members@claycorner.example"], cc: [], subject: "You're invited: Open House this Saturday",
    body: "Hi everyone,\n\nWe're opening the studio doors this Saturday from 10 AM to 2 PM. Come tour the space, try the wheel and meet our teachers. Bring a friend!\n\nThe invite is attached so it lands on your calendar.\n\nSee you there,\nNat",
    invite: { title: "Clay Corner Open House", start: iso(toSat, 10), end: iso(toSat, 14), location: "Clay Corner, 12 Main St", ics: "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nEND:VCALENDAR" } }];
  const scheduleChanges = [
    { id: "s1", kind: "add_event", summary: "Add the open house to your calendar", title: "Clay Corner Open House", start: iso(toSat, 10), end: iso(toSat, 14), location: "Clay Corner, 12 Main St" },
    { id: "s2", kind: "add_reminder", summary: "Remind you to buy snacks on Friday", title: "Buy snacks for the open house", due: iso(toSat - 1, 17) },
  ];
  if (mode === "schedule") return { status: "done", text: "Here's the plan: the open house goes on your calendar for Saturday 10 to 2, and I'll remind you Friday at 5 to pick up snacks. Approve them and they're added.", tainted: false, proposals: [], drafts: [], scheduleChanges };
  return { status: "done",
    text: "Your open house kit is ready: a poster in every size, posts for Bluesky, Instagram and Facebook, an email with a calendar invite, and two calendar changes. Nothing goes out until you approve it.",
    tainted: false, proposals: [bsky], drafts, posterDrafts: posters, emailDrafts, scheduleChanges, conversationId: "conv1" };
}

const send = (res, status, body) => { res.writeHead(status, { "Content-Type": "application/json" }); res.end(JSON.stringify(body)); };
const runs = new Map();
http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://localhost:${PORT}`);
  let raw = ""; for await (const c of req) raw += c;
  const body = raw ? JSON.parse(raw) : {};
  console.log(req.method, url.pathname, body.mode ?? "");
  const p = url.pathname;
  if (p === "/consent/ai") return send(res, 200, req.method === "GET" ? { granted: true, at: new Date().toISOString() } : { ok: true });
  if (p === "/agent/connections") return send(res, 200, { connections });
  if (p === "/agent/memories") return send(res, 200, { memories: [{ id: "m1", text: "Runs Clay Corner, a pottery studio at 12 Main St", createdAt: new Date().toISOString() }] });
  if (p === "/billing/status") return send(res, 200, { plan: "free", used: 3, limit: 20, resetsAt: iso(26, 0), enforced: false, proExpiresAt: null });
  if (req.method === "POST" && p === "/agent/run") { await new Promise((r) => setTimeout(r, 1200)); return send(res, 200, run(body.mode)); }
  if (req.method === "POST" && p === "/agent/runs") { const id = crypto.randomUUID(); runs.set(id, { readyAt: Date.now() + 1500, result: run(body.mode) }); return send(res, 200, { run_id: id }); }
  const r = p.match(/^\/agent\/runs\/([^/]+)$/);
  if (r) { const job = runs.get(r[1]); if (!job) return send(res, 404, { error: "lost", code: "run_lost" });
    const left = job.readyAt - Date.now(); if (left > 0) await new Promise((d) => setTimeout(d, left));
    return send(res, 200, { status: "finished", result: job.result }); }
  if (p === "/agent/proposals") return send(res, 200, { proposals });
  const m = p.match(/^\/agent\/proposals\/([^/]+)\/(approve|execute|reject)$/);
  if (m) { const t = proposals.find((x) => x.id === m[1]); if (!t) return send(res, 404, { error: "No such proposal." });
    if (m[2] === "approve") { t.status = "approved"; return send(res, 200, { ok: true, token: "t", expires_at: new Date(Date.now() + 900_000).toISOString() }); }
    if (m[2] === "execute") { t.status = "executed"; t.result = { ok: true, ref: null, detail: "Done" }; return send(res, 200, { ok: true, proposal: t }); }
    t.status = "rejected"; return send(res, 200, { ok: true }); }
  send(res, 404, { error: `no route for ${req.method} ${p}` });
}).listen(PORT, () => console.log(`promo mock server on http://localhost:${PORT}`));
