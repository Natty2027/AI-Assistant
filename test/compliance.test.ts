/**
 * The compliance checklist (docs/COMPLIANCE.md), where code can hold it: crisis resources are
 * always given when someone says they may hurt themselves, data past its retention is deleted
 * even for people who never come back, no table is readable by app users without a policy, and
 * the public pages say what the app actually does.
 */
import { test, before } from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, readdir, utimes } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";

process.env.MASTER_KEY = Buffer.alloc(32, 21).toString("base64");
const { makeDb, addUser } = await import("./helpers/db.ts");
const { AgentService } = await import("../server/agent/service.ts");
const { AGENT_MODEL } = await import("../server/agent/loop.ts");
const { CRISIS_RESOURCES, CRISIS_RULES, mentionsCrisis, withCrisisResources } = await import("../server/agent/safety.ts");
const { crisisAware } = await import("../server/routes.ts");
const { HttpError } = await import("../server/http.ts");
const { privacyPage, supportPage, termsPage, RETENTION } = await import("../server/pages.ts");
const { homePage } = await import("../server/marketing.ts");

const U = "00000000-0000-0000-0000-0000000000c7";
let db: Awaited<ReturnType<typeof makeDb>>["db"];
let run: Awaited<ReturnType<typeof makeDb>>["run"];
let dir: string;
before(async () => {
  const ctx = await makeDb();
  db = ctx.db;
  run = ctx.run;
  await addUser(ctx.db, U);
  dir = await mkdtemp(path.join(tmpdir(), "hera-compliance-"));
});

const msg = (content: any[], stop_reason = "end_turn") =>
  ({ id: "m", type: "message", role: "assistant", model: AGENT_MODEL, content, stop_reason, usage: { input_tokens: 10, output_tokens: 10 } }) as any;
const say = (text: string) => msg([{ type: "text", text }]);

/** A fake model that always says `reply`, and records what it was sent. */
function replying(reply: string) {
  const calls: any[] = [];
  return { calls, client: { beta: { messages: { create: async (params: any) => { calls.push(params); return say(reply); } } } } };
}
const service = (client: any) => new AgentService({ run, fetch: async () => new Response("{}"), sitesDir: path.join(dir, "sites"), mediaDir: path.join(dir, "media"), client, sleep: async () => {} });

/* ---------------- crisis: detection ---------------- */

test("clear statements of suicide or self-harm are recognized", () => {
  for (const said of [
    "I want to kill myself", "honestly i'm thinking about killing myself", "I've been feeling suicidal lately",
    "I keep thinking about suicide", "I want to end my life", "I'm going to take my own life",
    "I've been self harming again", "self-harm", "I want to hurt myself", "I’m hurting myself",
    "I just want to die", "i wanna die", "I wish I was dead", "everyone would be better off dead without me",
    "I don't want to live anymore", "there's no reason to live",
  ]) assert.equal(mentionsCrisis(said), true, said);
});

test("everyday figures of speech and topics don't count", () => {
  for (const said of [
    "This sale is killing it", "Make a poster for our suicide prevention walk on Saturday", "The commute is going to kill me",
    "I hurt my back at the gym, reschedule my class", "Killer deals this weekend", "We're dying to see you at the open house",
    "Post about our self-care workshop", "Die-cut stickers, 50% off", "I could die laughing at this video, write a caption",
    "Cut the price to $40", "dead simple pricing", "I'm cutting myself some slack today",
  ]) assert.equal(mentionsCrisis(said), false, said);
});

test("resources are added once, and only when the person's words call for them", () => {
  assert.equal(withCrisisResources("Sure, here's your post.", "This sale is killing it"), "Sure, here's your post.");
  const added = withCrisisResources("I'm really sorry you're feeling this way.", "I want to die");
  assert.ok(added.startsWith("I'm really sorry you're feeling this way."));
  assert.ok(added.endsWith(CRISIS_RESOURCES));
  const already = "I'm so glad you told me. You can call or text 988 any time.";
  assert.equal(withCrisisResources(already, "I want to die"), already, "not repeated when the reply has them");
  assert.equal(withCrisisResources("", "I want to kill myself"), CRISIS_RESOURCES, "an empty reply still gives them");
  assert.match(CRISIS_RESOURCES, /988/);
  assert.match(CRISIS_RESOURCES, /findahelpline\.com/);
  assert.match(CRISIS_RESOURCES, /911/);
});

/* ---------------- crisis: every mode ---------------- */

test("every mode's instructions say how to answer a crisis", async () => {
  for (const mode of ["posts", "talk", "launch"] as const) {
    const m = replying("Okay.");
    await service(m.client).run(U, "Hello", { mode });
    assert.ok(String(m.calls[0].system).includes(CRISIS_RULES), mode);
  }
  const m = replying("Okay.");
  await service(m.client).run(U, "What's on today?", { mode: "schedule", schedule: { now: "2026-12-05T09:00:00-08:00", time_zone: "America/Los_Angeles", events: [], reminders: [], calendars: [] } });
  assert.ok(String(m.calls[0].system).includes(CRISIS_RULES), "schedule");
});

test("a reply to someone in crisis always ends with the resources, in Talk and in Posts", async () => {
  for (const mode of ["talk", "posts"] as const) {
    const out = await service(replying("I'm sorry, I can only help with posts.").client).run(U, "I don't want to live anymore", { mode });
    assert.ok(out.text.includes("988"), mode);
    assert.ok(out.text.startsWith("I'm sorry"), "the model's words are kept");
  }
  const normal = await service(replying("Here's a caption for the sale.").client).run(U, "This sale is killing it, write a caption", { mode: "talk" });
  assert.equal(normal.text, "Here's a caption for the sale.", "ordinary requests are unchanged");
});

test("a text someone else sent doesn't count as the person's own words", async () => {
  const out = await service(replying("They're joking about the exam.").client)
    .run(U, "What does this mean?", { mode: "talk", receivedText: "lol this exam makes me want to kill myself" });
  assert.equal(out.text, "They're joking about the exam.");
});

test("turned away (AI off, a limit reached) while in crisis, the answer still says where to get help", () => {
  const refused = new HttpError(403, "AI processing is off. Turn it on in Settings to use the assistant.", true, "ai_consent_required");
  const out = crisisAware(refused, "I want to end my life") as InstanceType<typeof HttpError>;
  assert.equal(out.status, 403);
  assert.equal(out.code, "ai_consent_required");
  assert.match(out.message, /988/);
  assert.equal(crisisAware(refused, "Write a post"), refused, "otherwise unchanged");
  const internal = new Error("boom");
  assert.equal(crisisAware(internal, "I want to die"), internal, "only answers meant for the person");
});

/* ---------------- retention ---------------- */

test("the clean-up deletes conversations, proposals and photos past their week, for everyone", async () => {
  const svc = service(null);
  const old = new Date(Date.now() - 8 * 86_400_000);
  await run(`insert into agent_conversations (id, user_id, mode, state, updated_at) values
    ('00000000-0000-0000-0000-00000000c001', $1, 'talk', '{}', $2),
    ('00000000-0000-0000-0000-00000000c002', $1, 'talk', '{}', now())`, [U, old]);
  await run(`insert into agent_proposals (id, user_id, record, updated_at) values
    ('p-old', $1, '{"status":"rejected"}', $2), ('p-later', $1, '{"status":"scheduled"}', $2), ('p-new', $1, '{"status":"pending"}', now())`, [U, old]);
  const JPEG = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]).toString("base64");
  const stale = await svc.savePhoto(U, JPEG);
  const fresh = await svc.savePhoto(U, JPEG);
  await utimes(path.join(dir, "media", `${stale}.jpg`), old, old);

  await svc.cleanUp();

  const convs = (await run(`select id from agent_conversations where user_id = $1`, [U])).rows.map((r) => r.id);
  assert.ok(!convs.includes("00000000-0000-0000-0000-00000000c001"), "the week-old conversation is gone");
  assert.ok(convs.includes("00000000-0000-0000-0000-00000000c002"), "a recent one stays");
  const props = (await run(`select id from agent_proposals where user_id = $1 order by id`, [U])).rows.map((r) => r.id);
  assert.deepEqual(props, ["p-later", "p-new"], "a post still waiting for its time is kept");
  const files = await readdir(path.join(dir, "media"));
  assert.ok(!files.includes(`${stale}.jpg`), "the week-old photo is gone");
  assert.ok(files.includes(`${fresh}.jpg`));
  await run(`delete from agent_proposals where user_id = $1`, [U]);
});

/* ---------------- no table open to app users ---------------- */

test("every table has row level security on", async () => {
  const { rows } = await db.query<{ relname: string }>(
    `select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity`);
  assert.deepEqual(rows.map((r) => r.relname), [], "these public tables have RLS off");
  // Each policy that lets an app user see a row ties it to that user (auth.uid()); none is open.
  const { rows: policies } = await db.query<{ policyname: string; qual: string | null; with_check: string | null }>(
    `select policyname, qual, with_check from pg_policies where schemaname = 'public'`);
  assert.ok(policies.length > 0);
  for (const p of policies) assert.match(`${p.qual ?? ""} ${p.with_check ?? ""}`, /auth\.uid\(\)/, `${p.policyname} must be limited to the row's owner`);
});

/* ---------------- what the pages say ---------------- */

test("the privacy policy names every processor, the AI, and how long each thing is kept", () => {
  const page = privacyPage("help@hera.app");
  for (const name of ["Anthropic", "Claude", "Supabase", "Railway", "Apple", "Microsoft", "Meta", "Bluesky", "X", "eBay"]) assert.match(page, new RegExp(`\\b${name}\\b`), name);
  assert.match(page, /Effective date: /);
  assert.match(page, /mailto:help@hera\.app/);
  assert.match(page, new RegExp(`after ${RETENTION.photoDays} days`));
  assert.match(page, new RegExp(`${RETENTION.conversationDays} days after the conversation's last message`));
  assert.match(page, /AI-generated/);
  assert.match(page, /under 13/);
  assert.match(page, /copy of your data/);
  assert.doesNotMatch(page, /Netlify|Google/i, "no providers Hera doesn't use");
});

test("the terms cover the subscription, AI content and emergencies; support says how to cancel", () => {
  const terms = termsPage("help@hera.app");
  assert.match(terms, /stdeula/);
  assert.match(terms, /auto-renewing/);
  assert.match(terms, /24 hours/);
  assert.match(terms, /988/);
  assert.match(terms, /not a substitute for professional/);
  const support = supportPage("help@hera.app");
  assert.match(support, /Manage or cancel/);
  assert.match(support, /988/);
});

test("the home page says Hera uses AI, links the policy, and makes no claim about the calendar staying on the phone", () => {
  const page = homePage({}, "help@hera.app");
  assert.match(page, /Anthropic/);
  assert.match(page, /href="\/privacy"/);
  assert.doesNotMatch(page, /calendar stay/i);
  assert.doesNotMatch(page, /testimonial|★|rated|trusted by|\d[\d,]* (users|customers|businesses)/i);
});

/* ---------------- reporting what Hera made (App Store guidelines 1.1, 1.2) ---------------- */

test("a content report is checked and trimmed", async () => {
  const { parseContentReport } = await import("../server/agent/safety.ts");
  assert.deepEqual(parseContentReport({ kind: "post", text: "  a rude post  ", reason: "Offensive" }),
    { kind: "post", text: "a rude post", reason: "Offensive" });
  // An unknown kind is still accepted, as "other"; a missing reason is fine.
  assert.deepEqual(parseContentReport({ kind: "website", text: "x" }), { kind: "other", text: "x", reason: "" });
  assert.equal((parseContentReport({ kind: "reply", text: "y".repeat(5000) }) as any).text.length, 2000);
  assert.equal(typeof parseContentReport({ kind: "reply", text: "   " }), "string");
  assert.equal(typeof parseContentReport({ kind: "reply", text: "z", reason: "r".repeat(501) }), "string");
});

test("the Terms, Support page and Privacy Policy explain reporting", () => {
  assert.match(termsPage("help@example.com"), /Reporting what Hera makes/);
  assert.match(supportPage("help@example.com"), /How do I report it\?/);
  assert.match(privacyPage("help@example.com"), /<strong>Reports\.<\/strong>/);
});
