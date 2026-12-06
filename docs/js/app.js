/* ==========================================================================
   Z80 Homebrew Computer — Tab Router & Application Bootstrap
   ========================================================================== */

(function (ns) {
  "use strict";

  function initTabs() {
    const buttons = document.querySelectorAll(".tab-btn");
    const panels = document.querySelectorAll(".tab-panel");

    function activate(tabId) {
      buttons.forEach(btn => {
        const isMatch = btn.getAttribute("data-tab") === tabId;
        btn.classList.toggle("active", isMatch);
        btn.setAttribute("aria-selected", isMatch ? "true" : "false");
      });
      panels.forEach(panel => {
        panel.classList.toggle("active", panel.id === "tab-" + tabId);
      });
      if (window.location.hash !== "#" + tabId) {
        history.replaceState(null, "", "#" + tabId);
      }
    }

    buttons.forEach(btn => {
      btn.addEventListener("click", () => activate(btn.getAttribute("data-tab")));
    });

    const initialHash = window.location.hash.replace("#", "");
    const valid = ["architecture", "monitor", "programs"];
    activate(valid.includes(initialHash) ? initialHash : "architecture");
  }

  function injectHeaderPictos() {
    const brandIcon = document.getElementById("brand-picto");
    if (brandIcon) brandIcon.innerHTML = ns.getPicto("cpu");

    document.querySelectorAll("[data-picto]").forEach(el => {
      el.innerHTML = ns.getPicto(el.getAttribute("data-picto"));
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    injectHeaderPictos();
    ns.views.renderArchitecture(document.getElementById("tab-architecture"));
    ns.views.renderMonitor(document.getElementById("tab-monitor"));
    ns.views.renderPrograms(document.getElementById("tab-programs"));
    initTabs();
  });
})(window.Z80Doc = window.Z80Doc || {});
