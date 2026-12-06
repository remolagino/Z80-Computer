/* ==========================================================================
   Z80 Homebrew Computer — Tab 1 View: Computer Architecture
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.views = ns.views || {};

  const COLOR_VARS = {
    cyan:    { bg: "var(--cyan-soft)",    border: "rgba(56, 189, 248, 0.35)",  fg: "var(--cyan)" },
    amber:   { bg: "var(--amber-soft)",   border: "rgba(251, 191, 36, 0.35)",  fg: "var(--amber)" },
    emerald: { bg: "var(--emerald-soft)", border: "rgba(52, 211, 153, 0.35)",  fg: "var(--emerald)" },
    rose:    { bg: "var(--rose-soft)",    border: "rgba(251, 113, 133, 0.35)", fg: "var(--rose)" },
    violet:  { bg: "var(--violet-soft)",  border: "rgba(167, 139, 250, 0.35)", fg: "var(--violet)" }
  };

  function renderCard(c) {
    const col = COLOR_VARS[c.color] || COLOR_VARS.cyan;
    const tagsHtml = c.tags.map(t => `<span class="tag ${c.color}">${t}</span>`).join("");
    return `<article class="info-card">
      <div class="card-header">
        <div class="picto-badge" style="--badge-bg:${col.bg};--badge-border:${col.border};color:${col.fg}">
          ${ns.getPicto(c.picto)}
        </div>
        <div>
          <h4 class="card-title">${c.title}</h4>
          <div class="card-sub">${c.sub}</div>
        </div>
      </div>
      <p>${c.desc}</p>
      <div class="tag-row">${tagsHtml}</div>
    </article>`;
  }

  function renderInspector(nodeKey) {
    const info = ns.data.archNodes[nodeKey] || ns.data.archNodes.cpu;
    return `<div class="inspector-icon" style="color:var(--cyan)">${ns.getPicto(info.picto)}</div>
      <div class="inspector-body">
        <h4>${info.title}</h4>
        <div class="inspector-meta">${info.meta}</div>
        <p>${info.desc}</p>
      </div>`;
  }

  ns.views.renderArchitecture = function (container) {
    const cardsHtml = ns.data.archCards.map(renderCard).join("");
    const portRows = ns.data.ioPorts.map(p => `
      <tr>
        <td class="mono-strong">${p.port}</td>
        <td class="mono-strong" style="color:var(--cyan)">${p.device}</td>
        <td>${p.role}</td>
      </tr>`).join("");

    container.innerHTML = `
      <section class="hero-banner">
        <div>
          <h2>MainBoard v2 — High-Level Functional Architecture</h2>
          <p>A scratch-built 10 MHz Z80 retro-modern computer uniting 1 MB of hardware-banked memory, MSX2 Yamaha V9938 graphics, dual FM + PSG sound synthesis, dual FAT16 MicroSD storage, and true hardware-vectored interrupts.</p>
        </div>
        <div class="hero-kpis">
          <div class="kpi-pill"><span class="kpi-val">10 MHz</span><span class="kpi-lbl">Z80 CMOS</span></div>
          <div class="kpi-pill"><span class="kpi-val">1 MB</span><span class="kpi-lbl">Flash + SRAM</span></div>
          <div class="kpi-pill"><span class="kpi-val">128 KB</span><span class="kpi-lbl">V9938 VRAM</span></div>
          <div class="kpi-pill"><span class="kpi-val">15 Ch</span><span class="kpi-lbl">FM + PSG Audio</span></div>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--cyan);width:22px;height:22px;display:inline-flex">${ns.getPicto("cpu")}</span>
          <h3>Interactive System Block Schematic</h3>
        </div>
        <p class="section-desc">All subsystems share the 16-bit Z80 Address Bus and 8-bit Data Bus. Click any hardware block below to inspect its functional role and ports.</p>
        <div class="schematic-card">
          <div class="schematic-toolbar">
            <span class="schematic-hint">▸ Click any block in the schematic to inspect it</span>
            <div class="schematic-legend">
              <span class="legend-dot" style="--dot-color:#38bdf8">CPU / Bus / Serial</span>
              <span class="legend-dot" style="--dot-color:#fbbf24">MMU &amp; Memory</span>
              <span class="legend-dot" style="--dot-color:#34d399">Video &amp; Storage</span>
              <span class="legend-dot" style="--dot-color:#fb7185">Audio &amp; IRQs</span>
            </div>
          </div>
          <div class="schematic-viewport" id="sys-schematic-vp">
            ${ns.schematics.systemBlock()}
          </div>
          <div class="inspector-box" id="arch-inspector">
            ${renderInspector("cpu")}
          </div>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--amber);width:22px;height:22px;display:inline-flex">${ns.getPicto("mmu")}</span>
          <h3>Core Hardware Subsystems</h3>
        </div>
        <div class="grid-3">${cardsHtml}</div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--emerald);width:22px;height:22px;display:inline-flex">${ns.getPicto("rom")}</span>
          <h3>64 KB Virtual Memory Map &amp; 74LS670 MMU Paging</h3>
        </div>
        <p class="section-desc">The Z80 addresses 64 KB at once across four 16 KB pages. Pages 1 &amp; 2 (<code>0x4000..0xBFFF</code>) are not rigidly split — they form a flexible <strong>32 KB user space</strong> that each program organizes as it sees fit: either as a single contiguous &gt;16 KB binary (like 24 KB <code>tetris.bin</code>), or with Page 2 dynamically bank-switched across any of the 64 physical Flash/SRAM banks via MMU ports <code>0x70..0x73</code>.</p>
        <div class="schematic-card">
          <div class="schematic-viewport">${ns.schematics.memoryMap()}</div>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--rose);width:22px;height:22px;display:inline-flex">${ns.getPicto("irq")}</span>
          <h3>Interrupt Architecture (IM 1 &amp; IM 2 Daisy-Chain)</h3>
        </div>
        <p class="section-desc">MainBoard v2 supports both Z80 interrupt modes: fast RAM-vectored <code>IM 1</code> for V9938 raster effects and hardware-prioritized <code>IM 2</code> across the Z80 CTC, SIO/2, and PIO chips.</p>
        <div class="schematic-card">
          <div class="schematic-viewport">${ns.schematics.interrupts()}</div>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--cyan);width:22px;height:22px;display:inline-flex">${ns.getPicto("wrench")}</span>
          <h3>I/O Port Address Map</h3>
        </div>
        <div class="data-table-wrap">
          <table class="data-table">
            <thead>
              <tr><th>I/O Port Range</th><th>Peripheral Chip</th><th>Functional Role</th></tr>
            </thead>
            <tbody>${portRows}</tbody>
          </table>
        </div>
      </section>
    `;

    // Bind interactive click handler on system schematic nodes
    const vp = container.querySelector("#sys-schematic-vp");
    const inspector = container.querySelector("#arch-inspector");
    vp.querySelectorAll(".svg-node").forEach(node => {
      node.addEventListener("click", () => {
        vp.querySelectorAll(".svg-node").forEach(n => n.classList.remove("selected"));
        node.classList.add("selected");
        inspector.innerHTML = renderInspector(node.getAttribute("data-node"));
      });
    });
  };
})(window.Z80Doc = window.Z80Doc || {});
