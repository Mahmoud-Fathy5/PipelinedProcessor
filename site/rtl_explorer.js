/* Tab 2: Interactive Synthesized RTL Explorer powered by d3-hwschematic@0.1.6. */
(function () {
  "use strict";

  const CATEGORY_ORDER = [
    { key: "top", label: "Top Level" },
    { key: "stages", label: "Pipeline Stages (6)" },
    { key: "registers", label: "Pipeline Registers (6)" },
    { key: "units", label: "Core & Control Units (11)" },
  ];

  function esc(str) {
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  let manifest = null;
  let hwSchematic = null;
  let svgD3 = null;
  let zoomBehavior = null;
  let currentUnitId = "processor";
  let currentGraph = null;
  let initialized = false;
  let pendingShow = false;
  let selectedItem = null; // { kind: "node"|"net", id, name, ... }
  let rebindTimer = null;

  function setLoading(show, msg) {
    const el = document.getElementById("rtl-loading");
    if (!el) return;
    el.classList.toggle("hidden", !show);
    if (msg) {
      const span = el.querySelector("span");
      if (span) span.textContent = msg;
    }
  }

  function setBanner(text, kind) {
    const el = document.getElementById("rtl-banner");
    if (!el) return;
    if (!text) { el.classList.add("hidden"); el.textContent = ""; return; }
    el.className = `rtl-banner ${kind || ""}`;
    el.innerHTML = text;
  }

  function renderSidebar(filterText) {
    if (!manifest) return;
    const q = (filterText || "").trim().toLowerCase();
    const listEl = document.getElementById("rtl-unit-list");
    const countEl = document.getElementById("rtl-unit-count");
    if (countEl) countEl.textContent = String(manifest.units.length);

    let html = "";
    for (const cat of CATEGORY_ORDER) {
      const items = manifest.units.filter(
        (u) => u.category === cat.key && (!q || u.id.toLowerCase().includes(q) || u.description.toLowerCase().includes(q))
      );
      if (!items.length) continue;
      html += `<div class="rtl-unit-group"><div class="rtl-unit-group-title">${esc(cat.label)}</div>`;
      for (const u of items) {
        const active = u.id === currentUnitId ? "active" : "";
        html += `
          <button class="list-item ${active}" data-unit="${esc(u.id)}">
            <div class="li-top">
              <span class="mono">${esc(u.id)}</span>
              <span class="pill">${esc(u.stage)}</span>
            </div>
            <div class="li-sub">${u.stats ? `${u.stats.ports}p · ${u.stats.cells}c · ${u.stats.nets}n` : esc(u.vhdlFile)}</div>
          </button>
        `;
      }
      html += `</div>`;
    }
    listEl.innerHTML = html || `<div class="muted" style="padding:12px;">No matching entities.</div>`;
    listEl.querySelectorAll(".list-item").forEach((btn) => {
      btn.addEventListener("click", () => selectUnit(btn.dataset.unit));
    });
  }

  function renderInspector(unitMeta) {
    document.getElementById("rtl-insp-name").textContent = unitMeta.title;
    document.getElementById("rtl-insp-file").textContent = unitMeta.vhdlFile;
    document.getElementById("rtl-unit-title").textContent = unitMeta.id;
    document.getElementById("rtl-unit-stage").textContent = unitMeta.stage;

    const st = unitMeta.stats || {};
    const breakdown = st.cellBreakdown
      ? Object.entries(st.cellBreakdown).map(([k, v]) => `<li><span class="mono">${esc(k)}</span>: <strong>${v}</strong></li>`).join("")
      : `<li class="muted">No cell breakdown</li>`;

    const childrenBtns = [...(st.submodules || []), ...(st.blackboxes || [])]
      .filter((id) => manifest && manifest.units.some((u) => u.id === id))
      .map((id) => `<button class="jump-btn" data-jump="${esc(id)}">${esc(id)} →</button>`)
      .join("");

    const portsHtml = (unitMeta.ports || []).slice(0, 40).map((p) =>
      `<tr><td class="mono">${esc(p.name)}</td><td><span class="sig-val ${p.direction === "input" ? "info" : "hi"}">${esc(p.direction)}</span></td><td class="mono">${p.width}b</td></tr>`
    ).join("");

    const bodyEl = document.getElementById("rtl-insp-body");
    bodyEl.innerHTML = `
      <div id="rtl-selected-card" class="rtl-selected-card hidden"></div>
      <p style="margin:0;color:var(--text);">${esc(unitMeta.description)}</p>
      <div class="kv-grid">
        <div class="kv-box"><div class="k">Ports</div><div class="v">${st.ports ?? "-"}</div></div>
        <div class="kv-box"><div class="k">Cells</div><div class="v">${st.cells ?? "-"}</div></div>
        <div class="kv-box"><div class="k">Nets</div><div class="v">${st.nets ?? "-"}</div></div>
        <div class="kv-box"><div class="k">Edges</div><div class="v">${st.edges ?? "-"}</div></div>
      </div>
      ${childrenBtns ? `<div class="insp-section"><h4>Open Child Units</h4><div>${childrenBtns}</div></div>` : ""}
      <div class="insp-section"><h4>Cell Breakdown</h4><ul class="insp-list">${breakdown}</ul></div>
      ${portsHtml ? `
        <div class="insp-section">
          <h4>Entity Ports (${unitMeta.ports.length})</h4>
          <table class="sig-table"><thead><tr><th>Name</th><th>Dir</th><th>W</th></tr></thead><tbody>${portsHtml}</tbody></table>
        </div>` : ""}
    `;
    bodyEl.querySelectorAll("[data-jump]").forEach((btn) => {
      btn.addEventListener("click", () => selectUnit(btn.dataset.jump));
    });
    renderSelectedCard();
  }

  function hasExpandableSubmodules(node, isRoot = true) {
    if (!node) return false;
    if (!isRoot && ((node._children && node._children.length) || (node.children && node.children.length))) {
      return true;
    }
    const kids = node.children || node._children || [];
    return kids.some((k) => hasExpandableSubmodules(k, false));
  }

  function updateExpandButtons() {
    const expBtn = document.getElementById("rtl-expand-all");
    const colBtn = document.getElementById("rtl-collapse-all");
    if (!expBtn || !colBtn) return;
    const hasSubs = hasExpandableSubmodules(currentGraph, true);
    expBtn.disabled = !hasSubs;
    colBtn.disabled = !hasSubs;
    expBtn.title = hasSubs ? "Expand all submodules inline" : "No nested submodules in this leaf entity";
    colBtn.title = hasSubs ? "Collapse all submodules" : "No nested submodules in this leaf entity";
  }

  function clearSelection() {
    selectedItem = null;
    if (svgD3) {
      svgD3.selectAll(".rtl-focus-dim").classed("rtl-focus-dim", false);
      svgD3.selectAll(".rtl-focus-node").classed("rtl-focus-node", false);
      svgD3.selectAll(".rtl-focus-link").classed("rtl-focus-link", false);
      svgD3.selectAll(".link-selected").classed("link-selected", false);
    }
    renderSelectedCard();
  }

  function getEdgeLabel(d) {
    return (
      (d && d.hwMeta && (d.hwMeta.name || (d.hwMeta.parent && d.hwMeta.parent.hwMeta && d.hwMeta.parent.hwMeta.name))) ||
      ""
    );
  }

  function edgeTouchesNode(d, nodeId) {
    if (!d || !nodeId) return false;
    const p = d.hwMeta && d.hwMeta.parent ? d.hwMeta.parent : d;
    if (p.source === nodeId || p.target === nodeId) return true;
    if (Array.isArray(p.sources) && p.sources.some((s) => s && s[0] === nodeId)) return true;
    if (Array.isArray(p.targets) && p.targets.some((t) => t && t[0] === nodeId)) return true;
    if (Array.isArray(d.sources) && d.sources.some((s) => s && s.includes(nodeId))) return true;
    if (Array.isArray(d.targets) && d.targets.some((t) => t && t.includes(nodeId))) return true;
    return false;
  }

  function focusNetByName(netName) {
    if (!svgD3 || !netName) return;
    const q = netName.trim().toLowerCase();
    svgD3.selectAll(".rtl-focus-dim").classed("rtl-focus-dim", false);
    svgD3.selectAll(".rtl-focus-node").classed("rtl-focus-node", false);
    svgD3.selectAll(".rtl-focus-link").classed("rtl-focus-link", false);
    svgD3.selectAll(".link").each(function (d) {
      const match = getEdgeLabel(d).toLowerCase() === q;
      window.d3.select(this).classed("rtl-focus-link", match).classed("rtl-focus-dim", !match);
    });
    selectedItem = { kind: "net", name: netName, body: ["Click any wire or chip to trace another net."] };
    renderSelectedCard();
  }

  function focusNode(d) {
    if (!svgD3 || !d) return;
    const nodeId = d.id;
    const hm = d.hwMeta || {};
    const connectedNets = [];
    const seenNets = new Set();

    svgD3.selectAll(".node, .node-operator, .node-external-port").each(function (nd) {
      const isSelf = nd && nd.id === nodeId;
      window.d3.select(this).classed("rtl-focus-node", isSelf).classed("rtl-focus-dim", !isSelf);
    });

    svgD3.selectAll(".link").each(function (ld) {
      const touches = edgeTouchesNode(ld, nodeId);
      window.d3.select(this).classed("rtl-focus-link", touches).classed("rtl-focus-dim", !touches);
      if (touches) {
        const lbl = getEdgeLabel(ld);
        if (lbl && !seenNets.has(lbl)) {
          seenNets.add(lbl);
          connectedNets.push(lbl);
        }
      }
    });

    const kindLabel = hm.isExternalPort
      ? "External Port"
      : hm.cssClass === "node-memory" || hm.cssClass === "node-regfile" || hm.cssClass === "node-blackbox"
        ? "Blackbox Module"
        : hm.cssClass === "node-submodule"
          ? "Submodule (clicked to toggle inline)"
          : hm.cls === "Operator"
            ? "Operator / Gate"
            : hm.cls === "Register"
              ? "Register / FF"
              : hm.cls || "Block";

    const portNames = (d.ports || []).map((p) => `${p.direction === "OUTPUT" ? "→" : "←"} ${(p.hwMeta && p.hwMeta.name) || p.id}`);
    selectedItem = {
      kind: "node",
      kindLabel,
      name: hm.name || hm.cls || nodeId,
      unitRef: hm.unitRef && manifest && manifest.units.some((u) => u.id === hm.unitRef) ? hm.unitRef : null,
      body: Array.isArray(hm.bodyText) ? hm.bodyText : [],
      ports: portNames,
      nets: connectedNets,
    };
    renderSelectedCard();
  }

  function renderSelectedCard() {
    const card = document.getElementById("rtl-selected-card");
    if (!card) return;
    if (!selectedItem) {
      card.classList.add("hidden");
      card.innerHTML = "";
      return;
    }
    card.classList.remove("hidden");
    if (selectedItem.kind === "net") {
      card.innerHTML = `
        <div class="rtl-sel-head">
          <div>
            <div class="rtl-sel-kind">Traced Net</div>
            <div class="rtl-sel-title">${esc(selectedItem.name)}</div>
          </div>
          <button class="tool-btn" type="button" data-rtl-clear>Clear</button>
        </div>
        <div class="muted" style="font-size:11px;">All segments matching this net are highlighted in the schematic.</div>
      `;
    } else {
      const bodyHtml = selectedItem.body.length
        ? `<div class="muted" style="font-size:11px;">${selectedItem.body.map(esc).join(" · ")}</div>`
        : "";
      const netsHtml = selectedItem.nets.length
        ? `<div class="rtl-sel-nets">${selectedItem.nets.slice(0, 24).map((n) => `<button type="button" class="rtl-net-chip" data-rtl-net="${esc(n)}">${esc(n)}</button>`).join("")}</div>`
        : (selectedItem.ports.length ? `<div class="muted" style="font-size:10.5px;">${selectedItem.ports.slice(0, 12).map(esc).join(" · ")}</div>` : "");
      const jumpHtml = selectedItem.unitRef
        ? `<button class="tool-btn primary" type="button" data-rtl-open="${esc(selectedItem.unitRef)}">Open ${esc(selectedItem.unitRef)} Schematic →</button>`
        : "";
      card.innerHTML = `
        <div class="rtl-sel-head">
          <div>
            <div class="rtl-sel-kind">${esc(selectedItem.kindLabel)}</div>
            <div class="rtl-sel-title">${esc(selectedItem.name)}</div>
          </div>
          <button class="tool-btn" type="button" data-rtl-clear>Clear</button>
        </div>
        ${bodyHtml}
        ${netsHtml}
        <div class="rtl-sel-actions">${jumpHtml}</div>
      `;
    }
    const clr = card.querySelector("[data-rtl-clear]");
    if (clr) clr.addEventListener("click", clearSelection);
    const op = card.querySelector("[data-rtl-open]");
    if (op) op.addEventListener("click", () => selectUnit(op.dataset.rtlOpen));
    card.querySelectorAll("[data-rtl-net]").forEach((btn) => {
      btn.addEventListener("click", () => focusNetByName(btn.dataset.rtlNet));
    });
  }

  function bindInteractiveHandlers() {
    if (!svgD3) return;
    svgD3.selectAll(".node, .node-operator, .node-external-port").on("click.rtlInsp", function (event, d) {
      const elNode = window.d3.select(this);
      // Let d3-hwschematic handle inline expand/collapse on submodules, then re-bind after relayout
      if (elNode.classed("node-submodule")) {
        selectedItem = {
          kind: "node",
          kindLabel: "Submodule (toggling inline)",
          name: (d && d.hwMeta && d.hwMeta.name) || "submodule",
          unitRef: d && d.hwMeta && d.hwMeta.unitRef && manifest && manifest.units.some((u) => u.id === d.hwMeta.unitRef) ? d.hwMeta.unitRef : null,
          body: ["Click again to toggle inline expansion, or open it as a full schematic."],
          ports: [],
          nets: [],
        };
        renderSelectedCard();
        if (rebindTimer) clearTimeout(rebindTimer);
        rebindTimer = setTimeout(() => {
          bindInteractiveHandlers();
          updateExpandButtons();
          highlightMatches(document.getElementById("rtl-net-search").value);
        }, 280);
        return;
      }
      event.stopPropagation();
      focusNode(d);
    });

    svgD3.selectAll(".link-wrap, .link").on("click.rtlInsp", function (event, d) {
      event.stopPropagation();
      const lbl = getEdgeLabel(d);
      if (lbl) {
        selectedItem = { kind: "net", name: lbl };
        renderSelectedCard();
      }
    });

    svgD3.on("click.rtlClear", (event) => {
      if (event.target === svgD3.node()) clearSelection();
    });
  }

  function ensureSchematicInstance() {
    if (typeof window.d3 === "undefined" || typeof window.d3.HwSchematic !== "function") {
      setLoading(false);
      setBanner(
        "<strong>Could not load <code>d3-hwschematic@0.1.6</code> from jsDelivr CDN.</strong> Check network access or reload the page.",
        "err"
      );
      return false;
    }
    if (!hwSchematic) {
      svgD3 = window.d3.select("#rtl-svg");
      hwSchematic = new window.d3.HwSchematic(svgD3);
      // Disable d3-hwschematic's internal 200ms zoom transition so our d3.zoom() owns transforms exclusively
      if (hwSchematic.layouter) {
        hwSchematic.layouter.zoomToFit = () => {};
      }
      zoomBehavior = window.d3.zoom()
        .scaleExtent([0.015, 5])
        .on("zoom", (event) => {
          hwSchematic.root.attr("transform", event.transform);
        });
      svgD3.call(zoomBehavior);
    }
    return true;
  }

  function fitSchematic(animate = false) {
    if (!hwSchematic || !svgD3 || !zoomBehavior) return;
    try {
      const rootG = hwSchematic.root;
      rootG.interrupt();
      const bbox = rootG.node().getBBox();
      const wrap = document.querySelector(".rtl-canvas-wrap");
      const w = wrap ? wrap.clientWidth : svgD3.node().clientWidth;
      const h = wrap ? wrap.clientHeight : svgD3.node().clientHeight;
      if (!bbox.width || !bbox.height || !w || !h) return;
      const padX = 28;
      const padTop = 24;
      const padBottom = 46;
      const availW = Math.max(80, w - padX * 2);
      const availH = Math.max(80, h - padTop - padBottom);
      const scale = Math.max(0.015, Math.min(2.2, Math.min(availW / bbox.width, availH / bbox.height)));
      const tx = padX + (availW - bbox.width * scale) / 2 - bbox.x * scale;
      const ty = padTop + (availH - bbox.height * scale) / 2 - bbox.y * scale;
      const target = window.d3.zoomIdentity.translate(tx, ty).scale(scale);
      if (animate) {
        svgD3.transition().duration(200).call(zoomBehavior.transform, target);
      } else {
        svgD3.call(zoomBehavior.transform, target);
      }
    } catch (_) {
      /* ignore empty bbox */
    }
  }

  function toggleAllSubmodules(expand) {
    if (!currentGraph || !hwSchematic) return;
    let changed = false;
    function walk(node) {
      if (expand && node._children && node._children.length) {
        node.children = node._children; delete node._children;
        node.edges = node._edges || []; delete node._edges;
        changed = true;
      } else if (!expand && node.children && node.children.length && node !== currentGraph) {
        node._children = node.children; delete node.children;
        node._edges = node.edges || []; delete node.edges;
        changed = true;
      }
      (node.children || node._children || []).forEach(walk);
    }
    walk(currentGraph);
    if (!changed) return;
    setLoading(true, expand ? "Expanding submodules…" : "Collapsing submodules…");
    hwSchematic.bindData(currentGraph).then(() => {
      setLoading(false);
      updateExpandButtons();
      bindInteractiveHandlers();
      fitSchematic();
      highlightMatches(document.getElementById("rtl-net-search").value);
    }).catch((err) => {
      setLoading(false);
      setBanner(`Layout error: ${esc(err && err.message ? err.message : err)}`, "err");
    });
  }

  function highlightMatches(query) {
    if (!svgD3) return;
    const q = (query || "").trim().toLowerCase();
    svgD3.selectAll(".rtl-match").classed("rtl-match", false);
    if (!q) return;
    svgD3.selectAll(".node, .node-operator, .node-external-port").each(function (d) {
      const name = (d && d.hwMeta && `${d.hwMeta.name || ""} ${d.hwMeta.cls || ""}` || "").toLowerCase();
      if (name.includes(q)) window.d3.select(this).classed("rtl-match", true);
    });
    svgD3.selectAll(".link").each(function (d) {
      if (getEdgeLabel(d).toLowerCase().includes(q)) window.d3.select(this).classed("rtl-match", true);
    });
  }

  async function selectUnit(unitId) {
    if (!manifest) return;
    const meta = manifest.units.find((u) => u.id === unitId) || manifest.units[0];
    if (!meta) return;
    currentUnitId = meta.id;
    renderSidebar(document.getElementById("rtl-unit-search").value);
    renderInspector(meta);

    if (!document.getElementById("panel-rtl").classList.contains("active")) {
      pendingShow = true;
      return;
    }
    if (!ensureSchematicInstance()) return;

    setLoading(true, `Rendering ${meta.id} via ELK…`);
    try {
      const res = await fetch(meta.schematic);
      if (!res.ok) throw new Error(`HTTP ${res.status} fetching ${meta.schematic}`);
      const graph = await res.json();
      currentGraph = JSON.parse(JSON.stringify(graph));

      // Size SVG explicitly before bindData (d3-hwschematic reads svg width/height)
      const wrap = document.querySelector(".rtl-canvas-wrap");
      const wrapW = Math.max(300, Math.floor(wrap.clientWidth));
      const wrapH = Math.max(260, Math.floor(wrap.clientHeight));
      svgD3.attr("width", wrapW).attr("height", wrapH);

      await hwSchematic.bindData(currentGraph);
      selectedItem = null;
      renderSelectedCard();
      updateExpandButtons();
      bindInteractiveHandlers();
      setLoading(false);
      requestAnimationFrame(() => fitSchematic(false));
      highlightMatches(document.getElementById("rtl-net-search").value);
    } catch (err) {
      setLoading(false);
      setBanner(`Failed to render <code>${esc(meta.id)}</code>: ${esc(err && err.message ? err.message : err)}`, "err");
    }
  }

  async function loadManifest() {
    try {
      const res = await fetch("data/manifest.json");
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      manifest = await res.json();
      const badge = document.getElementById("rtl-source-badge");
      if (manifest.source === "ghdl-yosys-rtl") {
        badge.className = "badge ok";
        badge.textContent = "Synthesized RTL · GHDL + Yosys";
        setBanner("<strong>Live GHDL + Yosys RTL netlists.</strong> Click any block, gate, port, or wire to inspect &amp; trace; click submodules to expand inline (<code>memory</code> &amp; <code>register_file</code> stay blackboxed in <code>processor</code>).", "ok");
      } else {
        badge.className = "badge warn";
        badge.textContent = "Structural Preview";
        setBanner("<strong>Local VHDL structural preview.</strong> Run the manual <em>GitHub Actions → Build &amp; Deploy GitHub Pages</em> workflow to generate full GHDL + Yosys gate-level RTL schematics.", "");
      }
      renderSidebar("");
      initialized = true;
      if (document.getElementById("panel-rtl").classList.contains("active")) {
        await selectUnit(currentUnitId);
      } else {
        pendingShow = true;
      }
    } catch (err) {
      setLoading(false);
      setBanner(`Could not load <code>data/manifest.json</code>: ${esc(err && err.message ? err.message : err)}`, "err");
    }
  }

  window.RtlExplorer = {
    init() {
      document.getElementById("rtl-unit-search").addEventListener("input", (e) => renderSidebar(e.target.value));
      document.getElementById("rtl-net-search").addEventListener("input", (e) => highlightMatches(e.target.value));
      document.getElementById("rtl-zoom-in").addEventListener("click", () => {
        if (svgD3 && zoomBehavior) svgD3.transition().duration(180).call(zoomBehavior.scaleBy, 1.25);
      });
      document.getElementById("rtl-zoom-out").addEventListener("click", () => {
        if (svgD3 && zoomBehavior) svgD3.transition().duration(180).call(zoomBehavior.scaleBy, 0.8);
      });
      document.getElementById("rtl-zoom-fit").addEventListener("click", () => fitSchematic(true));
      document.getElementById("rtl-expand-all").addEventListener("click", () => toggleAllSubmodules(true));
      document.getElementById("rtl-collapse-all").addEventListener("click", () => toggleAllSubmodules(false));
      document.getElementById("rtl-export-svg").addEventListener("click", () => {
        window.SiteApp.exportSvgElement(document.getElementById("rtl-svg"), `${currentUnitId}-rtl.svg`);
      });
      window.addEventListener("resize", () => {
        if (svgD3 && document.getElementById("panel-rtl").classList.contains("active")) {
          const r = document.querySelector(".rtl-canvas-wrap").getBoundingClientRect();
          if (r.width > 0 && r.height > 0) svgD3.attr("width", Math.floor(r.width)).attr("height", Math.floor(r.height));
        }
      });
      loadManifest();
    },
    selectUnit(id) {
      selectUnit(id);
    },
    onTabShown() {
      if (initialized && pendingShow) {
        pendingShow = false;
        selectUnit(currentUnitId);
      } else if (svgD3) {
        setTimeout(fitSchematic, 80);
      }
    },
  };
})();
