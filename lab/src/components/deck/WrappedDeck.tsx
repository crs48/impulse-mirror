// The wrapped card faces (0058).
//
// The review's output is a visual artifact, so the bench renders it as one —
// the five WrappedPalette gradients from WrappedCardFace.swift. Judging "would
// I screenshot this" from raw JSON is a different task than judging it from the
// card.
//
// Every string here came from a model or from someone's own words. React
// escapes text children, which is why this file has no dangerouslySetInnerHTML
// and never will: hostile-labels.json exists because injected text is an
// EXPECTED input to this pipeline.

import type { CardCopy, CardDeck, CardManifestEntry, WeeklyDigest } from "@/core/types.ts";
import { twelveHourLabel } from "@/core/digest.ts";
import { cn } from "@/lib/utils.ts";

/**
 * EssayLines.parse, from WrappedCardFace.swift: a lede plus "- " rows. A
 * caption with no bullet lines is one lede, which is how pre-0048 copy renders.
 */
function parseEssay(caption: string): { lede: string; bullets: string[] } {
  const lines = String(caption ?? "").split("\n").map((l) => l.trim()).filter(Boolean);
  const lede: string[] = [];
  const bullets: string[] = [];
  for (const line of lines) {
    if (line.startsWith("- ")) bullets.push(line.slice(2));
    else if (bullets.length === 0) lede.push(line);
    else bullets.push(line);
  }
  return { lede: lede.join(" "), bullets };
}

function CardFace({
  entry, copy, digest, archetype,
}: {
  entry: CardManifestEntry;
  copy: CardCopy | undefined;
  digest: WeeklyDigest;
  archetype: string;
}) {
  const title = entry.kind === "archetype" ? "Your archetype" : (copy?.title ?? "");
  const essay = entry.kind === "essay" ? parseEssay(copy?.caption ?? "") : null;

  return (
    <div
      className={cn(
        "flex min-h-[260px] w-[210px] shrink-0 flex-col gap-2.5 rounded-[14px] p-4 text-white",
        `wrapped-${entry.kind}`,
      )}
    >
      <div className="text-[10px] font-bold uppercase tracking-[0.12em] opacity-75">
        {title}
      </div>

      {essay ? (
        <>
          {essay.lede ? (
            <div className="text-[12.5px] font-semibold leading-snug">{essay.lede}</div>
          ) : null}
          {essay.bullets.length ? (
            <ul className="ml-3.5 list-disc">
              {essay.bullets.map((bullet, i) => (
                <li key={i} className="mb-1 text-[11.5px] leading-snug">{bullet}</li>
              ))}
            </ul>
          ) : null}
        </>
      ) : null}

      {entry.kind === "topApp" ? (
        <>
          <div className="text-4xl font-bold leading-none">{entry.numbers[0] ?? ""}</div>
          <div className="text-xs leading-snug">{entry.app ?? ""}</div>
          <div className="text-xs leading-snug">{copy?.caption ?? ""}</div>
        </>
      ) : null}

      {entry.kind === "clock" ? (
        <>
          <div className="text-4xl font-bold leading-none">
            {entry.peakHour == null ? "" : twelveHourLabel(entry.peakHour)}
          </div>
          <div className="text-xs leading-snug">{copy?.caption ?? ""}</div>
        </>
      ) : null}

      {entry.kind === "ownWords" ? (
        <div className="text-sm italic leading-snug">“{copy?.caption ?? ""}”</div>
      ) : null}

      {entry.kind === "archetype" ? (
        <>
          <div className="text-3xl font-bold leading-none">{archetype}</div>
          <div className="text-xs leading-snug">{copy?.caption ?? ""}</div>
        </>
      ) : null}

      <div className="mt-auto text-[9px] uppercase tracking-[0.1em] opacity-60">
        Attention Mirror · {digest.weekEnding}
      </div>
    </div>
  );
}

export function WrappedDeck({ deck, digest }: { deck: CardDeck; digest: WeeklyDigest }) {
  return (
    <div className="flex gap-2.5 overflow-x-auto pb-1">
      {deck.manifest.map((entry) => (
        <CardFace
          key={entry.kind}
          entry={entry}
          copy={deck.copy.find((c) => c.kind === entry.kind)}
          digest={digest}
          archetype={deck.archetype}
        />
      ))}
    </div>
  );
}

/**
 * What a model DID write when the deck failed to build. Shown clearly marked
 * rather than hidden: a failure you cannot see the shape of is not diagnosable.
 */
export function PartialDeck({
  copy, manifest, digest, archetype,
}: {
  copy: CardCopy[];
  manifest: CardManifestEntry[];
  digest: WeeklyDigest;
  archetype: string;
}) {
  const written = manifest.filter((entry) => copy.some((c) => c.kind === entry.kind));
  if (written.length === 0) return null;
  return (
    <div className="flex gap-2.5 overflow-x-auto pb-1 opacity-70">
      {written.map((entry) => (
        <CardFace
          key={entry.kind}
          entry={entry}
          copy={copy.find((c) => c.kind === entry.kind)}
          digest={digest}
          archetype={archetype}
        />
      ))}
    </div>
  );
}
