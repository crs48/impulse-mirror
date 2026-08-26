// The pack preview page (0080 finding 5, WP1): the last gate before Chris
// reviews a pack. It resolves family ⊕ overlay off the live repo files and
// renders the result against a recorded week instance, so review is "read
// what the user would see," not "read JSON". Reached at #/packs; the files
// are served live by the bench plugin, so editing a pack and reloading is
// the whole authoring loop.

import { useEffect, useState } from "react";

import {
  clusterChips, resolveFamilyDefault, resolvePack,
  type FamilyPack, type OverlayPack, type ResolvedPack, type TaxonomyFile,
} from "@/packs/resolve.ts";
import { Badge, Muted, Panel, SectionHeading, ToggleGroup } from "@/components/ui/primitives.tsx";
import { readFromRepo } from "@/lib/repo.ts";
import { cn } from "@/lib/utils.ts";

/** The slice of a week-instance fixture the preview reads. */
export interface PreviewWeek {
  study: {
    app_id: string;
    app_name: string;
    pack_id: string;
    family: string;
    week_index: number;
    starts_on: string;
    ends_on: string;
  };
  baseline?: { answers: { question_id: string; text: string }[] };
  reaches: { id: string; reflection?: string }[];
  clusters?: { assignments: Record<string, string> };
}

const FIXTURES = ["week_instagram_dense", "week_claude_sparse"] as const;
type FixtureName = (typeof FIXTURES)[number];

type LoadState =
  | { status: "loading" }
  | { status: "error"; message: string }
  | { status: "ready"; taxonomy: TaxonomyFile; resolved: ResolvedPack; week: PreviewWeek };

async function readJson<T>(path: string): Promise<T | null> {
  const text = await readFromRepo(path);
  if (text === null) return null;
  return JSON.parse(text) as T;
}

async function load(fixture: FixtureName): Promise<LoadState> {
  try {
    const week = await readJson<PreviewWeek>(`Packs/Fixtures/${fixture}.json`);
    if (!week) return { status: "error", message: `fixture ${fixture}.json not found` };
    const taxonomy = await readJson<TaxonomyFile>("Packs/taxonomy.json");
    if (!taxonomy) return { status: "error", message: "Packs/taxonomy.json not found" };
    const family = await readJson<FamilyPack>(`Packs/Families/${week.study.family}.json`);
    if (!family) {
      return {
        status: "error",
        message: `no family pack yet for "${week.study.family}" `
          + `(Packs/Families/${week.study.family}.json) — WP1b territory`,
      };
    }
    const overlay = await readJson<OverlayPack>(`Packs/Apps/${week.study.pack_id}.json`);
    const resolved = overlay
      ? resolvePack(family, overlay)
      : resolveFamilyDefault(family, week.study.app_name);
    return { status: "ready", taxonomy, resolved, week };
  } catch (error) {
    return { status: "error", message: String((error as { message?: string })?.message ?? error) };
  }
}

export function PackPreview() {
  const [fixture, setFixture] = useState<FixtureName>("week_instagram_dense");
  const [state, setState] = useState<LoadState>({ status: "loading" });

  useEffect(() => {
    let stale = false;
    setState({ status: "loading" });
    void load(fixture).then((next) => {
      if (!stale) setState(next);
    });
    return () => { stale = true; };
  }, [fixture]);

  return (
    <div className="mx-auto flex h-full max-w-3xl flex-col gap-3.5 overflow-auto p-3.5">
      <header className="flex flex-wrap items-center gap-4">
        <div className="flex flex-col leading-tight">
          <strong>Pack preview</strong>
          <span className="text-[11px] text-ink-dim">
            family ⊕ overlay, rendered against a recorded week
          </span>
        </div>
        <ToggleGroup<FixtureName>
          label="Fixture"
          value={fixture}
          onChange={setFixture}
          options={FIXTURES.map((name) => ({ value: name, label: name.replace(/^week_/, "") }))}
        />
        <a href="#/" className="ml-auto text-[11px] text-ink-dim hover:text-accent">
          ← Review Bench
        </a>
      </header>

      {state.status === "loading" ? <Muted>reading packs and fixture…</Muted> : null}
      {state.status === "error" ? (
        <Panel className="border-warn p-3 text-sm text-warn" data-testid="pack-error">
          {state.message}
        </Panel>
      ) : null}
      {state.status === "ready" ? (
        <PackPreviewView
          taxonomy={state.taxonomy}
          resolved={state.resolved}
          week={state.week}
        />
      ) : null}
    </div>
  );
}

/** Pure render of one resolved pack against one week instance. */
export function PackPreviewView({ taxonomy, resolved, week }: {
  taxonomy: TaxonomyFile;
  resolved: ResolvedPack;
  week: PreviewWeek;
}) {
  const answers = new Map(
    (week.baseline?.answers ?? []).map((a) => [a.question_id, a.text]),
  );
  const counts = new Map<string, number>();
  for (const id of Object.values(week.clusters?.assignments ?? {})) {
    counts.set(id, (counts.get(id) ?? 0) + 1);
  }
  const chips = clusterChips(taxonomy, resolved);
  const reflections = week.reaches.filter((r) => r.reflection).length;

  return (
    <>
      <Panel className="p-3">
        <SectionHeading>Picker row</SectionHeading>
        <div className="flex items-center gap-3">
          <div className="flex flex-col">
            <strong>{resolved.noun.app}</strong>
            <span className="text-xs text-ink-dim" data-testid="picker-subtitle">
              {resolved.pickerSubtitle}
            </span>
          </div>
          {resolved.featured ? <Badge tone="ok">featured</Badge> : null}
          {resolved.source === "family_default" ? (
            <Badge tone="warn">family defaults, no overlay</Badge>
          ) : null}
          <span className="ml-auto font-mono text-[11px] text-ink-dim">
            {resolved.packId} · {resolved.familyId}
          </span>
        </div>
      </Panel>

      <Panel className="p-3">
        <SectionHeading>Intercept prompt</SectionHeading>
        <p className="text-lg" data-testid="pack-prompt">{resolved.prompt}</p>
        {resolved.frameLine ? (
          <Muted className="mt-1" data-testid="frame-line">
            report frame line: {resolved.frameLine}
          </Muted>
        ) : null}
      </Panel>

      <Panel className="p-3">
        <SectionHeading>Baseline · three questions, free text</SectionHeading>
        <ol className="flex list-none flex-col gap-3 p-0" data-testid="baseline-questions">
          {resolved.baselineQuestions.map((q, index) => {
            const answer = answers.get(q.id);
            return (
              <li key={q.id} className="flex flex-col gap-1">
                <p className="text-sm">
                  <span className="mr-2 font-mono text-[11px] text-ink-dim">{index + 1}</span>
                  {q.text}
                </p>
                {answer ? (
                  <blockquote className="m-0 border-l-2 border-accent pl-2.5 text-sm text-ink-dim">
                    {answer}
                  </blockquote>
                ) : (
                  <Muted className="pl-6">no answer in this fixture</Muted>
                )}
              </li>
            );
          })}
        </ol>
      </Panel>

      <Panel className="p-3">
        <SectionHeading>Cluster vocabulary</SectionHeading>
        <div className="flex flex-wrap gap-1.5" data-testid="taxonomy-chips">
          {chips.map((chip) => (
            <span
              key={chip.id}
              className={cn(
                "rounded-full border px-2.5 py-1 text-xs",
                chip.extra ? "border-accent" : "border-line",
              )}
            >
              {chip.label}
              <span className="ml-1.5 font-mono text-[10px] text-ink-dim">
                {chip.id}{counts.has(chip.id) ? ` · ${counts.get(chip.id)}` : ""}
              </span>
            </span>
          ))}
          {counts.has("unclassified") ? (
            <span className="rounded-full border border-line px-2.5 py-1 text-xs text-ink-dim">
              Unclassified
              <span className="ml-1.5 font-mono text-[10px]">
                unclassified · {counts.get("unclassified")}
              </span>
            </span>
          ) : null}
        </div>
        <Muted className="mt-2">
          Core six plus this pack&apos;s extras. Counts are the fixture&apos;s
          cluster assignments; a chip with no count never fired this week.
        </Muted>
      </Panel>

      <Muted data-testid="fixture-stats">
        {week.study.app_name} week {week.study.week_index} · {week.study.starts_on} to{" "}
        {week.study.ends_on} · {week.reaches.length} reaches, {reflections} with a reflection
      </Muted>
    </>
  );
}
