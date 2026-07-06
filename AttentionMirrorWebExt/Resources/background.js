// Attention Mirror — background (0033).
//
// Deliberately an MV2-style *event page* ("background.scripts", not
// "service_worker"): iOS permanently kills MV3 service workers ~30s after
// install (FB/forums 758346), while event-page listeners keep waking on
// messages. Assume this context dies constantly — no state lives here; it is
// a stateless relay between content scripts/popup and the native handler,
// which owns everything in the App Group.

// Relay every message to the native handler and hand the reply back to the
// sender. (Content scripts cannot call sendNativeMessage themselves.)
browser.runtime.onMessage.addListener((message) => {
  return browser.runtime.sendNativeMessage("application.id", message).catch(() => null);
});

// On (re)start, pull the tracked rules + active passes into extension storage
// so content scripts can check them synchronously at document_start.
function pullRules() {
  return browser.runtime
    .sendNativeMessage("application.id", { kind: "pullRules" })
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

// macOS only (0034): the app can *push* a nudge via
// SFSafariApplication.dispatchMessage — it arrives on the extension's native
// port. Re-pull rules when nudged. connectNative throws/no-ops on iOS and in
// Chromium (no registered host), so this degrades to pull-only silently.
try {
  const port = browser.runtime.connectNative("application.id");
  if (port && port.onMessage) {
    port.onMessage.addListener((msg) => {
      if (msg && msg.name === "rulesChanged") pullRules();
    });
    if (port.onDisconnect) port.onDisconnect.addListener(() => {});
  }
} catch (e) {
  // Not available on this platform — pull-on-wake remains the transport.
}
