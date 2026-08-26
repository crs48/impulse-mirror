#!/usr/bin/env node
// Deterministic generator for the WP0 week-instance fixtures (0083).
// Zero-dep, no randomness, no clock reads: run it twice, get identical bytes.
// The dense week is the 0081 design narrative (191 reaches, hiking Tuesday,
// sourdough threads, the taxes tab); the sparse week is the thin-Claude week
// that must hide rhythm/anomalies/sort and still render the guaranteed
// sections. Regenerate with: node lab/tools/gen-fixtures.mjs
// (writes into Packs/Fixtures/, repo-root-relative).

import { writeFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const outDir = join(root, "Packs", "Fixtures");
mkdirSync(outDir, { recursive: true });

/** Deterministic RFC-4122-shaped ids: fixture prefix + running counter. */
const uuid = (prefix, n) =>
  `00000000-0000-4000-${prefix}00-${String(n).padStart(12, "0")}`;

/** date-time in the study's local week, encoded as UTC for byte-stability. */
const at = (day, hour, minute) =>
  `2026-08-${String(17 + day).padStart(2, "0")}T${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}:00Z`;

// ---------------------------------------------------------------------------
// Dense Instagram week — 191 reaches, 148 logged, 40 skips + 3 paused.
// Day counts (Mon Aug 17 .. Sun Aug 23): Tuesday is the hiking day.
const DAY_COUNTS = [31, 9, 30, 32, 29, 31, 29]; // = 191

// Per-cluster reflection pools. Pile names below are verbatim fragments of
// these strings — the pile rule the schema documents.
const POOLS = {
  gap: [
    "kettle's on, two minutes to kill",
    "elevator. 40 floors of content.",
    "waiting for the build to finish",
    "line at the pharmacy is not moving",
    "third time this hour. the post I'm waiting for does not exist.",
  ],
  alone: [
    "I keep telling myself I'm here for the niche hobby stuff, but honestly tonight I'm anxious about the review on Friday, and being in a thread where strangers argue about sourdough is the only thing that turns the volume down. I don't know if that's bad. It's just what's true at 11 PM on a Wednesday.",
    "everyone is asleep and the house is loud anyway",
    "feeling alone, late again",
    "wanted voices without having to talk",
  ],
  avoid: [
    "I have to answer Dana's email and I am doing this instead. I know exactly what I'm doing.",
    "the dishes are right there",
    "supposed to be stretching right now",
    "taxes tab is open. it has been open for four days.",
    "five more minutes of not thinking about the review",
    "there's a voicemail from my dad I haven't listened to",
  ],
  check: [
    "checking on my sourdough thread",
    "did the marathon post do anything yet",
    "checking if anyone replied to my comment",
    "seeing if her story is still up",
  ],
  share: [
    "I FINISHED THE MARATHON SIGNUP. I need to tell literally anyone. r/running, you're up.",
    "posting the loaf. it deserves it.",
    "sending Maya the dog video",
  ],
  blank: ["idk", "no reason, thumb did it", "just opened it"],
};

const CLUSTER_PLAN = [
  ["gap", 41],
  ["alone", 34],
  ["avoid", 28],
  ["check", 22],
  ["share", 12],
  ["blank", 11],
]; // = 148

// Hours biased per cluster so cluster_hour_link and late_night have truth
// to find: alone lands late (22..1), share lands daytime, others spread.
const HOURS = {
  gap: [8, 10, 12, 13, 15, 17, 18, 21],
  alone: [22, 23, 23, 0, 1, 22, 23],
  avoid: [9, 11, 14, 16, 10, 21, 22],
  check: [8, 12, 19, 20, 21, 22],
  share: [10, 13, 18, 11],
  blank: [17, 18, 19, 20],
};

function buildDense() {
  const reaches = [];
  let n = 0;
  // Lay out logged reaches cluster by cluster, spreading across days while
  // honoring DAY_COUNTS (Tuesday=day1 gets almost nothing).
  const daySlots = DAY_COUNTS.map((c) => c);
  const takeDay = (preferLate) => {
    // Deterministic scan: fullest remaining non-Tuesday day first; Tuesday
    // only when its 9 slots are all that's left matters not — it fills from
    // the same scan when others exhaust.
    let best = -1;
    for (let d = 0; d < 7; d++) {
      if (daySlots[d] <= 0) continue;
      if (d === 1 && daySlots.some((s, i) => i !== 1 && s > 0)) continue;
      if (best === -1 || daySlots[d] > daySlots[best]) best = d;
    }
    if (best === -1) best = daySlots.findIndex((s) => s > 0);
    daySlots[best]--;
    return best;
  };

  const assignments = {};
  const byCluster = {};
  const buttonsIds = [];
  for (const [cluster, count] of CLUSTER_PLAN) {
    byCluster[cluster] = [];
    for (let i = 0; i < count; i++) {
      const id = uuid("8a", ++n);
      const day = takeDay();
      const hours = HOURS[cluster];
      const hour = hours[i % hours.length];
      const minute = (i * 7 + n) % 60;
      const pool = POOLS[cluster];
      const reflection = pool[i % pool.length];
      // Every 25th logged reach came through the guided drawer (0071):
      // real reason, ineligible for verbatim quoting.
      const buttons = n % 25 === 0;
      if (buttons) buttonsIds.push(id);
      reaches.push({
        id,
        at: at(day, hour, minute),
        intercepted: true,
        reflection,
        input_method: buttons ? "buttons" : i % 3 === 0 ? "spoken" : "typed",
      });
      assignments[id] = cluster;
      byCluster[cluster].push({ id, reflection });
    }
  }
  // 40 intercepted skips + 3 paused slide-throughs = 43 unrecorded.
  for (let i = 0; i < 43; i++) {
    const id = uuid("8b", ++n);
    const day = takeDay();
    reaches.push({
      id,
      at: at(day, [7, 12, 18, 22][i % 4], (i * 11) % 60),
      intercepted: i >= 40 ? false : true,
    });
  }
  reaches.sort((a, b) => (a.at < b.at ? -1 : a.at > b.at ? 1 : a.id < b.id ? -1 : 1));

  // Quote picks: ids only, never buttons-method (0071).
  const firstClean = (cluster, needle) =>
    byCluster[cluster].find(
      (r) => r.reflection.includes(needle) && !buttonsIds.includes(r.id)
    ).id;
  const topQuotes = [
    firstClean("alone", "sourdough is the only thing"),
    firstClean("share", "MARATHON SIGNUP"),
    firstClean("gap", "does not exist"),
  ];

  const pileMembers = (cluster, needle, min) => {
    const ids = byCluster[cluster]
      .filter((r) => r.reflection.includes(needle))
      .map((r) => r.id);
    if (ids.length < min) throw new Error(`pile too small: ${needle}`);
    return ids;
  };

  return {
    schema: 1,
    study: {
      app_id: "instagram",
      app_name: "Instagram",
      pack_id: "instagram",
      family: "social_feed",
      week_index: 1,
      starts_on: "2026-08-17",
      ends_on: "2026-08-23",
    },
    baseline: {
      answers: [
        {
          question_id: "close_feeling",
          text: "honestly a little worse than when I opened it, most of the time",
          input_method: "typed",
        },
        {
          question_id: "hoping_to_find",
          text: "people, I think. or proof I'm not the only one standing still",
          input_method: "spoken",
        },
        {
          question_id: "one_change",
          text: "I want to stop opening it in bed",
          input_method: "spoken",
        },
      ],
    },
    reaches,
    clusters: { assignments },
    piles: [
      {
        id: "sourdough-thread",
        parent_cluster_id: "check",
        name: "checking on my sourdough thread",
        reflection_ids: pileMembers("check", "sourdough thread", 2),
      },
      {
        id: "taxes-tab",
        parent_cluster_id: "avoid",
        name: "taxes tab",
        reflection_ids: pileMembers("avoid", "taxes tab", 2),
      },
      {
        id: "feeling-alone-late",
        parent_cluster_id: "alone",
        name: "feeling alone, late",
        reflection_ids: pileMembers("alone", "feeling alone, late", 2),
      },
    ],
    quotes: {
      top: topQuotes,
      per_cluster: {
        alone: [topQuotes[0]],
        share: [topQuotes[1]],
        gap: [topQuotes[2]],
        avoid: [firstClean("avoid", "Dana's email")],
      },
    },
    sort: {
      outcomes: {
        share: "more",
        "sourdough-thread": "more",
        "feeling-alone-late": "same",
        check: "same",
        gap: "less",
        avoid: "less",
        "taxes-tab": "less",
        blank: "less",
      },
    },
    closing: {
      anomaly_answers: [
        {
          detector_id: "quiet_day",
          text: "Tuesday was the hike. no signal for most of it, and I didn't miss this once",
        },
        {
          detector_id: "cluster_hour_link",
          text: "it's after Maya goes to bed. the apartment gets very quiet very fast",
        },
      ],
      intention: {
        text: "open it to post, not to compare",
        door_id: "window_handoff",
      },
      share_card_quote_id: topQuotes[1],
    },
  };
}

// ---------------------------------------------------------------------------
// Sparse Claude week — 26 reaches (< 40 hides rhythm), 18 logged, no sort,
// no anomaly answers. Renders exactly the guaranteed sections.
function buildSparse() {
  const plan = [
    ["unblock", 7, ["stuck on the migration test, need a second brain", "regex. that's it. regex.", "can't see why the build is red"]],
    ["stall", 4, ["asking it to plan instead of starting", "rewriting the prompt instead of the email"]],
    ["think", 3, ["talking through the pricing thing out loud", "rubber-ducking the schema"]],
    ["company", 2, ["quiet flight, wanted the back and forth"]],
    ["gap", 1, ["waiting for CI"]],
    ["blank", 1, ["just opened it"]],
  ];
  const dayCounts = [5, 3, 4, 4, 4, 3, 3]; // = 26
  const daySlots = dayCounts.map((c) => c);
  const takeDay = () => {
    let best = 0;
    for (let d = 0; d < 7; d++) if (daySlots[d] > daySlots[best]) best = d;
    daySlots[best]--;
    return best;
  };
  const reaches = [];
  const assignments = {};
  let n = 0;
  const idsByCluster = {};
  for (const [cluster, count, pool] of plan) {
    idsByCluster[cluster] = [];
    for (let i = 0; i < count; i++) {
      const id = uuid("9a", ++n);
      reaches.push({
        id,
        at: at(takeDay(), [9, 11, 14, 16, 10][n % 5], (n * 13) % 60),
        intercepted: true,
        reflection: pool[i % pool.length],
        input_method: i % 2 === 0 ? "typed" : "spoken",
      });
      assignments[id] = cluster;
      idsByCluster[cluster].push(id);
    }
  }
  for (let i = 0; i < 8; i++) {
    const id = uuid("9b", ++n);
    reaches.push({ id, at: at(takeDay(), 15, (i * 9) % 60), intercepted: true });
  }
  reaches.sort((a, b) => (a.at < b.at ? -1 : a.at > b.at ? 1 : a.id < b.id ? -1 : 1));
  return {
    schema: 1,
    study: {
      app_id: "claude",
      app_name: "Claude",
      pack_id: "claude",
      family: "llm",
      week_index: 1,
      starts_on: "2026-08-17",
      ends_on: "2026-08-23",
    },
    baseline: {
      answers: [
        {
          question_id: "reach_for",
          text: "it started as work. now I run half my decisions through it",
          input_method: "typed",
        },
        {
          question_id: "own_head",
          text: "I don't draft anything cold anymore. not sure how I feel about that",
          input_method: "typed",
        },
        {
          question_id: "hope_to_see",
          text: "whether the stalling is actually work",
          input_method: "spoken",
        },
      ],
    },
    reaches,
    clusters: { assignments },
    quotes: {
      top: [idsByCluster.stall[0], idsByCluster.company[0]],
      per_cluster: {
        stall: [idsByCluster.stall[0]],
        company: [idsByCluster.company[0]],
      },
    },
    closing: {
      intention: { text: "start the draft before asking for one" },
    },
  };
}

const dense = buildDense();
const sparse = buildSparse();
const write = (name, obj) =>
  writeFileSync(join(outDir, name), JSON.stringify(obj, null, 2) + "\n");
write("week_instagram_dense.json", dense);
write("week_claude_sparse.json", sparse);

const logged = (w) => w.reaches.filter((r) => r.reflection).length;
console.log(
  `dense: ${dense.reaches.length} reaches, ${logged(dense)} logged; ` +
    `sparse: ${sparse.reaches.length} reaches, ${logged(sparse)} logged`
);
