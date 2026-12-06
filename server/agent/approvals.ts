/**
 * The only path from "the assistant suggested it" to "it happened".
 *
 *   propose  ->  the user reviews the exact content  ->  approve  ->  execute (once)
 *
 * The guarantees, each enforced here rather than trusted to the model or the UI:
 *   - An approval is bound to a hash of the exact payload the user saw. If anything changes
 *     after approval, execution is refused.
 *   - An approval is a single-use secret token, held by the user's client, that expires. The
 *     model never sees it and has no tool that could use it.
 *   - Facts only the user can vouch for (these reviews are real, I can back up this claim) must
 *     be attested one by one; a generic "OK" does not cover them.
 *   - Spending needs the amount typed back.
 *   - A proposal shaped by outside content (a web page, a document) is flagged, and approving
 *     it requires acknowledging that.
 *   - Every rule is evaluated again at the moment of execution, because limits and spend may
 *     have changed since the proposal was made.
 *   - Everything is written to an append-only audit log.
 */
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import {
  ACTIONS, attestationsNeeded, evaluate, isActionKind, isBlocked,
  type ActionKind, type Check, type Context,
} from "./policy.ts";

export type Status = "pending" | "blocked" | "approved" | "scheduled" | "executing" | "executed" | "failed" | "rejected" | "expired";

export interface Proposal {
  id: string;
  userId: string;
  kind: ActionKind;
  payload: Readonly<Record<string, unknown>>;
  payloadHash: string;
  summary: string;
  checks: Check[];
  /** Shaped by content the user did not write (a web page, a document). */
  tainted: boolean;
  status: Status;
  createdAt: Date;
  expiresAt: Date;
  approvedAt?: Date;
  approvalExpiresAt?: Date;
  /** Approved to go out at this time (a scheduled post). */
  scheduledFor?: Date;
  result?: { ok: boolean; ref?: string; detail: string };
}

export interface ExecutionResult { ok: boolean; ref?: string; detail: string }
export type Executor = (kind: ActionKind, payload: Readonly<Record<string, unknown>>) => Promise<ExecutionResult>;

export class ActionError extends Error {
  constructor(readonly code: string, message: string) { super(message); }
}

export interface AuditEntry {
  at: Date; userId: string; proposalId: string; kind: ActionKind;
  event: "proposed" | "blocked" | "approved" | "rejected" | "executed" | "failed" | "refused";
  payloadHash: string; detail: string;
}

const PROPOSAL_TTL_MS = 24 * 3_600_000;
const APPROVAL_TTL_MS = 15 * 60_000;

/** Stable JSON: object keys sorted at every level, so equal payloads always hash equally. */
export function canonical(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonical).join(",")}]`;
  if (value && typeof value === "object") {
    return `{${Object.keys(value as object).sort().map((k) => `${JSON.stringify(k)}:${canonical((value as any)[k])}`).join(",")}}`;
  }
  return JSON.stringify(value ?? null);
}
export const hashPayload = (p: unknown) => createHash("sha256").update(canonical(p)).digest("hex");
const sha = (s: string) => createHash("sha256").update(s).digest();

function deepFreeze<T>(o: T): T {
  if (o && typeof o === "object") { Object.values(o as object).forEach(deepFreeze); Object.freeze(o); }
  return o;
}

export function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`;
}

/**
 * Where proposals are kept between restarts: every change is written through (in order, per
 * proposal) and everything is read back when the server starts. The store itself stays the one
 * owner of state, so the status transitions below remain atomic (no await between the check and
 * the write). One server instance only: two would each have their own copy in memory.
 */
export interface ProposalSink {
  save(p: Proposal, tokenHash: Buffer | null): Promise<void>;
  remove(userId: string): Promise<void>;
  /** Marks a scheduled proposal as being carried out, if it still is scheduled. False when
   *  another server already took it (during a deploy two run for a while). */
  claim?(id: string): Promise<boolean>;
  /** One proposal as saved, to catch up after another server changed it. */
  loadOne?(id: string): Promise<SavedProposal | null>;
}

/** A saved proposal as the sink stores it (dates as ISO strings). */
export interface SavedProposal { proposal: Record<string, any>; tokenHash: Buffer | null }

/**
 * Proposals and approvals. In memory for speed and atomicity, written through to a sink (the
 * database) so a restart or a deploy doesn't lose what's waiting for the person's approval.
 */
export class ActionStore {
  private proposals = new Map<string, Proposal>();
  private tokens = new Map<string, Buffer>(); // proposal id -> sha256(token)
  private log: AuditEntry[] = [];
  private writes = new Map<string, Promise<void>>();

  constructor(private readonly clock: () => Date = () => new Date(), private readonly sink: ProposalSink | null = null) {}

  /** Writes this proposal's current state, after any earlier write for it. Never throws: a failed
   *  write is logged, and the proposal still works until the next restart. */
  private changed(p: Proposal): void {
    if (!this.sink) return;
    const snapshot = { ...p, payload: p.payload, checks: [...p.checks] };
    const token = this.tokens.get(p.id) ?? null;
    const next = (this.writes.get(p.id) ?? Promise.resolve())
      .then(() => this.sink!.save(snapshot, token))
      .catch((e) => console.error("[approvals] couldn't save a proposal", e instanceof Error ? e.message : e));
    this.writes.set(p.id, next);
    void next.then(() => { if (this.writes.get(p.id) === next) this.writes.delete(p.id); });
  }

  /** Waits for every pending write (shutdown, tests). */
  async flush(): Promise<void> {
    await Promise.all([...this.writes.values()]);
  }

  /**
   * Puts saved proposals back after a restart. One that was being carried out when the server
   * stopped is marked failed rather than run again: it may have partly happened. A kind Hera no
   * longer has (website publishing, from before it was removed) is skipped: nothing could show or
   * carry it out, and loading it would break every list that looks its kind up.
   */
  restore(saved: SavedProposal[]): void {
    for (const { proposal: raw, tokenHash } of saved) {
      if (!isActionKind(raw.kind)) continue;
      const date = (v: unknown) => (v ? new Date(String(v)) : undefined);
      const p = {
        ...raw,
        payload: deepFreeze(structuredClone(raw.payload)),
        createdAt: date(raw.createdAt)!, expiresAt: date(raw.expiresAt)!,
        approvedAt: date(raw.approvedAt), approvalExpiresAt: date(raw.approvalExpiresAt), scheduledFor: date(raw.scheduledFor),
      } as Proposal;
      if (p.status === "executing") {
        p.status = "failed";
        p.result = { ok: false, detail: "Hera was restarted while this was being carried out, so it may or may not have gone through. Check the account, and ask Hera again if it isn't there." };
        this.changed(p);
      }
      this.proposals.set(p.id, p);
      if (tokenHash && p.status === "approved") this.tokens.set(p.id, tokenHash);
    }
  }

  private audit(p: Proposal, event: AuditEntry["event"], detail: string): void {
    this.log.push(Object.freeze({ at: this.clock(), userId: p.userId, proposalId: p.id, kind: p.kind, event, payloadHash: p.payloadHash, detail }));
  }

  auditLog(userId: string): readonly AuditEntry[] {
    return this.log.filter((e) => e.userId === userId);
  }

  propose(args: { userId: string; kind: unknown; payload: unknown; summary: string; tainted: boolean; ctx: Context }): Proposal {
    if (!isActionKind(args.kind)) throw new ActionError("unknown_action", "That is not an action this app can take.");
    const payload = deepFreeze(structuredClone(args.payload)) as Record<string, unknown>;
    const now = this.clock();
    const checks = evaluate(args.kind, payload, args.ctx, now);
    const p: Proposal = {
      id: randomBytes(12).toString("hex"),
      userId: args.userId,
      kind: args.kind,
      payload,
      payloadHash: hashPayload(payload),
      summary: args.summary.slice(0, 300),
      checks,
      tainted: args.tainted,
      status: isBlocked(checks) ? "blocked" : "pending",
      createdAt: now,
      expiresAt: new Date(now.getTime() + PROPOSAL_TTL_MS),
    };
    this.proposals.set(p.id, p);
    this.audit(p, p.status === "blocked" ? "blocked" : "proposed", checks.map((c) => c.id).join(",") || "no issues");
    this.changed(p);
    return p;
  }

  get(id: string, userId: string): Proposal {
    const p = this.proposals.get(id);
    // Someone else's proposal looks exactly like a missing one.
    if (!p || p.userId !== userId) throw new ActionError("not_found", "No such proposal.");
    if ((p.status === "pending" || p.status === "approved") && this.clock() > p.expiresAt) {
      p.status = "expired";
      this.changed(p);
    }
    return p;
  }

  list(userId: string): Proposal[] {
    return [...this.proposals.values()].filter((p) => p.userId === userId).map((p) => this.get(p.id, userId));
  }

  /** Account deletion: drops the person's proposals (their content) and any live approval tokens.
   *  The audit trail is kept, like audit_log in the database: it holds ids and hashes, no content. */
  forget(userId: string): void {
    for (const [id, p] of this.proposals) {
      if (p.userId !== userId) continue;
      this.proposals.delete(id);
      this.tokens.delete(id);
    }
    if (this.sink) void this.sink.remove(userId).catch((e) => console.error("[approvals] couldn't delete proposals", e instanceof Error ? e.message : e));
  }

  /** Returns a single-use token. Only the user's client holds it; it is never logged. */
  approve(args: {
    id: string; userId: string; payloadHash: string;
    attestations?: string[]; acknowledgeTaint?: boolean; typedAmount?: string;
  }): { token: string; expiresAt: Date } {
    const p = this.get(args.id, args.userId);
    if (p.status !== "pending") throw new ActionError("not_pending", `This proposal is ${p.status}.`);
    if (args.payloadHash !== p.payloadHash) {
      throw new ActionError("hash_mismatch", "What you approved is not what was proposed. Review it again.");
    }
    const missing = attestationsNeeded(p.checks).filter((a) => !(args.attestations ?? []).includes(a));
    if (missing.length) throw new ActionError("attestation_required", `Please confirm: ${missing.join(", ")}.`);
    if (p.tainted && args.acknowledgeTaint !== true) {
      throw new ActionError("taint_ack_required", "This was shaped by outside content. Confirm you have read exactly what it will do.");
    }
    if (ACTIONS[p.kind].tier === "spend") {
      const cents = (p.payload.budgetCents ?? p.payload.priceCents) as number;
      if (args.typedAmount?.trim() !== formatCents(cents)) {
        throw new ActionError("amount_required", `Type ${formatCents(cents)} to confirm the amount.`);
      }
    }
    const token = randomBytes(32).toString("base64url");
    const now = this.clock();
    p.status = "approved";
    p.approvedAt = now;
    p.approvalExpiresAt = new Date(now.getTime() + APPROVAL_TTL_MS);
    this.tokens.set(p.id, sha(token));
    this.audit(p, "approved", (args.attestations ?? []).join(",") || "approved");
    this.changed(p);
    return { token, expiresAt: p.approvalExpiresAt };
  }

  reject(id: string, userId: string): void {
    const p = this.get(id, userId);
    // A scheduled post can be cancelled any time before it goes out.
    if (p.status !== "pending" && p.status !== "approved" && p.status !== "scheduled") throw new ActionError("not_pending", `This proposal is ${p.status}.`);
    p.status = "rejected";
    this.tokens.delete(p.id);
    this.audit(p, "rejected", "rejected by user");
    this.changed(p);
  }

  /** Everything that must hold before an approved proposal may go ahead: the right token, still
   *  valid, the payload unchanged, and every rule passing now. Throws (and logs) otherwise. */
  private checkApproved(p: Proposal, token: string, ctx: Context): void {
    const refuse = (code: string, msg: string): never => {
      this.audit(p, "refused", code);
      this.changed(p);
      throw new ActionError(code, msg);
    };
    if (p.status !== "approved") refuse("not_approved", `This proposal is ${p.status}.`);
    const stored = this.tokens.get(p.id);
    const given = sha(String(token ?? ""));
    if (!stored || !timingSafeEqual(stored, given)) refuse("bad_token", "That approval is not valid.");
    if (this.clock() > (p.approvalExpiresAt as Date)) {
      p.status = "expired";
      this.tokens.delete(p.id);
      refuse("approval_expired", "The approval expired. Review and approve it again.");
    }
    // The payload is frozen, but verify anyway: the hash is the contract with the user.
    if (hashPayload(p.payload) !== p.payloadHash) refuse("hash_mismatch", "The action changed after approval.");
    this.recheck(p, ctx, refuse);
  }

  /** Every rule again, as of now. */
  private recheck(p: Proposal, ctx: Context, refuse: (code: string, msg: string) => never, atExecution = false): void {
    const fresh = evaluate(p.kind, p.payload, ctx, this.clock(), { atExecution });
    if (isBlocked(fresh)) {
      p.status = "blocked";
      p.checks = fresh;
      this.tokens.delete(p.id);
      refuse("blocked_at_execution", fresh.filter((c) => c.level === "block").map((c) => c.message).join(" "));
    }
  }

  /** Carries it out (claimed first: a second call, even with the same token, now fails). */
  private async carryOut(p: Proposal, executor: Executor): Promise<Proposal> {
    p.status = "executing";
    this.tokens.delete(p.id);
    this.changed(p);
    let result: ExecutionResult;
    try {
      result = await executor(p.kind, p.payload);
    } catch {
      // Error details from a provider can echo request data; keep them out of the log.
      result = { ok: false, detail: "The service could not complete this." };
    }
    p.result = result;
    // A failure is not retried automatically: it may have partly happened. Propose it again.
    p.status = result.ok ? "executed" : "failed";
    this.audit(p, result.ok ? "executed" : "failed", result.detail.slice(0, 200));
    this.changed(p);
    return p;
  }

  /** Runs the action exactly once, after re-checking everything against the current state. */
  async execute(args: { id: string; userId: string; token: string; ctx: Context; executor: Executor }): Promise<Proposal> {
    const p = this.get(args.id, args.userId);
    if (p.payload.postAt) {
      this.audit(p, "refused", "scheduled");
      throw new ActionError("scheduled", "This post has a time to go out; schedule it rather than posting it now.");
    }
    this.checkApproved(p, args.token, args.ctx);
    return this.carryOut(p, args.executor);
  }

  /**
   * An approved post with a time: checked now exactly as if it were going out, then held until
   * its time. The approval token is used up here; the post goes out on the server's clock.
   */
  schedule(args: { id: string; userId: string; token: string; ctx: Context }): Proposal {
    const p = this.get(args.id, args.userId);
    const at = typeof p.payload.postAt === "string" ? new Date(p.payload.postAt) : null;
    if (!at || Number.isNaN(at.getTime())) throw new ActionError("not_scheduled", "This doesn't have a time to go out.");
    this.checkApproved(p, args.token, args.ctx);
    p.status = "scheduled";
    p.scheduledFor = at;
    this.tokens.delete(p.id);
    this.audit(p, "approved", `scheduled for ${at.toISOString()}`);
    this.changed(p);
    return p;
  }

  /** Scheduled proposals whose time has come, as [id, userId]. */
  due(): Array<{ id: string; userId: string }> {
    const now = this.clock();
    return [...this.proposals.values()]
      .filter((p) => p.status === "scheduled" && p.scheduledFor && p.scheduledFor <= now)
      .map((p) => ({ id: p.id, userId: p.userId }));
  }

  /** Carries out one due scheduled proposal, once, after checking every rule again. */
  async runScheduled(args: { id: string; userId: string; ctx: Context; executor: Executor }): Promise<Proposal | null> {
    const p = this.get(args.id, args.userId);
    if (p.status !== "scheduled") return null;
    // Only one server may take it: the database says who.
    if (this.sink?.claim && !(await this.sink.claim(p.id))) {
      const saved = await this.sink.loadOne?.(p.id);
      if (saved) this.restore([saved]);
      return null;
    }
    try {
      this.recheck(p, args.ctx, (code, msg) => {
        this.audit(p, "refused", code);
        p.result = { ok: false, detail: `Not posted: ${msg}` };
        this.changed(p);
        throw new ActionError(code, msg);
      }, true);
    } catch {
      return p;
    }
    return this.carryOut(p, args.executor);
  }

  /** What has actually gone out today and this month, from this store's own records, so the
   *  limits cannot be fed a flattering number by a caller. */
  usage(userId: string): { usageToday: Record<string, number>; spentThisMonthCents: number } {
    const now = this.clock();
    const day = now.toISOString().slice(0, 10);
    const month = now.toISOString().slice(0, 7);
    const usageToday: Record<string, number> = {};
    let spentThisMonthCents = 0;
    for (const p of this.proposals.values()) {
      if (p.userId !== userId || (p.status !== "executed" && p.status !== "executing")) continue;
      const when = (p.approvedAt ?? p.createdAt).toISOString();
      if (when.slice(0, 10) === day) {
        const key = `${p.kind}:${p.payload.connectionId as string}`;
        usageToday[key] = (usageToday[key] ?? 0) + 1;
      }
      if (ACTIONS[p.kind].tier === "spend" && when.slice(0, 7) === month) {
        spentThisMonthCents += (p.payload.budgetCents ?? p.payload.priceCents) as number;
      }
    }
    return { usageToday, spentThisMonthCents };
  }
}

/** The database sink: one row per proposal, its whole record as JSON. Server-only table. */
export function sqlProposalSink(run: (sql: string, params: unknown[]) => Promise<{ rows: any[] }>): ProposalSink & { load(): Promise<SavedProposal[]> } {
  const row = (r: any): SavedProposal => ({ proposal: typeof r.record === "string" ? JSON.parse(r.record) : r.record, tokenHash: r.token_hash ? Buffer.from(r.token_hash) : null });
  return {
    async claim(id) {
      const { rows } = await run(
        `update agent_proposals set record = jsonb_set(record, '{status}', '"executing"'), updated_at = now()
          where id = $1 and record->>'status' = 'scheduled' returning id`, [id]);
      return rows.length === 1;
    },
    async loadOne(id) {
      const { rows } = await run(`select record, token_hash from agent_proposals where id = $1`, [id]);
      return rows[0] ? row(rows[0]) : null;
    },
    async save(p, tokenHash) {
      await run(
        `insert into agent_proposals (id, user_id, record, token_hash, updated_at) values ($1, $2, $3, $4, now())
         on conflict (id) do update set record = excluded.record, token_hash = excluded.token_hash, updated_at = now()`,
        [p.id, p.userId, JSON.stringify(p), tokenHash]);
    },
    async remove(userId) {
      await run(`delete from agent_proposals where user_id = $1`, [userId]);
    },
    async load() {
      // A week is long past every proposal's own expiry; older ones are only history. A post
      // approved for later (up to 90 days ahead) is kept until it has gone out.
      await run(`delete from agent_proposals where updated_at < now() - interval '7 days' and record->>'status' <> 'scheduled'`, []);
      const { rows } = await run(`select record, token_hash from agent_proposals`, []);
      return rows.map((r) => ({ proposal: typeof r.record === "string" ? JSON.parse(r.record) : r.record, tokenHash: r.token_hash ? Buffer.from(r.token_hash) : null }));
    },
  };
}
