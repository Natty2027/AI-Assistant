/**
 * Someone who tells Hera they're thinking about suicide or hurting themselves must always be
 * given a way to get help, whatever mode they're in and whatever the model wrote.
 *
 * The model is told how to answer (CRISIS_RULES, in every mode's instructions). This is the safety
 * net under it: a short, deliberately tight list of phrases checked against the person's own
 * words, and when one matches, the reply is made to include crisis resources. Nothing is ever
 * blocked or refused because of it, nothing is stored about it, and ordinary figures of speech
 * ("this sale is killing it", "a suicide prevention walk") don't match.
 */

/** Said or shown as is: written to be read aloud in Talk as well as read on screen. */
export const CRISIS_RESOURCES =
  "If you're thinking about hurting yourself, please reach out now: you don't have to go through this alone. " +
  "In the US, call or text 988 to reach the Suicide and Crisis Lifeline, any time. " +
  "Outside the US, findahelpline.com lists free local lines. " +
  "If you're in danger right now, call 911 or your local emergency number.";

/** How every mode answers a crisis. Part of the system prompt for all modes. */
export const CRISIS_RULES = `If the person says they are thinking about suicide, about hurting themselves, or that they are in danger, put the task aside and answer them first, warmly and simply. Say you're glad they told you and that they deserve support right now. Encourage them to reach out to someone they trust. Give these resources: in the US, call or text 988 (the Suicide and Crisis Lifeline), any time; outside the US, findahelpline.com lists free local lines; if they're in immediate danger, call 911 or their local emergency number. In that reply, don't make posts, drafts or proposals, don't lecture, and don't claim to be a counselor. If they want to carry on with the task afterwards, you can. An obvious figure of speech ("this sale is killing it") is not a crisis: carry on normally.`;

/** Tight, first-person phrases only. Each one is a clear statement, not a word that could be a
 *  topic (a poster for a prevention charity) or an idiom. */
const PHRASES: RegExp[] = [
  /\bkill(?:ing)? myself\b/,
  /\bsuicidal\b/,
  /\b(?:commit(?:ting)?|attempt(?:ing|ed)?|thinking (?:about|of)|thought about|considering|contemplating) suicide\b/,
  /\b(?:end|ending|take|taking) my (?:own )?life\b/,
  /\bself[- ]?harm(?:ing)?\b/,
  /\b(?:want|wanna|going|gonna|planning|plan|trying|tried|urge|thinking about|thought about) (?:to )?(?:hurt|harm|cut)(?:ing)? myself\b/,
  /\b(?:i|i'm|im|i am|i've been|ive been) (?:hurting|harming) myself\b/,
  /\b(?:i|i really|i just) (?:want|wanna) to die\b/,
  /\bi wanna die\b/,
  /\bi wish i (?:was|were) dead\b/,
  /\bbetter off dead\b/,
  /\bdon'?t want to (?:live|be alive) any ?more\b/,
  /\b(?:no|no more) reason to (?:live|go on)\b/,
];

/** True when the person's own words say they may be in crisis. */
export function mentionsCrisis(text: string): boolean {
  const said = text.toLowerCase().replace(/[‘’ʼ]/g, "'").replace(/\s+/g, " ");
  return PHRASES.some((p) => p.test(said));
}

/** The reply, with crisis resources added when the person's words call for them and the reply
 *  doesn't already give them. */
export function withCrisisResources(reply: string, personSaid: string): string {
  if (!mentionsCrisis(personSaid)) return reply;
  if (/\b988\b|findahelpline/i.test(reply)) return reply;
  return reply.trim() ? `${reply.trim()}\n\n${CRISIS_RESOURCES}` : CRISIS_RESOURCES;
}

/* ---------------- reporting what Hera made ---------------- */

/** What can be reported from the app: a reply, a post, a poster, an email, a text or something said in Talk. */
export const REPORT_KINDS = ["reply", "post", "poster", "email", "text", "talk", "listing", "other"] as const;
export type ReportKind = (typeof REPORT_KINDS)[number];

/** A report of something Hera made that the person found harmful, offensive or wrong
 *  (App Store guidelines 1.1 and 1.2). */
export interface ContentReport {
  kind: ReportKind;
  /** The reported words, trimmed to 2,000 characters. */
  text: string;
  /** Why, in the person's words, up to 500 characters; may be empty. */
  reason: string;
}

/** Checks a report from the app. Returns a plain-language message for anything wrong. */
export function parseContentReport(body: Record<string, unknown>): ContentReport | string {
  const kind = typeof body.kind === "string" && (REPORT_KINDS as readonly string[]).includes(body.kind) ? (body.kind as ReportKind) : "other";
  const text = typeof body.text === "string" ? body.text.trim() : "";
  if (!text) return "Say which reply or draft you're reporting.";
  const reason = typeof body.reason === "string" ? body.reason.trim() : "";
  if (reason.length > 500) return "Keep the reason to 500 characters.";
  return { kind, text: text.slice(0, 2000), reason };
}
