// Attention Mirror — background (0033/0034).
//
// Deliberately an MV2-style *event page* ("background.scripts", not
// "service_worker") in the Safari builds: iOS permanently kills MV3 service
// workers ~30s after install (FB/forums 758346), while event-page listeners
// keep waking on messages. The Chrome build (scripts/webext-build) emits a
// service_worker manifest over this same file. Assume this context dies
// constantly — no state lives here; it is a stateless relay between content
// scripts/popup and the native side, which owns everything in the App Group.
//
// Native transport, in fallback order (0034):
//   1. sendNativeMessage — Safari (iOS + macOS): the bundled handler.
//   2. localhost WebSocket — Chromium (Chrome/Arc/Edge): the Mac app's
//      LocalBridgeServer on 127.0.0.1, gated by a pairing token.
//   3. nothing — extension-only mode; content.js prompts from storage.local.

const BRIDGE_PORT = 48620;

function overBridge(message) {
  return new Promise((resolve) => {
    let settled = false;
    const done = (value) => {
      if (!settled) {
        settled = true;
        resolve(value);
      }
    };
    browser.storage.local
      .get("bridgeToken")
      .then(({ bridgeToken }) => {
        if (!bridgeToken) return done(null); // unpaired — extension-only mode
        const ws = new WebSocket(`ws://127.0.0.1:${BRIDGE_PORT}/`);
        const timer = setTimeout(() => {
          try { ws.close(); } catch (e) { /* already dead */ }
          done(null);
        }, 1500);
        ws.onopen = () => ws.send(JSON.stringify({ token: bridgeToken, ...message }));
        ws.onmessage = (event) => {
          clearTimeout(timer);
          try { done(JSON.parse(event.data)); } catch (e) { done(null); }
          ws.close();
        };
        ws.onerror = () => {
          clearTimeout(timer);
          done(null); // app not running — degrade silently
        };
      })
      .catch(() => done(null));
  });
}

async function toNative(message) {
  if (browser.runtime.sendNativeMessage) {
    try {
      const reply = await browser.runtime.sendNativeMessage("application.id", message);
      if (reply !== undefined && reply !== null) return reply;
    } catch (e) {
      /* no native host on this browser — try the bridge */
    }
  }
  return overBridge(message);
}

// Relay every message to the native side and hand the reply back to the
// sender. (Content scripts cannot call sendNativeMessage themselves.)
// Callback style, NOT a returned promise: Chrome MV3 ignores promise returns
// from onMessage listeners — sendResponse + `return true` works everywhere.
browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
  const job = message && message.kind === "repull"
    ? pullRules().then(() => ({ ok: true }))   // popup after pairing (0034)
    : toNative(message);
  Promise.resolve(job).then(
    (reply) => sendResponse(reply == null ? null : reply),
    () => sendResponse(null)
  );
  return true; // keep the channel open for the async reply
});

// On (re)start, pull the tracked rules + active passes into extension storage
// so content scripts can check them synchronously at document_start.
function pullRules() {
  return toNative({ kind: "pullRules" })
    .then((reply) => {
      if (reply && Array.isArray(reply.rules)) {
        return browser.storage.local.set({
          rules: reply.rules,
          passes: reply.passes || {},
        });
      }
    })
    .catch(() => {});
}
pullRules();

// macOS Safari only (0034): the app can *push* a nudge via
// SFSafariApplication.dispatchMessage — it arrives on the extension's native
// port. Re-pull rules when nudged. connectNative throws/no-ops on iOS and in
// Chromium (no registered host), so this degrades to pull-only silently.
try {
  const port = browser.runtime.connectNative("application.id");
  if (port && port.onMessage) {
    port.onMessage.addListener((msg) => {
      if (msg && (msg.name === "rulesChanged" || msg.kind === "rulesChanged")) pullRules();
    });
    if (port.onDisconnect) port.onDisconnect.addListener(() => {});
  }
} catch (e) {
  // Not available on this platform — pull-on-wake remains the transport.
}
