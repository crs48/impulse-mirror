// Rendering one result (0057).
//
// Every string that came from a model or from the user's own words goes in via
// textContent. Never innerHTML, anywhere in this file. hostile-labels.json
// exists because injected text is an EXPECTED input to this pipeline, and the
// bench must not be the component that finally executes it.

import { twelveHourLabel } from "./digest.js";
import { lintBadges } from "./lint.js";

/** el("div", {class: "x"}, "text" | [children]) */
export function el(tag, attrs = {}, children = []) {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(attrs)) {
    if (value === null || value === undefined || value === false) continue;
    if (name === "class") node.className = value;
    else if (name === "text") node.textContent = value;
    else if (name.startsWith("on")) node.addEventListener(name.slice(2), value);
    else node.setAttribute(name, value === true ? "" : String(value));
  }
  for (const child of [].concat(children)) {
    if (child == null) continue;
    node.append(typeof child === "string" ? document.createTextNode(child) : child);
  }
  return node;
}

const money = (n) => `$${n < 0.01 ? n.toFixed(5) : n.toFixed(4)}`;

/**
 * EssayLines.parse, from WrappedCardFace.swift: a lede plus "- " rows. A
 * caption with no bullet lines is one lede, which is how pre-0048 copy renders.
 */
function parseEssay(caption) {
  const lines = String(caption ?? "").split("\n").map((l) => l.trim()).filter(Boolean);
  const lede = [];
  const bullets = [];
  for (const line of lines) {
    if (line.startsWith("- ")) bullets.push(line.slice(2));
    else if (bullets.length === 0) lede.push(line);
    else bullets.push(line);
  }
  return { lede: lede.join(" "), bullets };
}

/** One wrapped card face. */
function cardFace(entry, copy, digest, archetype) {
  const kind = entry.kind;
  const title = kind === "archetype" ? "Your archetype" : (copy?.title ?? "");
  const face = el("div", { class: `wcard ${kind}` }, [
    el("div", { class: "kicker", text: title.toUpperCase() }),
  ]);

  if (kind === "essay") {
    const { lede, bullets } = parseEssay(copy?.caption);
    if (lede) face.append(el("div", { class: "lede", text: lede }));
    if (bullets.length) {
      face.append(el("ul", {}, bullets.map((b) => el("li", { text: b }))));
    }
  } else if (kind === "topApp") {
    face.append(el("div", { class: "big", text: String(entry.numbers?.[0] ?? "") }));
    face.append(el("div", { class: "caption", text: entry.app ?? "" }));
    face.append(el("div", { class: "caption", text: copy?.caption ?? "" }));
  } else if (kind === "clock") {
    face.append(el("div", {
      class: "big",
      text: entry.peakHour == null ? "" : twelveHourLabel(entry.peakHour),
    }));
    face.append(el("div", { class: "caption", text: copy?.caption ?? "" }));
  } else if (kind === "ownWords") {
    face.append(el("div", { class: "quote", text: `“${copy?.caption ?? ""}”` }));
  } else if (kind === "archetype") {
    face.append(el("div", { class: "big", text: archetype ?? "" }));
    face.append(el("div", { class: "caption", text: copy?.caption ?? "" }));
  }

  face.append(el("div", { class: "foot", text: `Attention Mirror · ${digest.weekEnding}` }));
  return face;
}

export function renderDeck(deck, digest) {
  return el("div", { class: "deck" }, deck.manifest.map((entry) =>
    cardFace(entry, deck.copy.find((c) => c.kind === entry.kind), digest, deck.archetype)));
}

export function renderProse(review) {
  const section = (heading, items) => items.length === 0 ? null : [
    el("h4", { text: heading }),
    el("ul", {}, items.map((i) => el("li", { text: i }))),
  ];
  return el("div", { class: "prose" }, [
    el("p", { text: review.headline }),
    ...(section("changed", review.changed ?? []) ?? []),
    ...(section("steady", review.steady ?? []) ?? []),
    el("h4", { text: "noticing" }),
    el("p", { text: review.noticing }),
  ]);
}

/**
 * The badge row. This is where the bench refuses to flatter: an incomplete deck
 * is what production calls a FAILED generation (0056), and saying so is more
 * useful than quietly filling the slot from the template the way the app used
 * to — which is exactly how a dead model path stayed invisible for a release.
 */
export function renderBadges(cell) {
  const badges = [];
  if (cell.deck === null && cell.review) {
    badges.push(el("span", {
      class: "badge fail",
      text: `production would fail · missing ${cell.missing.join(", ")}`,
      title: "CardDeck.build returns nil when a manifest slot is unfilled (0056)",
    }));
  }
  if (cell.lint) {
    for (const label of lintBadges(cell.lint)) {
      badges.push(el("span", { class: "badge warn", text: label }));
    }
    if (badges.length === 0) badges.push(el("span", { class: "badge ok", text: "clean" }));
  }
  if (cell.relaxedTo) {
    badges.push(el("span", {
      class: "badge warn",
      text: `relaxed ×${cell.relaxedTo}`,
      title: "the routing ladder had to give up a parameter to find an endpoint",
    }));
  }
  return el("div", { class: "badges" }, badges);
}

/** One feed cell, in whichever body mode is selected. */
export function renderCell(cell, { mode = "deck", onAction = () => {} } = {}) {
  const node = el("div", {
    class: `cell${cell.pinned ? " pinned" : ""}${cell.kept ? " kept" : ""}`,
    id: `cell-${cell.id}`,
  });

  node.append(el("div", { class: "cell-head" }, [
    el("span", { class: "model", text: cell.modelId }),
    el("span", {
      class: "meta",
      text: [cell.promptVersion, `t${cell.temperature}`, cell.datasetName,
             cell.round > 1 ? `#${cell.round}` : null].filter(Boolean).join(" · "),
    }),
  ]));

  const body = el("div", { class: "cell-body" });
  if (cell.status === "queued" || cell.status === "inflight") {
    body.append(el("div", {
      class: "status",
      text: cell.status === "queued" ? "queued" : "generating…",
    }));
  } else if (cell.status === "failed") {
    body.append(el("div", { class: "status failed", text: cell.error ?? "failed" }));
  } else if (cell.review) {
    body.append(renderBadges(cell));
    if (mode === "raw") {
      body.append(el("pre", { class: "raw", text: JSON.stringify(cell.review, null, 2) }));
    } else if (mode === "prose" || !cell.deck) {
      body.append(renderProse(cell.review));
      if (!cell.deck && cell.deckPreview) body.append(renderDeck(cell.deckPreview, cell.digest));
    } else {
      body.append(renderDeck(cell.deck, cell.digest));
    }
  }
  node.append(body);

  const foot = el("div", { class: "cell-foot" });
  if (cell.status === "complete" || cell.status === "incomplete") {
    foot.append(el("span", { text: `${cell.latencyMs}ms` }));
    foot.append(el("span", {
      text: `${cell.promptTokens}+${cell.completionTokens}` +
            (cell.reasoningTokens ? ` (${cell.reasoningTokens} think)` : ""),
    }));
    foot.append(el("span", {
      text: money(cell.costUSD) + (cell.costWasReported ? "" : " (est)"),
      title: cell.costWasReported
        ? "reported by OpenRouter"
        : "computed from catalog prices; OpenRouter did not report usage.cost",
    }));
  }
  for (const [label, action] of [["pin", "pin"], ["keep", "keep"],
                                 ["re-roll", "reroll"], ["copy", "copy"]]) {
    foot.append(el("button", {
      class: "ghost", type: "button", text: label,
      onclick: () => onAction(action, cell),
    }));
  }
  node.append(foot);
  return node;
}

/** The compact form used inside the matrix view. */
export function renderMatrixCell(cell) {
  if (!cell) return el("span", { class: "muted", text: "—" });
  if (cell.status === "failed") {
    return el("div", { class: "matrix-cell" }, [
      el("span", { class: "badge fail", text: "failed" }),
      el("span", { class: "nums", text: (cell.error ?? "").slice(0, 90) }),
    ]);
  }
  if (!cell.review) {
    return el("span", { class: "muted", text: cell.status });
  }
  const essay = (cell.review.cards ?? []).find((c) => c.kind === "essay");
  return el("div", { class: "matrix-cell" }, [
    el("span", { class: "title", text: essay?.title ?? cell.review.headline }),
    el("span", { text: cell.review.noticing }),
    cell.deck === null
      ? el("span", { class: "badge fail", text: "incomplete deck" })
      : null,
    el("span", {
      class: "nums",
      text: `${cell.latencyMs}ms · ${money(cell.costUSD)}`,
    }),
  ]);
}
