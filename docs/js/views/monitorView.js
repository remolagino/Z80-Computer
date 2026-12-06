/* ==========================================================================
   Z80 Homebrew Computer — Tab 2 View: Monitor v2 (OS & Shell)
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.views = ns.views || {};

  const COLOR_VARS = {
    cyan:    { bg: "var(--cyan-soft)",    border: "rgba(56, 189, 248, 0.35)",  fg: "var(--cyan)" },
    emerald: { bg: "var(--emerald-soft)", border: "rgba(52, 211, 153, 0.35)",  fg: "var(--emerald)" },
    violet:  { bg: "var(--violet-soft)",  border: "rgba(167, 139, 250, 0.35)", fg: "var(--violet)" }
  };

  function renderDriveCard(d) {
    const col = COLOR_VARS[d.color] || COLOR_VARS.cyan;
    const tags = d.tags.map(t => `<span class="tag ${d.color}">${t}</span>`).join("");
    return `<article class="info-card">
      <div class="card-header">
        <div class="picto-badge" style="--badge-bg:${col.bg};--badge-border:${col.border};color:${col.fg}">
          ${ns.getPicto(d.picto)}
        </div>
        <div>
          <h4 class="card-title">${d.title}</h4>
          <div class="card-sub">${d.sub}</div>
        </div>
      </div>
      <p>${d.desc}</p>
      <div class="tag-row">${tags}</div>
    </article>`;
  }

  ns.views.renderMonitor = function (container) {
    const bootHtml = ns.data.bootSteps.map(s => `
      <div class="step-card">
        <span class="step-num">${s.num}</span>
        <h4>${s.title}</h4>
        <p>${s.desc}</p>
      </div>`).join("");

    const drivesHtml = ns.data.drives.map(renderDriveCard).join("");

    const cmdRows = ns.data.commands.map(c => `
      <tr>
        <td class="mono-strong" style="color:var(--cyan)">${c.cmd}</td>
        <td><span class="tag amber">${c.group}</span></td>
        <td>${c.desc}</td>
      </tr>`).join("");

    const jtRows = ns.data.jumpTable.map(j => `
      <tr>
        <td class="mono-strong nowrap" style="color:var(--amber)">${j.range}</td>
        <td class="mono-strong nowrap">${j.group}</td>
        <td class="nowrap"><span class="tag emerald">${j.count}</span></td>
        <td>${j.desc}</td>
      </tr>`).join("");

    container.innerHTML = `
      <section class="hero-banner">
        <div>
          <h2>Monitor v2 — Resident ROM OS &amp; Interactive Shell</h2>
          <p>A 32 KB dual-bank Flash ROM operating environment that initializes the hardware, plays an animated MSX2 boot splash, provides a unified 3-drive shell (<code>A:</code>, <code>B:</code>, <code>C:</code>), loads up to 32 KB user binaries, and exposes 61 OS routines through a stable ROM Jump Table.</p>
        </div>
        <div class="hero-kpis">
          <div class="kpi-pill"><span class="kpi-val">32 KB</span><span class="kpi-lbl">Banks 0 &amp; 1</span></div>
          <div class="kpi-pill"><span class="kpi-val">3 Drives</span><span class="kpi-lbl">A: / B: / C:</span></div>
          <div class="kpi-pill"><span class="kpi-val">61 APIs</span><span class="kpi-lbl">0x3E00 Table</span></div>
          <div class="kpi-pill"><span class="kpi-val">32 KB</span><span class="kpi-lbl">Max .BIN Load</span></div>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--cyan);width:22px;height:22px;display:inline-flex">${ns.getPicto("terminal")}</span>
          <h3>Boot Sequence &amp; Unified Execution Flow</h3>
        </div>
        <p class="section-desc">How Monitor v2 transitions from cold power-on to the interactive shell, loads user programs from SerialFS or MicroSD into <code>0x4000..0xBFFF</code>, and safely restores <code>DI / IM 1 / Page 2</code> upon return.</p>
        <div class="schematic-card">
          <div class="schematic-viewport">${ns.schematics.monitorFlow()}</div>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--amber);width:22px;height:22px;display:inline-flex">${ns.getPicto("rom")}</span>
          <h3>Cold Boot Sequence (6 Stages)</h3>
        </div>
        <div class="step-list">${bootHtml}</div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--emerald);width:22px;height:22px;display:inline-flex">${ns.getPicto("sdcard")}</span>
          <h3>Unified Storage &amp; In-Circuit ROM Updates</h3>
        </div>
        <div class="grid-3">${drivesHtml}</div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--cyan);width:22px;height:22px;display:inline-flex">${ns.getPicto("terminal")}</span>
          <h3>Interactive Shell Command Reference</h3>
        </div>
        <p class="section-desc">Commands work symmetrically across <code>A:</code>, <code>B:</code>, and <code>C:</code> (including cross-drive streaming <code>cp A:tetris.bin C:</code>). Typing any unknown command automatically searches for <code>&lt;name&gt;.BIN</code> on the active drive.</p>
        <div class="data-table-wrap">
          <table class="data-table">
            <thead>
              <tr><th>Command</th><th>Category</th><th>Description</th></tr>
            </thead>
            <tbody>${cmdRows}</tbody>
          </table>
        </div>
      </section>

      <section class="section-block">
        <div class="section-head">
          <span style="color:var(--amber);width:22px;height:22px;display:inline-flex">${ns.getPicto("mmu")}</span>
          <h3>Fixed ROM Jump Table API (<code>0x3E00</code>)</h3>
        </div>
        <p class="section-desc">All RAM programs include <code>jumpTable.inc</code> to call Monitor v2's resident drivers directly — keeping binaries compact (1.8 KB – 8.7 KB) and binary-compatible across ROM updates.</p>
        <div class="data-table-wrap">
          <table class="data-table">
            <thead>
              <tr><th>Address Range</th><th>Subsystem</th><th>Entries</th><th>Key Routines</th></tr>
            </thead>
            <tbody>${jtRows}</tbody>
          </table>
        </div>
      </section>
    `;
  };
})(window.Z80Doc = window.Z80Doc || {});
