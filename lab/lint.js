// Port of ReviewLint.swift + CardDeck.build (0057).
//
// Post-generation checks, deterministic and cheap. In the app a failed review
// is a failed generation; in the bench a failed check is a badge, because the
// point of looking at a bad card is seeing HOW it is bad.

import { allowedNumeralsFor, ARCHETYPES } from "./composer.js";
import { allNumerals } from "./digest.js";
import { allText } from "./openrouter.js";

/** Coach-voice tells. The review describes; it never advises, praises, or scolds. */
export const BANNED_PHRASES = [
  "try to", "consider ", "you should", "great job", "well done",
  "keep it up", "progress", "goal", "improve",
];

/**
 * Shame vocabulary (0045): the line between "in on the joke" and "judged by an
 * app". A card that mildly roasts is shareable; one that shames is not.
 */
export const SHAME_VOCABULARY = [
  "addict", "wasted", "doomscroll", "guilty", "shame", "pathetic",
  "lazy", "failure",
];

export const EM_DASH = "—";
export const MAX_WORDS = 230;
export const TITLE_MAX_WORDS = 8;      // prompt: six words or fewer
export const CAPTION_MAX_WORDS = 40;   // prompt: thirty words or fewer
export const ESSAY_MAX_WORDS = 140;    // prompt: 90 to 120, one screen

const words = (s) => String(s ?? "").split(/\s+/).filter(Boolean);
const numeralsIn = (s) => String(s ?? "").match(/\d+/g) ?? [];

export function check(review, digest) {
  const text = allText(review);
  const lowered = text.toLowerCase();
  const allowed = allNumerals(digest);
  return {
    emDash: text.includes(EM_DASH),
    bannedPhrase: BANNED_PHRASES.find((p) => lowered.includes(p)) ?? null,
    overLong: words(text).length > MAX_WORDS,
    strayNumbers: numeralsIn(text).filter((n) => !allowed.has(n)),
    overLongSlots: [],
    shameWord: null,
  };
}

/**
 * The deck lint: the base check over the prose fields, plus per-slot word caps,
 * per-card numeral scoping from the manifest, and the shame ban across
 * everything user-visible.
 */
export function checkDeck(review, digest, manifest) {
  const verdict = check(review, digest);
  let everything = allText(review);

  // Every numeral the manifest itself vouches for — numbers the composer
  // derived, legitimate fact the digest set alone doesn't carry.
  const quoteAllowed = new Set(allNumerals(digest));
  for (const entry of manifest) {
    for (const n of allowedNumeralsFor(entry, digest)) quoteAllowed.add(n);
  }
  verdict.strayNumbers = numeralsIn(allText(review))
    .filter((n) => !quoteAllowed.has(n));

  for (const entry of manifest) {
    const slot = (review.cards ?? []).find((c) => c.kind === entry.kind);
    if (!slot) continue;   // a missing slot is the deck builder's problem
    const slotText = `${slot.title} ${slot.caption}`;
    everything += ` ${slotText}`;

    verdict.emDash = verdict.emDash || slotText.includes(EM_DASH);
    const lowered = slotText.toLowerCase();
    verdict.bannedPhrase = verdict.bannedPhrase
      ?? BANNED_PHRASES.find((p) => lowered.includes(p)) ?? null;

    if (words(slot.title).length > TITLE_MAX_WORDS) {
      verdict.overLongSlots.push(`${entry.kind} title`);
    }
    const captionCap = entry.kind === "essay" ? ESSAY_MAX_WORDS : CAPTION_MAX_WORDS;
    if (words(slot.caption).length > captionCap) {
      verdict.overLongSlots.push(entry.kind);
    }

    const allowed = entry.kind === "topApp" || entry.kind === "clock"
      ? allowedNumeralsFor(entry, digest)
      : quoteAllowed;
    verdict.strayNumbers.push(
      ...numeralsIn(slotText).filter((n) => !allowed.has(n)));
  }

  const loweredAll = everything.toLowerCase();
  verdict.shameWord = SHAME_VOCABULARY.find((w) => loweredAll.includes(w)) ?? null;
  return verdict;
}

export function passed(verdict) {
  return !verdict.emDash && !verdict.bannedPhrase && !verdict.overLong
    && verdict.strayNumbers.length === 0 && verdict.overLongSlots.length === 0
    && !verdict.shameWord;
}

/** Human-readable badge labels for a verdict. */
export function lintBadges(verdict) {
  const badges = [];
  if (verdict.emDash) badges.push("em dash");
  if (verdict.bannedPhrase) badges.push(`coach phrase "${verdict.bannedPhrase.trim()}"`);
  if (verdict.overLong) badges.push("over length");
  if (verdict.shameWord) badges.push(`shame word "${verdict.shameWord}"`);
  for (const slot of verdict.overLongSlots) badges.push(`${slot} too long`);
  const stray = [...new Set(verdict.strayNumbers)];
  if (stray.length) badges.push(`stray ${stray.map((n) => `"${n}"`).join(" ")}`);
  return badges;
}

/**
 * CardDeck.build. Returns null when the model did not fill every manifested
 * slot — and that is the whole point (0056).
 *
 * The app used to patch missing slots from the template writer, which meant a
 * model that returned nothing usable produced a carousel byte-identical to the
 * offline floor while the stored review named the model: a successful run and a
 * failed one looked the same. A bench that filled the hole would rank models on
 * copy the app throws away, so it does not fill the hole either.
 *
 * The archetype keeps its deterministic fallback: it is a classification of the
 * week's own numbers, not copy the model was asked to write.
 */
export function buildDeck(digest, review, manifest, fallbackArchetype) {
  const copy = [];
  for (const entry of manifest) {
    const written = (review.cards ?? []).find((c) => c.kind === entry.kind);
    if (!written || !written.title || !written.caption) return null;
    copy.push(written);
  }
  const archetype = ARCHETYPES.includes(review.archetype)
    ? review.archetype
    : fallbackArchetype;
  return { weekEnding: digest.weekEnding, manifest, copy, archetype };
}

/** Which manifest slots a model left empty — the diagnosis behind a null deck. */
export function missingSlots(review, manifest) {
  return manifest
    .filter((entry) => {
      const written = (review.cards ?? []).find((c) => c.kind === entry.kind);
      return !written || !written.title || !written.caption;
    })
    .map((entry) => entry.kind);
}
