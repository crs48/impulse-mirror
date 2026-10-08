// The dataset studio (0058).
//
// One rule runs through all three tabs: REACH ROWS ARE THE ONLY WRITABLE
// SURFACE. There is no input anywhere in here bound to a count, a comparison
// string, a histogram bucket, a peak hour, or an archetype — every one of those
// is computed from the rows on each keystroke and rendered read-only.
//
// This is not fussiness. scripts/regen-fixtures.py exists because the
// hand-authored fixtures had drifted into contradicting themselves (0055): a
// week claiming 119 reaches with a ten-row log. A week that disagrees with its
// own evidence tests nothing, because the model's job is to be grounded in it.

import { useMemo, useState } from "react";

import type { Dataset, GeneratorSpec, ReachRow, WeeklyDigest } from "@/core/types.ts";
import {
  digestFromRows, loggedAnswers, meetsEvidenceFloor, parseLogRow, priorCountsFromDigest,
  renderLogRow, rowsFromDigest, sortRows, totalReaches,
} from "@/core/digest.ts";
import { archetypeFor, dominantHour, manifestFor } from "@/core/composer.ts";
import { ANSWER_STYLES, DEFAULT_SPEC, generateDataset, HOUR_SHAPES } from "@/core/generate.ts";
import type { ReflectionsExport } from "@/core/schemas.ts";
import { exportRows, ReflectionsExportSchema, WeeklyDigestSchema } from "@/core/schemas.ts";
import {
  Button, Checkbox, Dialog, Input, Muted, NumberInput, Select, TabPanel, Tabs, Textarea,
} from "@/components/ui/primitives.tsx";
import { useBench } from "@/store/index.ts";
import { downloadText } from "@/lib/download.ts";
import { writeToRepo } from "@/lib/repo.ts";

const DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

export function Studio({
  dataset, open, onClose,
}: {
  dataset: Dataset | null;
  open: boolean;
  onClose: () => void;
}) {
  if (!dataset) return null;
  return (
    <Dialog
      open={open}
      onOpenChange={(next) => { if (!next) onClose(); }}
      title="Dataset studio"
      description={
        "Reach rows are the only thing you can edit. Every number below them is "
        + "derived, the same way the app derives it — which is the only way a "
        + "made-up week can be trusted not to contradict itself."
      }
    >
      <StudioBody key={dataset.id} dataset={dataset} onClose={onClose} />
    </Dialog>
  );
}

function StudioBody({ dataset, onClose }: { dataset: Dataset; onClose: () => void }) {
  const [draft, setDraft] = useState<Dataset>(() => structuredClone(dataset));
  const [tab, setTab] = useState("generate");
  const [status, setStatus] = useState("");
  const tuning = useBench((s) => s.tuning);
  const { upsertDataset, removeDataset, toggleDataset } = useBench.getState();

  // Derived on every keystroke, never stored. This is the invariant the whole
  // dialog exists to protect.
  const digest = useMemo(() => digestFromRows(draft.rows, {
    weekEnding: draft.weekEnding,
    firstWeek: draft.firstWeek,
    lastHeadline: draft.lastHeadline,
    priorCounts: draft.priorCounts,
  }), [draft]);

  const setRows = (rows: ReachRow[]) => setDraft((d) => ({ ...d, rows: sortRows(rows) }));

  return (
    <>
      <Tabs
        value={tab}
        onValueChange={setTab}
        tabs={[
          { value: "generate", label: "Generate" },
          { value: "rows", label: "Edit rows" },
          { value: "import", label: "Import" },
        ]}
      >
        <TabPanel value="generate">
          <GenerateTab
            spec={draft.spec ?? DEFAULT_SPEC}
            onGenerate={(spec) => {
              const generated = generateDataset(spec);
              setDraft((d) => ({ ...d, ...generated }));
              setStatus(`${generated.rows.length} rows generated from seed ${spec.seed}`);
              setTab("rows");
            }}
          />
        </TabPanel>

        <TabPanel value="rows">
          <RowsTab rows={draft.rows} onChange={setRows} />
        </TabPanel>

        <TabPanel value="import">
          <ImportTab
            weekEnding={draft.weekEnding}
            onImport={(patch, message) => {
              setDraft((d) => ({ ...d, ...patch }));
              setStatus(message);
              setTab("rows");
            }}
          />
        </TabPanel>
      </Tabs>

      <hr className="my-5 border-line" />
      <h3 className="mb-2 text-sm font-semibold">
        Derived <span className="font-normal text-ink-dim">read-only</span>
      </h3>
      <DerivedPanel digest={digest} tuning={tuning} />

      <div className="mt-3.5 flex flex-wrap items-center gap-2">
        <Input
          className="flex-1"
          placeholder="dataset name"
          aria-label="Dataset name"
          value={draft.name}
          onChange={(e) => setDraft((d) => ({ ...d, name: e.target.value }))}
        />
        <Button variant="primary" onClick={() => {
          const name = draft.name.trim() || `week of ${draft.weekEnding}`;
          const saved: Dataset = { ...draft, name, kind: "saved", savedAt: Date.now() };
          upsertDataset(saved);
          toggleDataset(saved.id);
          setDraft(saved);
          setStatus(`saved “${name}”`);
        }}>Save</Button>
        <Button variant="ghost" onClick={() => {
          downloadText(`${slug(draft.name || draft.weekEnding)}.json`,
            JSON.stringify(digest, null, 2));
          setStatus(
            "downloaded in fixture shape. Drop it in ImpulseMirror/Review/Fixtures/, "
            + "list it in DigestFixtures.families, and re-record the goldens.");
        }}>Download fixture JSON</Button>
        <Button variant="ghost" onClick={() => {
          void writeToRepo(
            `lab/datasets/${slug(draft.name || draft.weekEnding)}.json`,
            JSON.stringify(digest, null, 2),
          ).then((r) => setStatus(r.ok
            ? `wrote lab/datasets/${slug(draft.name || draft.weekEnding)}.json (git-ignored)`
            : `could not write: ${r.detail}`));
        }}>Write to lab/datasets/</Button>
        <Button variant="danger" disabled={!draft.savedAt} onClick={() => {
          removeDataset(draft.id);
          onClose();
        }}>Delete</Button>
      </div>
      <Muted className="mt-1.5">{status}</Muted>
    </>
  );
}

const slug = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, "-");

function GenerateTab({
  spec, onGenerate,
}: {
  spec: GeneratorSpec;
  onGenerate: (spec: GeneratorSpec) => void;
}) {
  const [form, setForm] = useState<GeneratorSpec>(spec);
  const set = <K extends keyof GeneratorSpec>(key: K, value: GeneratorSpec[K]) =>
    setForm((f) => ({ ...f, [key]: value }));

  return (
    <>
      <div className="mb-3 grid grid-cols-[repeat(auto-fill,minmax(210px,1fr))] gap-2.5">
        <Field label="Seed">
          <NumberInput className="w-full" value={form.seed}
            onChange={(e) => set("seed", Number(e.target.value))} />
        </Field>
        <Field label="Reaches">
          <NumberInput className="w-full" min={1} max={4000} value={form.total}
            onChange={(e) => set("total", Number(e.target.value))} />
        </Field>
        <Field label="Hour shape">
          <Select className="w-full" value={form.shape}
            onChange={(e) => set("shape", e.target.value)}>
            {Object.keys(HOUR_SHAPES).map((s) => <option key={s}>{s}</option>)}
          </Select>
        </Field>
        <Field label="Answer style">
          <Select className="w-full" value={form.style}
            onChange={(e) => set("style", e.target.value)}>
            {Object.keys(ANSWER_STYLES).map((s) => <option key={s}>{s}</option>)}
          </Select>
        </Field>
        <Field label="Skip rate">
          <NumberInput className="w-full" min={0} max={1} step={0.05} value={form.skipRate}
            onChange={(e) => set("skipRate", Number(e.target.value))} />
        </Field>
        <Field label="Weekend skew">
          <NumberInput className="w-full" min={0} max={4} step={0.1} value={form.weekendSkew}
            onChange={(e) => set("weekendSkew", Number(e.target.value))} />
        </Field>
        <Field label="Refrain">
          <Input value={form.refrain.phrase}
            onChange={(e) => set("refrain", { ...form.refrain, phrase: e.target.value })} />
        </Field>
        <Field label="Refrain %">
          <NumberInput className="w-full" min={0} max={100} value={form.refrain.everyPercent}
            onChange={(e) => set("refrain",
              { ...form.refrain, everyPercent: Number(e.target.value) })} />
        </Field>
        <Field label="Apps">
          <Input
            placeholder="Instagram:5, Reddit:3, TikTok:2"
            value={form.apps.map((a) => `${a.name}:${a.weight}`).join(", ")}
            onChange={(e) => set("apps", e.target.value.split(",").map((part) => {
              const [name, weight] = part.split(":");
              return { name: (name ?? "").trim(), weight: Number(weight ?? 1) || 1 };
            }).filter((a) => a.name))}
          />
        </Field>
        <Field label="Week ending">
          <Input value={form.weekEnding}
            onChange={(e) => set("weekEnding", e.target.value)} />
        </Field>
        <Field label="Prior week ×">
          <NumberInput className="w-full" min={0} max={4} step={0.1}
            value={form.priorMultiplier}
            onChange={(e) => set("priorMultiplier", Number(e.target.value))} />
        </Field>
        <Field label="Last headline">
          <Input value={form.lastHeadline}
            onChange={(e) => set("lastHeadline", e.target.value)} />
        </Field>
      </div>
      <Checkbox checked={form.firstWeek}
        onChange={(e) => set("firstWeek", e.target.checked)}>
        first week (no comparisons)
      </Checkbox>
      <div className="mt-2 flex flex-wrap gap-2">
        <Button variant="primary" onClick={() => onGenerate(form)}>Generate</Button>
        <Button variant="ghost"
          onClick={() => set("seed", Math.floor(Math.random() * 2 ** 31))}>
          New seed
        </Button>
      </div>
    </>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="flex flex-col gap-1 text-xs text-ink-dim">
      {label}
      {children}
    </label>
  );
}

function RowsTab({
  rows, onChange,
}: {
  rows: ReachRow[];
  onChange: (rows: ReachRow[]) => void;
}) {
  const [mode, setMode] = useState<"table" | "text">("table");
  const [bulk, setBulk] = useState(() => rows.map(renderLogRow).join("\n"));
  const [status, setStatus] = useState(`${rows.length} rows`);

  const update = (index: number, patch: Partial<ReachRow>) => {
    const next = rows.map((r, i) => (i === index ? { ...r, ...patch } : r));
    onChange(next);
    setBulk(sortRows(next).map(renderLogRow).join("\n"));
  };

  return (
    <>
      <Muted className="mb-2">
        One row per reach: <code>Day | h:mmam | App | words</code>. An empty
        answer is a skip, and most of a real week is skips.
      </Muted>

      <div className="mb-2 flex flex-wrap gap-2">
        <Button size="sm" variant="ghost"
          className={mode === "table" ? "border-accent bg-panel-2" : ""}
          onClick={() => { setBulk(rows.map(renderLogRow).join("\n")); setMode("table"); }}>
          Table
        </Button>
        <Button size="sm" variant="ghost"
          className={mode === "text" ? "border-accent bg-panel-2" : ""}
          onClick={() => { setBulk(rows.map(renderLogRow).join("\n")); setMode("text"); }}>
          Bulk text
        </Button>
        <Button size="sm" variant="ghost" onClick={() => {
          const last = rows[rows.length - 1];
          onChange([...rows, {
            day: last?.day ?? "Mon", hour: last?.hour ?? 21, minute: 0,
            app: last?.app ?? "Instagram", words: "",
          }]);
        }}>Add row</Button>
      </div>

      {mode === "table" ? (
        <div className="max-h-80 overflow-y-auto rounded-card border border-line">
          <table className="w-full border-collapse">
            <thead>
              <tr>
                {["day", "hour", "min", "app", "why (empty = a skip)", ""].map((h) => (
                  <th key={h}
                    className="sticky top-0 border-b border-line bg-panel px-1.5 py-1 text-left text-[10px] uppercase tracking-[0.08em] text-ink-dim">
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((row, index) => (
                <tr key={index} className="border-b border-line">
                  <td className="p-0.5">
                    <select className="w-full bg-transparent px-1 py-0.5 text-xs outline-none focus:bg-panel-2"
                      aria-label="day" value={row.day}
                      onChange={(e) => update(index, { day: e.target.value })}>
                      {DAYS.map((d) => <option key={d}>{d}</option>)}
                    </select>
                  </td>
                  <td className="p-0.5">
                    <input type="number" min={0} max={23} aria-label="hour"
                      className="w-full bg-transparent px-1 py-0.5 text-xs outline-none focus:bg-panel-2"
                      value={row.hour}
                      onChange={(e) => update(index, {
                        hour: clamp(Number(e.target.value), 0, 23),
                      })} />
                  </td>
                  <td className="p-0.5">
                    <input type="number" min={0} max={59} aria-label="minute"
                      className="w-full bg-transparent px-1 py-0.5 text-xs outline-none focus:bg-panel-2"
                      value={row.minute}
                      onChange={(e) => update(index, {
                        minute: clamp(Number(e.target.value), 0, 59),
                      })} />
                  </td>
                  <td className="p-0.5">
                    <input aria-label="app"
                      className="w-full bg-transparent px-1 py-0.5 text-xs outline-none focus:bg-panel-2"
                      value={row.app}
                      onChange={(e) => update(index, { app: e.target.value })} />
                  </td>
                  <td className="p-0.5">
                    <input aria-label="why"
                      placeholder="no reason given"
                      className="w-full bg-transparent px-1 py-0.5 font-mono text-[11px] outline-none focus:bg-panel-2"
                      value={row.words}
                      onChange={(e) => update(index, { words: e.target.value })} />
                  </td>
                  <td className="w-7 p-0.5">
                    <button type="button" title="remove this reach"
                      className="px-1.5 text-ink-dim hover:text-bad"
                      onClick={() => onChange(rows.filter((_, i) => i !== index))}>
                      ×
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : (
        <Textarea
          rows={16}
          aria-label="Reach rows"
          value={bulk}
          onChange={(e) => {
            setBulk(e.target.value);
            const lines = e.target.value.split("\n").map((l) => l.trim()).filter(Boolean);
            const parsed: ReachRow[] = [];
            const bad: number[] = [];
            lines.forEach((line, i) => {
              const row = parseLogRow(line);
              if (row) parsed.push(row); else bad.push(i + 1);
            });
            onChange(parsed);
            setStatus(bad.length
              ? `${parsed.length} rows · line${bad.length > 1 ? "s" : ""} `
                + `${bad.join(", ")} not parsed (expected "Mon | 9:12pm | Instagram | words")`
              : `${parsed.length} rows`);
          }}
        />
      )}
      <Muted className="mt-1.5" data-testid="rows-status">
        {mode === "table" ? `${rows.length} rows` : status}
      </Muted>
    </>
  );
}

const clamp = (n: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, n || 0));

function ImportTab({
  weekEnding, onImport,
}: {
  weekEnding: string;
  onImport: (patch: Partial<Dataset>, message: string) => void;
}) {
  const [text, setText] = useState("");
  const [week, setWeek] = useState(weekEnding);
  const [status, setStatus] = useState("");

  const run = () => {
    let payload: unknown;
    try {
      payload = JSON.parse(text);
    } catch (error) {
      return setStatus(`not JSON: ${(error as Error).message}`);
    }

    const asExport = ReflectionsExportSchema.safeParse(payload);
    if (asExport.success) {
      const { rows, priorCounts } = rowsFromExport(asExport.data, week);
      if (rows.length === 0) {
        return setStatus(`no reaches in the week ending ${week}`);
      }
      return onImport({
        rows: sortRows(rows),
        priorCounts,
        weekEnding: week,
        firstWeek: Object.keys(priorCounts).length === 0,
      }, `${rows.length} reaches imported. These are real words — this dataset `
        + `stays on your machine.`);
    }

    const asFixture = WeeklyDigestSchema.safeParse(payload);
    if (asFixture.success) {
      const digest = asFixture.data as WeeklyDigest;
      const rows = rowsFromDigest(digest);
      return onImport({
        rows,
        priorCounts: priorCountsFromDigest(digest),
        weekEnding: digest.weekEnding,
        firstWeek: Boolean(digest.firstWeek),
        lastHeadline: digest.lastHeadline ?? null,
      }, `${rows.length} reaches imported from a fixture`);
    }

    setStatus("unrecognised: expected an export (reaches) or a fixture (apps + reachLog)");
  };

  return (
    <>
      <Muted className="mb-2">
        Paste the app's export (<code>schemaVersion 7</code>) or a fixture JSON.
        An export is sliced to one week; the preceding week becomes the prior
        counts, so the comparisons are real.
      </Muted>
      <Textarea rows={10} aria-label="Import JSON" value={text}
        placeholder='{"schemaVersion": 7, "reaches": [...] }'
        onChange={(e) => setText(e.target.value)} />
      <div className="mt-2 flex flex-wrap items-center gap-2">
        <label className="flex items-center gap-2 text-xs text-ink-dim">
          Week ending
          <Input className="w-36" value={week} onChange={(e) => setWeek(e.target.value)} />
        </label>
        <Button variant="primary" onClick={run}>Import</Button>
      </div>
      <Muted className="mt-1.5">{status}</Muted>
    </>
  );
}

/**
 * The app's own export, sliced to a week. Rows outside the window become the
 * prior counts, which is the only honest way to produce comparison strings for
 * a real week: they are counted, not assumed.
 */
function rowsFromExport(
  payload: ReflectionsExport,
  weekEnding: string,
): { rows: ReachRow[]; priorCounts: Record<string, number> } {
  const end = new Date(`${weekEnding}T23:59:59`);
  const start = new Date(end.getTime() - 7 * 86_400_000);
  const priorStart = new Date(end.getTime() - 14 * 86_400_000);
  const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

  const rows: ReachRow[] = [];
  const priorCounts: Record<string, number> = {};
  for (const entry of exportRows(payload)) {
    // Not every exported row is a reach: schema 7 carries journaling and
    // after-closing session notes too, and both are second rows about an open
    // the log already counted. `counted` is the app's own boundary. Absent
    // means a schema 6 or older file, where only worded reaches were exported.
    if (entry.counted === false) continue;
    const at = new Date(entry.timestamp);
    if (Number.isNaN(at.getTime())) continue;
    if (at > end || at < priorStart) continue;
    if (at < start) {
      priorCounts[entry.app] = (priorCounts[entry.app] ?? 0) + 1;
      continue;
    }
    // A wordless row is KEPT, as `words: ""` — which is what that field has
    // always meant here ("most of a real week"). Schema 7 is the first export
    // that can actually supply them; before it the lab had to generate them.
    rows.push({
      day: WEEKDAYS[at.getDay()] ?? "Mon",
      hour: at.getHours(),
      minute: at.getMinutes(),
      app: entry.app,
      words: entry.text ?? "",
    });
  }
  return { rows, priorCounts };
}

function DerivedPanel({
  digest, tuning,
}: {
  digest: WeeklyDigest;
  tuning: import("@/core/types.ts").Tuning;
}) {
  const total = totalReaches(digest);
  const peak = dominantHour(digest.hourHistogram, tuning);
  const max = Math.max(1, ...digest.hourHistogram);

  return (
    <div data-testid="derived"
      className="grid grid-cols-[repeat(auto-fit,minmax(240px,1fr))] gap-3 text-xs">
      <div>
        <div className="text-ink-dim">apps (derived from the rows)</div>
        <table className="w-full border-collapse font-mono text-[11px]">
          <thead>
            <tr>{["app", "reaches", "peak", "comparison"].map((h) => (
              <th key={h} className="border-b border-line px-1 py-0.5 text-left">{h}</th>
            ))}</tr>
          </thead>
          <tbody>
            {digest.apps.map((a) => (
              <tr key={a.app}>
                <td className="border-b border-line px-1 py-0.5">{a.app}</td>
                <td className="border-b border-line px-1 py-0.5">{a.reaches}</td>
                <td className="border-b border-line px-1 py-0.5">{a.peakHour ?? "—"}</td>
                <td className="border-b border-line px-1 py-0.5">{a.comparison ?? "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div>
        <div className="text-ink-dim">hour histogram</div>
        <div className="flex h-[70px] items-end gap-0.5">
          {digest.hourHistogram.map((n, hour) => (
            <i key={hour} title={`${hour}:00 — ${n}`}
              className={`block min-h-px flex-1 rounded-t-sm ${hour === peak ? "bg-warn" : "bg-accent/80"}`}
              style={{ height: `${(n / max) * 100}%` }} />
          ))}
        </div>
        <div className="flex justify-between font-mono text-[9px] text-ink-dim">
          <span>00</span><span>06</span><span>12</span><span>18</span><span>23</span>
        </div>
      </div>

      <div>
        <div className="text-ink-dim">the week</div>
        <table className="w-full border-collapse font-mono text-[11px]">
          <tbody>
            {([
              ["reaches", String(total)],
              ["answered", `${loggedAnswers(digest).length} of ${total}`],
              ["evidence floor", meetsEvidenceFloor(digest, tuning)
                ? `met (${total} ≥ ${tuning.evidenceFloor})`
                : `BELOW (${total} < ${tuning.evidenceFloor}) — the app would say nothing`],
              ["dominant hour", peak === null ? "none (flat week, no clock card)" : String(peak)],
              ["archetype", archetypeFor(digest, tuning)],
              ["cards", manifestFor(digest, tuning).map((m) => m.kind).join(", ")],
            ] as const).map(([label, value]) => (
              <tr key={label}>
                <td className="border-b border-line px-1 py-0.5 text-ink-dim">{label}</td>
                <td className="border-b border-line px-1 py-0.5">{value}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
