// Attention Mirror — toolbar popup (0033): "track this site" once the
// extension is enabled. Same capture inbox as the share sheet — the app
// ingests it on next foreground.

(async () => {
  const statusEl = document.getElementById("status");
  const show = (text) => {
    statusEl.textContent = text;
    statusEl.classList.remove("hidden");
  };

  const tabs = await browser.tabs.query({ active: true, currentWindow: true }).catch(() => []);
  const tabURL = tabs && tabs[0] && tabs[0].url;
  let url = null;
  try {
    url = new URL(tabURL);
  } catch {
    /* no usable URL (extension page, missing permission) */
  }
  if (!url || !/^https?:$/.test(url.protocol)) {
    document.getElementById("domain").disabled = true;
    document.getElementById("page").disabled = true;
    show("Open a website first, then tap the Attention Mirror button.");
    return;
  }

  const host = url.hostname.replace(/^www\./, "").toLowerCase();
  document.getElementById("title").textContent = `Track ${host}?`;

  async function capture(scope) {
    await browser.runtime
      .sendMessage({ kind: "capture", host, path: url.pathname, scope })
      .catch(() => null);
    show(`Saved. Open Attention Mirror to finish — ${host} starts prompting right away.`);
    document.getElementById("domain").disabled = true;
    document.getElementById("page").disabled = true;
  }

  document.getElementById("domain").addEventListener("click", () => capture("domain"));
  document.getElementById("page").addEventListener("click", () => capture("page"));

  // Chromium pairing (0034): Safari has the bundled native handler, so
  // sendNativeMessage exists and pairing stays hidden. On Chrome/Arc/Edge the
  // native side is the Mac app's localhost bridge — show the pairing field
  // until a ping over the bridge succeeds.
  if (!browser.runtime.sendNativeMessage) {
    const pairing = document.getElementById("pairing");
    const { bridgeToken } = await browser.storage.local.get("bridgeToken").catch(() => ({}));
    const paired = bridgeToken
      ? await browser.runtime.sendMessage({ kind: "ping" }).catch(() => null)
      : null;
    if (!(paired && paired.ok)) {
      pairing.classList.remove("hidden");
      document.getElementById("tagline").textContent =
        "Chrome will ask “why are you opening this?” before you browse it.";
    }
    document.getElementById("pair").addEventListener("click", async () => {
      const code = document.getElementById("pairCode").value.trim().toLowerCase();
      if (!code) return;
      await browser.storage.local.set({ bridgeToken: code });
      const reply = await browser.runtime.sendMessage({ kind: "ping" }).catch(() => null);
      if (reply && reply.ok) {
        pairing.classList.add("hidden");
        show("Connected — tracked sites and attempts now sync with the Mac app.");
        browser.runtime.sendMessage({ kind: "repull" }).catch(() => null);
      } else {
        show("Couldn't reach the Mac app. Is Attention Mirror running?");
      }
    });
  }
})();
