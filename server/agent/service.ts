/**
 * Ties the assistant to a real person: their publishing connections, their photos, their
 * proposals, and the executors that can carry an approved action out today (posting to Bluesky,
 * X, a Facebook Page or Instagram; listing an item on eBay; sending an email from Outlook).
 *
 * The database access and network are passed in, so the same code runs against Postgres and the
 * real platforms in production and against PGlite and fakes in tests.
 */
import { createHash } from "node:crypto";
import { rm } from "node:fs/promises";
import path from "node:path";
import { ActionError, ActionStore, type ExecutionResult, type Proposal } from "./approvals.ts";
import { ACTIONS, EMAIL_ADDRESS, isPlatform, MAX_EMAIL_RECIPIENTS, type ActionKind, type Context, type Platform } from "./policy.ts";
import { runAgent, type AgentDeps, type AgentMode, type AgentResult } from "./loop.ts";
import { ScheduleSnapshot } from "./schedule.ts";
import { MemoryStore } from "./memory.ts";
import { parseCredential, publishPost, verifyCredential, type BlueskyCredential } from "./bluesky.ts";
import * as x from "./x.ts";
import * as meta from "./meta.ts";
import * as ebay from "./ebay.ts";
import * as outlook from "./outlook.ts";
import { MediaError, MediaStore } from "./media.ts";
import { withCrisisResources } from "./safety.ts";
import { appReturnUrl, OAuthStates, PendingConnections, redirectUri, type OAuthProvider } from "./oauth.ts";
import type { OAuthClient } from "../config.ts";
import { ProviderError, type FetchLike, type Run } from "../shared.ts";
import { decryptToken, encryptToken, newDataKeyId } from "../crypto/envelope.ts";

/** What can actually be carried out today. Approving anything else is refused up front, so
 *  nobody approves something that has nowhere to go. A post or a listing can only target a
 *  connected account, and every account that can be connected can carry it out. */
export const EXECUTABLE: ReadonlySet<ActionKind> = new Set<ActionKind>(["social.post", "marketplace.listing", "email.send"]);

/** Which platform each social provider posts to. */
const SOCIAL_PROVIDERS: Record<string, Platform> = { bluesky: "bluesky", x: "x", facebook: "facebook", instagram: "instagram" };

const PROVIDER_NAMES: Record<string, string> = { bluesky: "Bluesky", x: "X", facebook: "Facebook", instagram: "Instagram" };

export interface ServiceDeps {
  run: Run;
  fetch: FetchLike;
  /** Where Hera used to keep people's website files. Only read to delete an old folder with the
   *  account (see forget). */
  sitesDir: string;
  /** null when no AI key is configured: everything except running the assistant still works. */
  client: AgentDeps["client"] | null;
  store?: ActionStore;
  sleep?: (ms: number) => Promise<void>;
  /** Where attached photos are kept (see media.ts). */
  mediaDir: string;
  /** Sign-in with X and Meta. Each is off until this server's public address and that
   *  platform's developer app are configured. */
  oauth?: { publicUrl?: string; x?: OAuthClient; meta?: OAuthClient; metaConfigId?: string;
    /** Selling on eBay: the developer keyset, its RuName, and whether to use eBay's test site. */
    ebay?: OAuthClient; ebayRuName?: string; ebaySandbox?: boolean;
    /** Outlook: the Microsoft Entra app (sending approved emails, reading the inbox if allowed). */
    microsoft?: OAuthClient };
}

export interface ConnectionView {
  id: string; kind: string; provider: string; platform: Platform | null; label: string;
  /** Outlook only: the person let Hera read their inbox. Off until they turn it on. */
  readInbox: boolean;
}

/** An email Hera wrote, remembered for a day so sending it from Outlook carries what the server
 *  knows about it: whether outside content shaped it, and the invite it made. The app's copy of
 *  either is never trusted for that. */
interface WrittenEmail { userId: string; tainted: boolean; invite: { title: string; ics: string } | null; expires: number }
const WRITTEN_EMAIL_TTL_MS = 24 * 3_600_000;

export interface ProposalView {
  id: string; kind: ActionKind; label: string; summary: string;
  payload: Readonly<Record<string, unknown>>; payloadHash: string;
  checks: Proposal["checks"]; tainted: boolean; status: Proposal["status"];
  expiresAt: string; result: Proposal["result"] | null; canBeCarriedOut: boolean;
  /** When an approved scheduled post goes out. */
  scheduledFor: string | null;
}

/** The person's clock as the app sends it: a time with an offset and an IANA zone name. */
export function readLocalTime(raw: unknown): { now: string; timeZone: string } | null {
  if (!raw || typeof raw !== "object") return null;
  const { now, time_zone: tz } = raw as Record<string, unknown>;
  if (typeof now !== "string" || typeof tz !== "string") return null;
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?([+-]\d{2}:\d{2}|Z)$/.test(now) || !/^[A-Za-z_]+(\/[A-Za-z0-9_+-]+){0,2}$/.test(tz)) return null;
  return { now, timeZone: tz };
}

export function viewOf(p: Proposal): ProposalView {
  return {
    id: p.id, kind: p.kind, label: ACTIONS[p.kind].label, summary: p.summary,
    payload: p.payload, payloadHash: p.payloadHash, checks: p.checks, tainted: p.tainted,
    status: p.status, expiresAt: p.expiresAt.toISOString(), result: p.result ?? null,
    canBeCarriedOut: EXECUTABLE.has(p.kind),
    scheduledFor: p.scheduledFor?.toISOString() ?? null,
  };
}

export class AgentService {
  readonly store: ActionStore;
  readonly media: MediaStore;
  readonly memory: MemoryStore;
  private readonly oauthStates = new OAuthStates();
  private readonly pendingConnections = new PendingConnections<{ x: x.XCredential } | { meta: meta.MetaPage[] } | { ebay: ebay.EbayCredential } | { outlook: outlook.OutlookCredential }>();
  private readonly writtenEmails = new Map<string, WrittenEmail>();
  /** Whether the database has migration 010's read_inbox column; until it does, nothing reads it. */
  private hasReadInbox: boolean | null = null;
  private ebayAppTokens: ebay.AppTokens | null = null;

  constructor(private readonly d: ServiceDeps) {
    this.store = d.store ?? new ActionStore();
    this.media = new MediaStore(d.mediaDir);
    this.memory = new MemoryStore(d.run);
  }

  /** The person's owner id for their photos (a hash, so a photo's address never reveals their
   *  user id). Server-derived, never user- or model-supplied. Named for the website folders it
   *  first named; changing it would orphan every saved photo. */
  siteIdFor(userId: string): string {
    return `u-${createHash("sha256").update(userId).digest("hex").slice(0, 24)}`;
  }

  /** Account deletion: the person's photos, proposals and unfinished sign-ins. Connections live in
   *  the database and are deleted with the rest of their rows. */
  async forget(userId: string): Promise<void> {
    this.store.forget(userId);
    this.oauthStates.forget(userId);
    this.pendingConnections.forget(userId);
    this.memory.forgetAll(userId);
    for (const [id, e] of this.writtenEmails) if (e.userId === userId) this.writtenEmails.delete(id);
    // A website Hera built before website building was removed may still be on disk: it's theirs too.
    await rm(path.join(this.d.sitesDir, this.siteIdFor(userId)), { recursive: true, force: true });
    await this.media.removeAll(this.siteIdFor(userId));
  }

  /* ---------------- photos ---------------- */

  async savePhoto(userId: string, base64: unknown): Promise<string> {
    try {
      return await this.media.save(this.siteIdFor(userId), base64);
    } catch (e) {
      if (e instanceof MediaError) throw new ActionError("bad_media", e.message);
      throw e;
    }
  }

  /** The public address Meta downloads a photo from. */
  private photoUrl(id: string): string | null {
    return this.d.oauth?.publicUrl ? `${this.d.oauth.publicUrl}/media/${id}.jpg` : null;
  }

  /* ---------------- connections ---------------- */

  /** Website hosting (Netlify) connections from before website building was removed are left
   *  out: nothing can use them. They're deleted with the account like every other row. */
  async connections(userId: string): Promise<ConnectionView[]> {
    const read = (await this.readInboxColumn()) ? "read_inbox" : "false as read_inbox";
    const { rows } = await this.d.run(
      `select id, kind, provider, label, ${read} from action_connections
        where user_id = $1 and revoked_at is null and kind <> 'hosting' order by created_at`, [userId]);
    return rows.map((r) => ({
      id: r.id, kind: r.kind, provider: r.provider, platform: SOCIAL_PROVIDERS[r.provider] ?? null, label: r.label,
      readInbox: r.read_inbox === true,
    }));
  }

  /** A database from before migration 010 has no read_inbox column: every other account still
   *  lists and works, and Outlook can't be connected until it's run. Checked once. */
  private async readInboxColumn(): Promise<boolean> {
    if (this.hasReadInbox === null) {
      const { rows } = await this.d.run(
        `select 1 from information_schema.columns where table_name = 'action_connections' and column_name = 'read_inbox'`, []);
      this.hasReadInbox = rows.length > 0;
      if (!this.hasReadInbox) console.error("[outlook] action_connections has no read_inbox column: run db/migrations/010_outlook.sql");
    }
    return this.hasReadInbox;
  }

  /** Checks the app password with Bluesky before storing it, so a typo fails now, not at post time. */
  async connectBluesky(userId: string, identifier: unknown, appPassword: unknown): Promise<ConnectionView> {
    let cred: BlueskyCredential;
    let verified: { label: string; handle: string };
    try {
      cred = parseCredential(identifier, appPassword);
      verified = await verifyCredential(cred, this.d.fetch);
    } catch (e) {
      if (e instanceof ProviderError && e.kind === "rejected") throw new ActionError("bad_token", e.message);
      if (e instanceof ProviderError && e.kind === "unauthorized") throw new ActionError("bad_token", "Bluesky didn't accept that handle and app password.");
      throw new ActionError("provider_unavailable", "Couldn't reach Bluesky to check the app password. Try again shortly.");
    }
    const keyId = newDataKeyId();
    const { rows } = await this.d.run(
      `insert into action_connections (user_id, kind, provider, label, token_ct, data_key_id, target_ref)
       values ($1, 'social', 'bluesky', $2, $3, $4, $5) returning id`,
      [userId, verified.label, encryptToken(JSON.stringify(cred), keyId), keyId, verified.handle]);
    return { id: rows[0].id, kind: "social", provider: "bluesky", platform: "bluesky", label: verified.label, readInbox: false };
  }

  /* ---------------- sign-in with X and Meta ---------------- */

  /** Which sign-ins this server can offer, for the app. */
  oauthAvailable(): Record<OAuthProvider, boolean> {
    const o = this.d.oauth;
    return { x: Boolean(o?.publicUrl && o.x), meta: Boolean(o?.publicUrl && o.meta), ebay: Boolean(o?.publicUrl && o.ebay && o.ebayRuName),
      outlook: Boolean(o?.publicUrl && o.microsoft) };
  }

  /** The developer app that signs in to `provider`; Outlook signs in with Microsoft. */
  private clientFor(provider: OAuthProvider): OAuthClient | undefined {
    const o = this.d.oauth;
    return provider === "outlook" ? o?.microsoft : o?.[provider];
  }

  /** The platform's sign-in page for this person; the app opens it in a secure browser sheet. */
  beginOAuth(userId: string, provider: OAuthProvider): string {
    const o = this.d.oauth;
    const client = this.clientFor(provider);
    if (!o?.publicUrl || !client || (provider === "ebay" && !o.ebayRuName)) {
      const name = { x: "X", ebay: "eBay", meta: "Facebook and Instagram", outlook: "Outlook" }[provider];
      throw new ActionError("provider_unavailable", `Connecting ${name} isn't set up on this server yet.`);
    }
    const { state, challenge } = this.oauthStates.begin(userId, provider);
    if (provider === "ebay") return ebay.authorizeUrl(client, o.ebayRuName!, state, this.ebayHosts);
    const back = redirectUri(o.publicUrl, provider);
    if (provider === "outlook") return outlook.authorizeUrl(client, back, state, challenge);
    return provider === "x" ? x.authorizeUrl(client, back, state, challenge) : meta.authorizeUrl(client, back, state, o.metaConfigId);
  }

  /**
   * The platform sent the browser back. Trades the code for tokens and holds the result for the
   * app to confirm (confirmOAuth); nothing is saved here. Returns where to send the browser next
   * (the app's hera:// address). Never throws: every failure becomes a message the app shows.
   */
  async finishOAuth(provider: OAuthProvider, query: URLSearchParams): Promise<string> {
    const fail = (message: string) => appReturnUrl(provider, { ok: false, message });
    const pending = this.oauthStates.finish(query.get("state") ?? "", provider);
    if (!pending) return fail("That sign-in expired. Please try connecting again.");
    // The person pressed Cancel or declined the permissions on the platform's page.
    if (query.get("error")) return fail("Connecting was cancelled.");
    const code = query.get("code");
    const o = this.d.oauth;
    const client = this.clientFor(provider);
    if (!code || !o?.publicUrl || !client) return fail("Something went wrong signing in. Please try again.");
    const back = redirectUri(o.publicUrl, provider);
    try {
      if (provider === "ebay") {
        const cred = await ebay.exchangeCode(client, code, o.ebayRuName ?? "", this.d.fetch, this.ebayHosts);
        return appReturnUrl(provider, { ok: true, pending: this.pendingConnections.hold(pending.userId, provider, { ebay: cred }) });
      }
      if (provider === "outlook") {
        const cred = await outlook.exchangeCode(client, code, pending.verifier, back, this.d.fetch);
        return appReturnUrl(provider, { ok: true, pending: this.pendingConnections.hold(pending.userId, provider, { outlook: cred }) });
      }
      if (provider === "x") {
        const cred = await x.exchangeCode(client, code, pending.verifier, back, this.d.fetch);
        return appReturnUrl(provider, { ok: true, pending: this.pendingConnections.hold(pending.userId, provider, { x: cred }) });
      }
      const pages = await meta.exchangeCode(client, code, back, this.d.fetch);
      if (!pages.length) {
        return fail("No Facebook Page was shared. Hera posts to Facebook Pages (not personal profiles) and to Instagram Business or Creator accounts linked to a Page. Create or pick a Page, then connect again.");
      }
      return appReturnUrl(provider, { ok: true, pending: this.pendingConnections.hold(pending.userId, provider, { meta: pages }) });
    } catch (e) {
      if (e instanceof ProviderError && e.kind === "unauthorized") return fail("The sign-in wasn't accepted. Please try again.");
      if (e instanceof ProviderError) return fail("Couldn't finish connecting right now. Try again shortly.");
      console.error(`[oauth] ${provider} sign-in failed`, e instanceof Error ? e.message : e);
      return fail("Something went wrong signing in. Please try again.");
    }
  }

  /**
   * The app, signed in, confirms a finished sign-in. Saved only if it's the same person who
   * started it. Returns a note when there's something they should know.
   */
  async confirmOAuth(userId: string, pendingId: unknown): Promise<{ note: string | null }> {
    const held = typeof pendingId === "string" ? this.pendingConnections.take(pendingId, userId) : null;
    if (!held) throw new ActionError("not_found", "That sign-in expired or wasn't started from this account. Please connect again.");
    if ("x" in held.value) {
      await this.saveX(userId, held.value.x);
      return { note: null };
    }
    if ("ebay" in held.value) {
      await this.saveEbay(userId, held.value.ebay);
      return { note: null };
    }
    if ("outlook" in held.value) {
      await this.saveOutlook(userId, held.value.outlook);
      return { note: null };
    }
    await this.saveMeta(userId, held.value.meta);
    // Business accounts only: Instagram connects through a Page it's linked to, never on its own.
    return { note: held.value.meta.some((p) => p.instagram) ? null
      : "Your Facebook Page is connected, but no Instagram Business or Creator account is linked to it, so Instagram isn't. Switch Instagram to a professional account, link it to this Page, then connect again." };
  }

  /** One refresh at a time per connection: X (and sometimes Microsoft) replaces the refresh token
   *  on every use, so two requests refreshing at once would leave one holding a dead token. Reads
   *  the latest saved credential inside the lock, and saves the new one before anything else. */
  private readonly refreshes = new Map<string, Promise<unknown>>();
  private freshXCredential(connectionId: string, client: OAuthClient): Promise<x.XCredential> {
    return this.lockedRefresh<x.XCredential>(connectionId, (before) => x.freshCredential(client, before, this.d.fetch));
  }
  private freshOutlookCredential(connectionId: string, client: OAuthClient): Promise<outlook.OutlookCredential> {
    return this.lockedRefresh<outlook.OutlookCredential>(connectionId, (before) => outlook.freshCredential(client, before, this.d.fetch));
  }
  private async lockedRefresh<C>(connectionId: string, refresh: (before: C) => Promise<C>): Promise<C> {
    const previous = this.refreshes.get(connectionId) ?? Promise.resolve();
    const next = previous.catch(() => {}).then(async () => {
      const { rows } = await this.d.run(`select token_ct, data_key_id from action_connections where id = $1`, [connectionId]);
      if (!rows[0]) throw new ActionError("not_found", "That account is no longer connected.");
      const before = JSON.parse(decryptToken(Buffer.from(rows[0].token_ct), rows[0].data_key_id)) as C;
      const cred = await refresh(before);
      if (cred !== before) {
        const keyId = newDataKeyId();
        await this.d.run(`update action_connections set token_ct = $2, data_key_id = $3 where id = $1`,
          [connectionId, encryptToken(JSON.stringify(cred), keyId), keyId]);
      }
      return cred;
    });
    this.refreshes.set(connectionId, next);
    try {
      return await next;
    } finally {
      if (this.refreshes.get(connectionId) === next) this.refreshes.delete(connectionId);
    }
  }

  private async insertSocial(userId: string, provider: string, label: string, secret: string, targetRef: string): Promise<void> {
    const keyId = newDataKeyId();
    await this.d.run(
      `insert into action_connections (user_id, kind, provider, label, token_ct, data_key_id, target_ref)
       values ($1, 'social', $2, $3, $4, $5, $6)`,
      [userId, provider, label, encryptToken(secret, keyId), keyId, targetRef]);
  }

  /** One row per X account; signing in to the same account again replaces it. */
  private async saveX(userId: string, cred: x.XCredential): Promise<void> {
    await this.d.run(`delete from action_connections where user_id = $1 and provider = 'x' and target_ref = $2`, [userId, cred.username]);
    await this.insertSocial(userId, "x", `X (@${cred.username})`, JSON.stringify(cred), cred.username);
  }

  /** One row per eBay account; signing in to the same account again replaces it. */
  private async saveEbay(userId: string, cred: ebay.EbayCredential): Promise<void> {
    await this.d.run(`delete from action_connections where user_id = $1 and provider = 'ebay' and target_ref = $2`, [userId, cred.userId]);
    const keyId = newDataKeyId();
    await this.d.run(
      `insert into action_connections (user_id, kind, provider, label, token_ct, data_key_id, target_ref)
       values ($1, 'marketplace', 'ebay', $2, $3, $4, $5)`,
      [userId, `eBay (${cred.username})`, encryptToken(JSON.stringify(cred), keyId), keyId, cred.userId]);
  }

  /** One row per Microsoft account; signing in to the same account again replaces it, keeping
   *  whether the person let Hera read the inbox. */
  private async saveOutlook(userId: string, cred: outlook.OutlookCredential): Promise<void> {
    if (!(await this.readInboxColumn())) {
      throw new ActionError("provider_unavailable", "Outlook can't be connected until the server's database is updated. Please try again later.");
    }
    const { rows } = await this.d.run(
      `delete from action_connections where user_id = $1 and provider = 'outlook' and target_ref = $2 returning read_inbox`, [userId, cred.accountId]);
    const keyId = newDataKeyId();
    await this.d.run(
      `insert into action_connections (user_id, kind, provider, label, token_ct, data_key_id, target_ref, read_inbox)
       values ($1, 'email', 'outlook', $2, $3, $4, $5, $6)`,
      [userId, `Outlook (${cred.email})`, encryptToken(JSON.stringify(cred), keyId), keyId, cred.accountId, rows.some((r) => r.read_inbox === true)]);
  }

  /* ---------------- Outlook: reading (if allowed) and sending (once approved) ---------------- */

  /** "Let Hera read my Outlook inbox": off until the person turns it on, per account. */
  async setInboxReading(userId: string, id: string, on: unknown): Promise<ConnectionView> {
    if (typeof on !== "boolean") throw new ActionError("bad_setting", "read_inbox must be true or false.");
    if (!(await this.readInboxColumn())) throw new ActionError("provider_unavailable", "This setting isn't available on this server yet.");
    const { rows } = await this.d.run(
      `update action_connections set read_inbox = $3 where id = $1 and user_id = $2 and provider = 'outlook' and revoked_at is null returning id`,
      [id, userId, on]);
    if (!rows[0]) throw new ActionError("not_found", "That isn't one of your connected Outlook accounts.");
    return (await this.connections(userId)).find((c) => c.id === id)!;
  }

  /** The person's Outlook account (the first connected), as the assistant sees it. Absent when
   *  this server isn't set up for Outlook. Reading checks the person's setting again every time. */
  async outlookFor(userId: string): Promise<AgentDeps["outlook"]> {
    const client = this.d.oauth?.microsoft;
    if (!client || !this.d.oauth?.publicUrl) return undefined;
    const account = (await this.connections(userId)).find((c) => c.provider === "outlook");
    const reading = async <T>(work: (cred: outlook.OutlookCredential) => Promise<T>): Promise<T> => {
      if (!account) throw new ActionError("not_connected", "The person hasn't connected Outlook. They can connect it in Accounts.");
      const { rows } = await this.d.run(
        `select id, read_inbox from action_connections where id = $1 and user_id = $2 and provider = 'outlook' and revoked_at is null`, [account.id, userId]);
      if (!rows[0]?.read_inbox) throw new ActionError("not_allowed", "Reading the inbox is off. The person can turn on \"Let Hera read my Outlook inbox\" in Accounts.");
      return this.withOutlook(rows[0].id, client, work);
    };
    return {
      connected: Boolean(account),
      canRead: Boolean(account?.readInbox),
      latest: () => reading((cred) => outlook.latestMessages(cred, this.d.fetch)),
      message: (id) => reading((cred) => outlook.readMessage(cred, id, this.d.fetch)),
    };
  }

  /** Runs `work` with a fresh credential. A connection Microsoft no longer accepts is marked for
   *  reconnecting, and the error says so. */
  private async withOutlook<T>(connectionId: string, client: OAuthClient, work: (cred: outlook.OutlookCredential) => Promise<T>): Promise<T> {
    try {
      return await work(await this.freshOutlookCredential(connectionId, client));
    } catch (e) {
      if (e instanceof ProviderError && e.kind === "unauthorized") {
        await this.d.run(`update action_connections set revoked_at = now() where id = $1`, [connectionId]);
        throw new ProviderError("unauthorized", "Outlook no longer accepts this connection. Reconnect Outlook in Accounts", e.status);
      }
      throw e;
    }
  }

  /** Emails written in a run, remembered for sending from Outlook (see WrittenEmail). */
  private rememberEmails(userId: string, drafts: AgentResult["emailDrafts"]): void {
    const now = Date.now();
    for (const [id, e] of this.writtenEmails) if (e.expires < now) this.writtenEmails.delete(id);
    for (const d of drafts) {
      this.writtenEmails.set(d.id, { userId, tainted: d.tainted === true, expires: now + WRITTEN_EMAIL_TTL_MS,
        invite: d.invite ? { title: d.invite.title, ics: d.invite.ics } : null });
    }
  }

  /**
   * "Send from Outlook" on an email Hera wrote: the email as the person edited it becomes a
   * proposal, which they then approve (exact content, by its hash) and send. Whether outside
   * content shaped it, and the invite, come from the server's own record of the draft; an email
   * it has no record of (written over a day ago, or before a restart) is treated as shaped by
   * outside content and goes without the invite.
   */
  async proposeEmail(userId: string, body: Record<string, unknown>): Promise<ProposalView> {
    if (!this.d.oauth?.microsoft) throw new ActionError("provider_unavailable", "Sending from Outlook isn't set up on this server yet.");
    const accounts = (await this.connections(userId)).filter((c) => c.provider === "outlook");
    const account = typeof body.connection_id === "string" ? accounts.find((c) => c.id === body.connection_id) : accounts[0];
    if (!account) throw new ActionError("not_connected", "Connect Outlook in Accounts to send emails from it.");
    const list = (v: unknown) => (Array.isArray(v) ? v : []).filter((a): a is string => typeof a === "string").map((a) => a.trim()).filter(Boolean);
    const to = list(body.to), cc = list(body.cc);
    if (!to.length) throw new ActionError("no_recipient", "Add who it's to first.");
    if (to.length + cc.length > MAX_EMAIL_RECIPIENTS) throw new ActionError("too_many_recipients", `At most ${MAX_EMAIL_RECIPIENTS} people: Hera sends personal emails, not mailings.`);
    const bad = [...to, ...cc].filter((a) => a.length > 254 || !EMAIL_ADDRESS.test(a));
    if (bad.length) throw new ActionError("bad_address", `Not a valid email address: ${bad.join(", ")}.`);
    const subject = typeof body.subject === "string" ? body.subject.trim() : "";
    const text = typeof body.body === "string" ? body.body : "";
    if (subject.length > 200) throw new ActionError("bad_email", "The subject is too long (200 characters at most).");
    if (!text.trim() || text.length > 20_000) throw new ActionError("bad_email", "Write the email first (up to 20,000 characters).");
    const draftId = typeof body.draft_id === "string" ? body.draft_id : "";
    const written = this.writtenEmails.get(draftId);
    const known = written && written.userId === userId && written.expires > Date.now() ? written : null;
    const invite = known?.invite && body.include_invite !== false ? { fileName: "invite.ics", ics: known.invite.ics } : null;
    const payload = { connectionId: account.id, to: [...new Set(to)], cc: [...new Set(cc)].filter((a) => !to.includes(a)), subject, body: text, invite };
    const summary = `Email to ${payload.to.join(", ")}${subject ? `: ${subject}` : ""}`;
    const p = this.store.propose({ userId, kind: "email.send", payload, summary, tainted: known ? known.tainted : true, ctx: await this.context(userId) });
    return viewOf(p);
  }

  private async carryOutEmail(userId: string, payload: Readonly<Record<string, unknown>>): Promise<ExecutionResult> {
    const client = this.d.oauth?.microsoft;
    if (!client) return { ok: false, detail: "Sending from Outlook isn't set up on this server." };
    const { rows } = await this.d.run(
      `select id, label from action_connections where id = $1 and user_id = $2 and provider = 'outlook' and revoked_at is null`,
      [payload.connectionId, userId]);
    if (!rows[0]) return { ok: false, detail: "That Outlook account is no longer connected." };
    const m = payload as unknown as outlook.OutgoingEmail;
    try {
      await this.withOutlook(rows[0].id, client, (cred) => outlook.sendMail(cred, { to: m.to, cc: m.cc, subject: m.subject, body: m.body, invite: m.invite }, this.d.fetch));
      return { ok: true, detail: `Sent from ${rows[0].label} to ${[...m.to, ...m.cc].join(", ")}.` };
    } catch (e) {
      if (e instanceof ProviderError || e instanceof ActionError) return { ok: false, detail: e.message.endsWith(".") ? e.message : `${e.message}.` };
      throw e;
    }
  }

  /* ---------------- selling on eBay ---------------- */

  private get ebayHosts(): ebay.EbayHosts { return ebay.hosts(Boolean(this.d.oauth?.ebaySandbox)); }

  private ebayApp(): ebay.AppTokens {
    const client = this.d.oauth?.ebay;
    if (!client) throw new ActionError("provider_unavailable", "Selling on eBay isn't set up on this server yet.");
    this.ebayAppTokens ??= new ebay.AppTokens(client, this.d.fetch, this.ebayHosts);
    return this.ebayAppTokens;
  }

  /** A connected eBay account's credential, refreshed and saved if it was about to expire. */
  private async freshEbayCredential(connectionId: string): Promise<ebay.EbayCredential> {
    const client = this.d.oauth?.ebay;
    if (!client) throw new ActionError("provider_unavailable", "Selling on eBay isn't set up on this server yet.");
    const { rows } = await this.d.run(`select token_ct, data_key_id from action_connections where id = $1`, [connectionId]);
    if (!rows[0]) throw new ActionError("not_found", "That eBay account is no longer connected.");
    const before = JSON.parse(decryptToken(Buffer.from(rows[0].token_ct), rows[0].data_key_id)) as ebay.EbayCredential;
    const cred = await ebay.freshCredential(client, before, this.d.fetch, this.ebayHosts);
    if (cred !== before) {
      const keyId = newDataKeyId();
      await this.d.run(`update action_connections set token_ct = $2, data_key_id = $3 where id = $1`,
        [connectionId, encryptToken(JSON.stringify(cred), keyId), keyId]);
    }
    return cred;
  }

  /** What Hera uses while writing a listing: eBay's categories and item details, and the
   *  seller's own shipping, payment and returns presets. */
  marketplaceFor(userId: string): NonNullable<AgentDeps["marketplace"]> {
    return {
      categories: async (query) => ebay.suggestCategories(await this.ebayApp().get(), query, this.d.fetch, this.ebayHosts),
      specifics: async (categoryId) => ebay.itemSpecifics(await this.ebayApp().get(), categoryId, this.d.fetch, this.ebayHosts),
      policies: async (connectionId) => {
        const { rows } = await this.d.run(
          `select id from action_connections where id = $1 and user_id = $2 and provider = 'ebay' and revoked_at is null`, [connectionId, userId]);
        if (!rows[0]) throw new ActionError("not_found", "That isn't one of the person's connected eBay accounts.");
        return ebay.sellerPolicies(await this.freshEbayCredential(connectionId), this.d.fetch, this.ebayHosts);
      },
      newSku: ebay.newSku,
    };
  }

  /** eBay says a person deleted their eBay account: their connection, tokens included, goes. */
  async ebayAccountDeleted(ebayUserId: string): Promise<void> {
    await this.d.run(`delete from action_connections where provider = 'ebay' and target_ref = $1`, [ebayUserId]);
  }

  /** One row per Page and one per linked Instagram account. Connecting again replaces them all,
   *  so Pages the person no longer shares disappear. */
  private async saveMeta(userId: string, pages: meta.MetaPage[]): Promise<void> {
    await this.d.run(`delete from action_connections where user_id = $1 and provider in ('facebook', 'instagram')`, [userId]);
    for (const p of pages) {
      const secret = JSON.stringify({ pageToken: p.token } satisfies meta.MetaCredential);
      await this.insertSocial(userId, "facebook", `Facebook (${p.name})`, secret, p.id);
      if (p.instagram) await this.insertSocial(userId, "instagram", `Instagram (@${p.instagram.username || p.name})`, secret, p.instagram.id);
    }
  }

  /** Deletes the row outright, token included: a disconnected account leaves nothing behind. */
  async disconnect(userId: string, id: string): Promise<void> {
    const { rows } = await this.d.run(`delete from action_connections where id = $1 and user_id = $2 returning id`, [id, userId]);
    if (!rows.length) throw new ActionError("not_found", "No such connection.");
  }

  /* ---------------- the person's world, as the rules see it ---------------- */

  async context(userId: string): Promise<Context> {
    const usage = this.store.usage(userId);
    return {
      connections: (await this.connections(userId)).map((c) => ({
        id: c.id, kind: c.kind as Context["connections"][number]["kind"], label: c.label,
        ...(isPlatform(c.platform) ? { platform: c.platform } : {}),
      })),
      lists: [],
      // Posts that went out, so the duplicate and repeat rules see them.
      recentPosts: this.store.list(userId)
        .filter((p) => p.kind === "social.post" && (p.status === "executed" || p.status === "executing"))
        .map((p) => ({ connectionId: String(p.payload.connectionId), text: String(p.payload.text), at: p.approvedAt ?? p.createdAt })),
      usageToday: usage.usageToday,
      spendCapCents: 0, // spending stays off until there is a setting for it
      spentThisMonthCents: usage.spentThisMonthCents,
    };
  }

  /* ---------------- the assistant ---------------- */

  /**
   * One request to Hera. With a `conversationId` from an earlier answer, it continues that task
   * (an answer to her question, or a follow-up like "make it shorter"); otherwise it starts a
   * new one. Returns the id to send with the next reply, or null if the task can't continue.
   */
  async run(userId: string, request: string, opts: { mode: AgentMode; allowWebSearch?: boolean; photoId?: unknown; schedule?: unknown; conversationId?: unknown; receivedText?: unknown; localTime?: unknown; onText?: (soFar: string) => void }): Promise<AgentResult & { proposals: ProposalView[]; conversationId: string | null }> {
    if (!this.d.client) throw new ActionError("ai_unavailable", "The assistant needs the AI key, which isn't set on this server.");
    let schedule: ScheduleSnapshot | undefined;
    // Schedule needs the calendar; a launch or a conversation uses it when the person allowed access
    // and goes without it otherwise.
    if (opts.mode === "schedule" || ((opts.mode === "launch" || opts.mode === "talk") && opts.schedule != null)) {
      const parsed = ScheduleSnapshot.safeParse(opts.schedule);
      if (!parsed.success) throw new ActionError("bad_schedule", "Your calendar couldn't be read for this request. Check that Hera can see your calendar, then try again.");
      schedule = parsed.data;
    }
    let photoId: string | null = null;
    if (opts.photoId != null) {
      if (typeof opts.photoId !== "string" || !(await this.media.owns(this.siteIdFor(userId), opts.photoId))) {
        throw new ActionError("bad_media", "That photo is no longer available. Add it again.");
      }
      photoId = opts.photoId;
    }
    const ctx = await this.context(userId);
    const priorId = typeof opts.conversationId === "string" && /^[0-9a-f-]{36}$/i.test(opts.conversationId) ? opts.conversationId : null;
    const resume = priorId ? await this.memory.conversation(userId, priorId, opts.mode) : null;
    const memories = (await this.memory.memories(userId)).map((m) => m.text);
    const out = await runAgent({
      mode: opts.mode, client: this.d.client, store: this.store, userId, context: () => ctx,
      allowWebSearch: opts.allowWebSearch, sleep: this.d.sleep, photoId, schedule, memories,
      marketplace: this.d.oauth?.ebay ? this.marketplaceFor(userId) : undefined,
      outlook: await this.outlookFor(userId),
      receivedText: typeof opts.receivedText === "string" && opts.receivedText.trim() ? opts.receivedText.trim().slice(0, 4000) : null,
      localTime: readLocalTime(opts.localTime),
      remember: async (fact) => (await this.memory.remember(userId, fact)).message,
      // Only Talk speaks its reply as it's written; every other mode answers all at once.
      onText: opts.mode === "talk" ? opts.onText : undefined,
    }, request, resume);
    // A conversation that expired or was never this person's starts fresh under a new id.
    const conversationId = await this.memory.saveConversation(userId, resume ? priorId : null, opts.mode, out.state);
    this.rememberEmails(userId, out.emailDrafts);
    // Someone in crisis always gets a way to reach help, even if the model left it out. Only
    // their own words count, never a text they shared.
    const text = withCrisisResources(out.text, request);
    return { ...out, text, proposals: out.proposalIds.map((id) => viewOf(this.store.get(id, userId))), conversationId };
  }

  /* ---------------- approvals ---------------- */

  list(userId: string): ProposalView[] {
    return this.store.list(userId).sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime()).map(viewOf);
  }

  approve(userId: string, id: string, body: { payloadHash: unknown; attestations?: unknown; acknowledgeTaint?: unknown; typedAmount?: unknown }) {
    const p = this.store.get(id, userId);
    if (!EXECUTABLE.has(p.kind)) {
      throw new ActionError("not_connected", "This can't be carried out yet: the app has no connection for it. It stays saved as a draft.");
    }
    return this.store.approve({
      id, userId,
      payloadHash: String(body.payloadHash ?? ""),
      attestations: Array.isArray(body.attestations) ? body.attestations.filter((a): a is string => typeof a === "string") : [],
      acknowledgeTaint: body.acknowledgeTaint === true,
      typedAmount: typeof body.typedAmount === "string" ? body.typedAmount : undefined,
    });
  }

  reject(userId: string, id: string): void {
    this.store.reject(id, userId);
  }

  async execute(userId: string, id: string, token: unknown): Promise<ProposalView> {
    const ctx = await this.context(userId);
    const p = await this.store.execute({
      id, userId, token: String(token ?? ""), ctx,
      executor: (kind, payload) => this.carryOut(userId, kind, payload),
    });
    return viewOf(p);
  }

  /** An approved post with a time: held until then (see ActionStore.schedule). */
  async schedulePost(userId: string, id: string, token: unknown): Promise<ProposalView> {
    const ctx = await this.context(userId);
    return viewOf(this.store.schedule({ id, userId, token: String(token ?? ""), ctx }));
  }

  /**
   * Deletes what has passed its retention even for people who haven't been back: photos older
   * than a week, conversations a week after their last message, and proposals a week after they
   * last changed (except posts still waiting for their time). Called from the scheduler; each
   * part fails on its own.
   */
  async cleanUp(): Promise<void> {
    await this.media.sweep().catch((e) => console.error("[cleanup] photos", e instanceof Error ? e.message : e));
    await this.memory.sweepExpired().catch((e) => console.error("[cleanup] conversations", e instanceof Error ? e.message : e));
    await this.d.run(`delete from agent_proposals where updated_at < now() - interval '7 days' and record->>'status' <> 'scheduled'`, [])
      .catch((e) => { if ((e as { code?: string })?.code !== "42P01") console.error("[cleanup] proposals", e instanceof Error ? e.message : e); });
  }

  /** Posts everything whose time has come. Called every minute; one failure doesn't stop the rest. */
  async runDue(): Promise<number> {
    let done = 0;
    for (const { id, userId } of this.store.due()) {
      try {
        const ctx = await this.context(userId);
        const out = await this.store.runScheduled({ id, userId, ctx, executor: (kind, payload) => this.carryOut(userId, kind, payload) });
        if (out) done++;
      } catch (e) {
        console.error("[schedule] couldn't run a scheduled post", e instanceof Error ? e.message : e);
      }
    }
    return done;
  }

  private async carryOut(userId: string, kind: ActionKind, payload: Readonly<Record<string, unknown>>): Promise<ExecutionResult> {
    if (kind === "social.post") return this.carryOutPost(userId, payload);
    if (kind === "marketplace.listing") return this.carryOutListing(userId, payload);
    if (kind === "email.send") return this.carryOutEmail(userId, payload);
    return { ok: false, detail: "No connection can carry this out yet." };
  }

  private async carryOutListing(userId: string, payload: Readonly<Record<string, unknown>>): Promise<ExecutionResult> {
    const { rows } = await this.d.run(
      `select id from action_connections where id = $1 and user_id = $2 and provider = 'ebay' and revoked_at is null`,
      [payload.connectionId, userId]);
    if (!rows[0]) return { ok: false, detail: "That eBay account is no longer connected." };
    const owner = this.siteIdFor(userId);
    const mediaRefs = (payload.mediaRefs as string[]) ?? [];
    const imageUrls: string[] = [];
    for (const id of mediaRefs) {
      // eBay copies the photo from this address when the listing goes live.
      if (!(await this.media.owns(owner, id))) return { ok: false, detail: "A photo for this listing is no longer available. Ask Hera for the listing again with the photo." };
      const url = this.photoUrl(id);
      if (!url) return { ok: false, detail: "Listing photos isn't set up on this server yet." };
      imageUrls.push(url);
    }
    const p = payload as unknown as Omit<ebay.Listing, "imageUrls"> & { mediaRefs: string[] };
    try {
      const cred = await this.freshEbayCredential(rows[0].id);
      const out = await ebay.publishListing(cred, {
        sku: p.sku, title: p.title, description: p.description, categoryId: p.categoryId, condition: p.condition,
        conditionNote: p.conditionNote, price: p.price, quantity: p.quantity, aspects: p.aspects, imageUrls,
        postalCode: p.postalCode, policies: p.policies,
      }, this.d.fetch, this.ebayHosts);
      return { ok: true, ref: out.url, detail: `Listed on eBay at ${out.url}` };
    } catch (e) {
      if (e instanceof ProviderError && e.kind === "unauthorized") {
        await this.d.run(`update action_connections set revoked_at = now() where id = $1`, [rows[0].id]);
        return { ok: false, detail: "eBay no longer accepts this connection. Reconnect eBay in Accounts." };
      }
      if (e instanceof ProviderError) return { ok: false, detail: e.message };
      if (e instanceof ActionError) return { ok: false, detail: e.message };
      throw e;
    }
  }

  private async carryOutPost(userId: string, payload: Readonly<Record<string, unknown>>): Promise<ExecutionResult> {
    const { rows } = await this.d.run(
      `select id, provider, token_ct, data_key_id, target_ref from action_connections
        where id = $1 and user_id = $2 and kind = 'social' and revoked_at is null`,
      [payload.connectionId, userId]);
    const c = rows[0];
    if (!c) return { ok: false, detail: "That social account is no longer connected." };

    const secret = decryptToken(Buffer.from(c.token_ct), c.data_key_id);
    const text = String(payload.text);
    const link = (payload.link as string | null) ?? null;
    const mediaRefs = (payload.mediaRefs as string[] | undefined) ?? [];
    const owner = this.siteIdFor(userId);
    for (const id of mediaRefs) {
      if (!(await this.media.owns(owner, id))) return { ok: false, detail: "The photo for this post is no longer available. Ask Hera for the post again with the photo." };
    }
    const imageUrl = mediaRefs[0] ? this.photoUrl(mediaRefs[0]) : null;
    if (mediaRefs.length && !imageUrl) return { ok: false, detail: "Posting photos isn't set up on this server yet." };

    try {
      let url: string;
      switch (c.provider) {
        case "bluesky":
          url = (await publishPost(JSON.parse(secret) as BlueskyCredential, { text, link }, { fetch: this.d.fetch })).url;
          break;
        case "x": {
          const client = this.d.oauth?.x;
          if (!client) return { ok: false, detail: "Posting to X isn't set up on this server." };
          const cred = await this.freshXCredential(c.id, client);
          url = (await x.publishPost(cred, { text, link }, this.d.fetch)).url;
          break;
        }
        case "facebook":
          url = (await meta.publishFacebook(JSON.parse(secret) as meta.MetaCredential, c.target_ref, { text, link, imageUrl }, this.d.fetch)).url;
          break;
        case "instagram":
          if (!imageUrl) return { ok: false, detail: "Instagram posts need a photo." };
          url = (await meta.publishInstagram(JSON.parse(secret) as meta.MetaCredential, c.target_ref, { caption: text, imageUrl }, { fetch: this.d.fetch, sleep: this.d.sleep })).url;
          break;
        default:
          return { ok: false, detail: "Posting to this platform isn't supported yet." };
      }
      return { ok: true, ref: url, detail: `Posted at ${url}` };
    } catch (e) {
      const name = PROVIDER_NAMES[c.provider] ?? c.provider;
      if (e instanceof ProviderError && e.kind === "unauthorized") {
        await this.d.run(`update action_connections set revoked_at = now() where id = $1`, [c.id]);
        return { ok: false, detail: c.provider === "bluesky"
          ? "Bluesky no longer accepts this app password. Reconnect the account in the app."
          : `${name} no longer accepts this connection. Reconnect it in the app.` };
      }
      if (e instanceof ProviderError) return { ok: false, detail: e.message };
      throw e;
    }
  }
}
