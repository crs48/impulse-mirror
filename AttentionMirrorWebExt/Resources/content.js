// Attention Mirror — content script (0033, slimmed 0054: no time-on-site).
//
// Injected at document_start on granted sites. Interception lives HERE (not in
// webNavigation listeners) because on iOS the background context is usually
// dead — content scripts inject regardless. Flow:
//
//   match rule → grace check (local, then native) → interstitial
//     "Reflect in Attention Mirror" → deep link (the user tap iOS requires)
//     "Proceed" → grant pass, reveal page
//     "Put it down" → bounce-stamp and back out

(() => {
  "use strict";
  if (window.top !== window) return; // frames don't prompt or count

  const now = () => Date.now() / 1000;

  const host = location.hostname.replace(/^www\./, "").toLowerCase();
  const path = location.pathname;

  function matchRule(rules) {
    for (const rule of rules || []) {
      const hostHit = host === rule.host || host.endsWith("." + rule.host);
      if (!hostHit) continue;
      if (rule.scope === "page") {
        if (path === rule.path) return rule;
      } else {
        return rule;
      }
    }
    return null;
  }

  function passActive(passes, ruleId) {
    const until = passes && passes[ruleId];
    const epoch = typeof until === "object" ? until.until : until;
    return typeof epoch === "number" && epoch > now();
  }

  async function localGrace(ruleId) {
    const { passes = {}, bounces = {} } = await browser.storage.local.get(["passes", "bounces"]);
    return passActive(passes, ruleId) || passActive(bounces, ruleId);
  }

  async function grantLocalPass(rule) {
    const { passes = {} } = await browser.storage.local.get("passes");
    passes[rule.id] = now() + (rule.passMinutes || 10) * 60;
    await browser.storage.local.set({ passes });
  }

  async function stampLocalBounce(rule) {
    const { bounces = {} } = await browser.storage.local.get("bounces");
    bounces[rule.id] = now() + 60;
    await browser.storage.local.set({ bounces });
  }

  // Background may be dead mid-flight; a failed relay must never break the page.
  function native(message) {
    return browser.runtime.sendMessage(message).catch(() => null);
  }

  // ---------------------------------------------------------- interstitial --

  let overlayHost = null;

  function showInterstitial(rule) {
    // Closed shadow root so page CSS/JS can't restyle or reach in; the page
    // itself keeps loading underneath, hidden until a choice is made.
    overlayHost = document.createElement("attention-mirror-overlay");
    const root = overlayHost.attachShadow({ mode: "closed" });
    root.innerHTML = `
      <style>
        .scrim {
          position: fixed; inset: 0; z-index: 2147483647;
          background: rgba(18, 18, 22, 0.98); color: #fff;
          display: flex; align-items: center; justify-content: center;
          font-family: -apple-system, system-ui, sans-serif;
          -webkit-font-smoothing: antialiased;
        }
        .card { max-width: 320px; padding: 32px 24px; text-align: center; }
        .glyph { font-size: 40px; margin-bottom: 12px; }
        h1 { font-size: 22px; font-weight: 700; margin: 0 0 6px; }
        p  { font-size: 15px; color: rgba(255,255,255,0.65); margin: 0 0 28px; }
        button {
          display: block; width: 100%; box-sizing: border-box;
          border: 0; border-radius: 14px; padding: 14px 16px; margin: 10px 0 0;
          font-size: 16px; font-weight: 600; cursor: pointer;
        }
        .reflect { background: #5e5ce6; color: #fff; }
        .proceed { background: rgba(255,255,255,0.14); color: #fff; }
        .putdown { background: transparent; color: rgba(255,255,255,0.55); font-weight: 500; }
      </style>
      <div class="scrim"><div class="card">
        <div class="glyph">&#x1FA9E;</div>
        <h1>Why are you opening ${rule.host}?</h1>
        <p>Take a breath. This site is on your tracked list.</p>
        <button class="reflect">Reflect in Attention Mirror</button>
        <button class="proceed">Proceed to ${rule.host}</button>
        <button class="putdown">Put it down</button>
      </div></div>`;

    root.querySelector(".reflect").addEventListener("click", () => {
      // The user tap IS the gesture iOS requires to open another app. The app
      // grants the pass when the reflection resolves; returning here, the
      // visibility re-check below lifts the overlay.
      const url = encodeURIComponent(location.href);
      location.href = `attentionmirror://reflect?webTarget=${rule.id}&url=${url}`;
    });
    root.querySelector(".proceed").addEventListener("click", async () => {
      await grantLocalPass(rule);
      native({ kind: "proceed", ruleId: rule.id, passMinutes: rule.passMinutes || 10 });
      removeOverlay();
    });
    root.querySelector(".putdown").addEventListener("click", async () => {
      await stampLocalBounce(rule);
      native({ kind: "putdown", ruleId: rule.id });
      if (history.length > 1) history.back();
      else location.href = "about:blank";
    });

    document.documentElement.appendChild(overlayHost);
    document.documentElement.style.overflow = "hidden";

    // Coming back from the app (no page reload): if the in-app reflection
    // granted a pass, lift the overlay on the next visibility change.
    document.addEventListener("visibilitychange", async () => {
      if (document.hidden || !overlayHost) return;
      const reply = await native({ kind: "checkPass", ruleId: rule.id });
      if (reply && typeof reply.passUntil === "number" && reply.passUntil > now()) {
        await grantLocalPass(rule);
        removeOverlay();
      }
    });
  }

  function removeOverlay() {
    if (!overlayHost) return;
    overlayHost.remove();
    overlayHost = null;
    document.documentElement.style.overflow = "";
  }

  // ----------------------------------------------------------------- main --

  (async () => {
    const { rules = [] } = await browser.storage.local.get("rules");
    let rule = matchRule(rules);

    // Cold storage (fresh install, cleared data): ask the native side once.
    if (!rule && rules.length === 0) {
      const reply = await native({ kind: "pullRules" });
      if (reply && Array.isArray(reply.rules)) {
        await browser.storage.local.set({ rules: reply.rules, passes: reply.passes || {} });
        rule = matchRule(reply.rules);
      }
    }
    if (!rule) return;

    if (await localGrace(rule.id)) return;
    // The app (or another tab/device moment) may have granted a pass the local
    // copy hasn't seen — one native round trip before interrupting.
    const reply = await native({ kind: "checkPass", ruleId: rule.id });
    if (reply && typeof reply.passUntil === "number" && reply.passUntil > now()) {
      await grantLocalPass(rule);
      return;
    }
    showInterstitial(rule);
  })();
})();
