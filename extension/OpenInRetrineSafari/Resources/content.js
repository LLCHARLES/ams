(() => {
  const host = document.createElement("div");
  const shadow = host.attachShadow({ mode: "closed" });
  const style = document.createElement("style");
  style.textContent = `
    :host {
      all: initial !important;
      display: inline-flex !important;
      position: fixed !important;
      right: calc(env(safe-area-inset-right) + 8px) !important;
      bottom: calc(env(safe-area-inset-bottom) + 8px) !important;
      z-index: 2147483647 !important;
      border-radius: 20px !important;
      background: #173c31 !important;
    }
    button {
      appearance: none; border: 0; border-radius: 20px; background: transparent;
      color: white; font: 600 14px system-ui; min-height: 36px; padding: 0 10px; cursor: pointer;
    }
    button:focus-visible { outline: 2px solid white; outline-offset: -3px; }
  `;
  const button = document.createElement("button");
  button.type = "button";
  button.textContent = browser.i18n.getMessage("open");
  button.addEventListener("click", event => {
    const destination = retrineDestination(location.href);
    if (event.isTrusted && destination) location.assign(destination);
  });

  let dismissed = null;
  const close = document.createElement("button");
  close.type = "button";
  close.textContent = "×";
  close.setAttribute("aria-label", browser.i18n.getMessage("dismiss"));
  close.addEventListener("click", () => {
    dismissed = retrineDestination(location.href);
    host.remove();
  });
  shadow.append(style, button, close);

  function updateButton(current) {
    if (current && dismissed !== current) dismissed = null;
    if (!current || dismissed) host.remove();
    else if (!host.isConnected) document.body?.append(host);
  }
  const storageKey = "retrine.autoOpen.v1";
  const maxAttemptsStored = 64;
  let storageDisabled = false;
  function attemptAutoOpen(match) {
    if (!match?.autoOpen || storageDisabled || window.top !== window || document.visibilityState === "hidden") return;
    try {
      const attempts = JSON.parse(sessionStorage.getItem(storageKey) ?? "[]");
      if (!Array.isArray(attempts) || attempts.length >= maxAttemptsStored || attempts.includes(match.destination)) return;
      attempts.push(match.destination);
      sessionStorage.setItem(storageKey, JSON.stringify(attempts));
    } catch {
      storageDisabled = true;
      return; // Without a durable attempt record, a reload could trigger another handoff.
    }
    try {
      location.assign(match.destination);
    } catch {
      // Safari can deny an automatic navigation; the button remains available.
    }
  }
  let lastURL;
  function update() {
    lastURL = location.href;
    const match = retrineMatch(lastURL);
    updateButton(match?.destination);
    attemptAutoOpen(match);
  }
  document.addEventListener("DOMContentLoaded", update, { once: true });
  window.addEventListener("popstate", update);
  if (window.navigation) {
    document.addEventListener("visibilitychange", update);
    window.addEventListener("pageshow", update);
    window.navigation.addEventListener("currententrychange", update);
    update();
  } else {
    let poll, pageHidden = false;
    function refresh() {
      if (pageHidden || document.visibilityState === "hidden") {
        clearInterval(poll);
        poll = undefined;
        return;
      }
      if (poll === undefined) poll = setInterval(() => {
        if (location.href !== lastURL) update();
      }, 250);
      update();
    }
    window.addEventListener("pagehide", () => { pageHidden = true; refresh(); });
    window.addEventListener("pageshow", () => { pageHidden = false; refresh(); });
    document.addEventListener("visibilitychange", refresh);
    refresh();
  }
})();
