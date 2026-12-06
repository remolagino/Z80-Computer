/* ==========================================================================
   Z80 Homebrew Computer — Tab 3 View: Programs & Games
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.views = ns.views || {};

  const CATEGORIES = [
    { id: "all",      label: "All Programs" },
    { id: "games",    label: "Arcade Games" },
    { id: "demos",    label: "Demoscene & IRQ" },
    { id: "audio",    label: "Audio & Synth" },
    { id: "graphics", label: "Graphics & VDP" },
    { id: "tools",    label: "System Tools" }
  ];

  const COLOR_VARS = {
    cyan:    { bg: "var(--cyan-soft)",    border: "rgba(56, 189, 248, 0.35)",  fg: "var(--cyan)" },
    amber:   { bg: "var(--amber-soft)",   border: "rgba(251, 191, 36, 0.35)",  fg: "var(--amber)" },
    emerald: { bg: "var(--emerald-soft)", border: "rgba(52, 211, 153, 0.35)",  fg: "var(--emerald)" },
    rose:    { bg: "var(--rose-soft)",    border: "rgba(251, 113, 133, 0.35)", fg: "var(--rose)" },
    violet:  { bg: "var(--violet-soft)",  border: "rgba(167, 139, 250, 0.35)", fg: "var(--violet)" }
  };

  function renderProgramCard(p) {
    const col = COLOR_VARS[p.color] || COLOR_VARS.cyan;
    const tags = p.tags.map(t => `<span class="tag ${p.color}">${t}</span>`).join("");
    return `<article class="info-card" data-category="${p.category}">
      <div class="card-header">
        <div class="picto-badge" style="--badge-bg:${col.bg};--badge-border:${col.border};color:${col.fg}">
          ${ns.getPicto(p.picto)}
        </div>
        <div style="flex:1;min-width:0">
          <h4 class="card-title">${p.name}</h4>
          <div class="card-sub">${p.binary} • ${p.size}</div>
        </div>
      </div>
      <p>${p.desc}</p>
      <div class="prog-controls">${p.controls}</div>
      <div class="tag-row">${tags}</div>
    </article>`;
  }

  ns.views.renderPrograms = function (container) {
    let activeFilter = "all";

    const filtersHtml = CATEGORIES.map(cat =>
      `<button class="filter-pill ${cat.id === "all" ? "active" : ""}" data-filter="${cat.id}">${cat.label}</button>`
    ).join("");

    container.innerHTML = `
      <section class="hero-banner">
        <div>
          <h2>Software Library — Games, Demos, Audio &amp; Tools</h2>
          <p>Every program below is written in pure Z80 assembly (<code>sjasmplus</code>), links cleanly against Monitor v2's <code>0x3E00</code> Jump Table, runs from either <code>A:</code> (SerialFS) or <code>B:/C:</code> (MicroSD), and returns cleanly to the shell on exit.</p>
        </div>
        <div class="hero-kpis">
          <div class="kpi-pill"><span class="kpi-val">${ns.data.programs.length}</span><span class="kpi-lbl">Validated Apps</span></div>
          <div class="kpi-pill"><span class="kpi-val">50 FPS</span><span class="kpi-lbl">PAL VSync</span></div>
          <div class="kpi-pill"><span class="kpi-val">IM 1 &amp; 2</span><span class="kpi-lbl">Real-Time IRQ</span></div>
        </div>
      </section>

      <section class="section-block">
        <div class="filter-bar" id="prog-filters">${filtersHtml}</div>
        <div class="grid-3" id="prog-grid"></div>
      </section>
    `;

    const grid = container.querySelector("#prog-grid");
    const filterBar = container.querySelector("#prog-filters");

    function updateGrid() {
      const items = activeFilter === "all"
        ? ns.data.programs
        : ns.data.programs.filter(p => p.category === activeFilter);
      grid.innerHTML = items.map(renderProgramCard).join("");
    }

    filterBar.querySelectorAll(".filter-pill").forEach(btn => {
      btn.addEventListener("click", () => {
        activeFilter = btn.getAttribute("data-filter");
        filterBar.querySelectorAll(".filter-pill").forEach(b => b.classList.remove("active"));
        btn.classList.add("active");
        updateGrid();
      });
    });

    updateGrid();
  };
})(window.Z80Doc = window.Z80Doc || {});
