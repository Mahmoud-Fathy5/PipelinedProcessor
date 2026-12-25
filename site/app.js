/* App shell: primary tabs, sub-views, theme toggle, shared SVG export helper. */
(function () {
  "use strict";

  const THEME_KEY = "pp_site_theme";

  function applyTheme(theme) {
    document.documentElement.setAttribute("data-theme", theme);
    const icon = document.getElementById("theme-icon");
    if (icon) icon.textContent = theme === "dark" ? "☀" : "☾";
    try {
      localStorage.setItem(THEME_KEY, theme);
    } catch (_) {
      /* ignore storage restrictions */
    }
  }

  function exportSvgElement(svgEl, filename) {
    if (!svgEl) return;
    const clone = svgEl.cloneNode(true);
    clone.setAttribute("xmlns", "http://www.w3.org/2000/svg");
    const serializer = new XMLSerializer();
    const src = serializer.serializeToString(clone);
    const blob = new Blob([src], { type: "image/svg+xml;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  window.SiteApp = {
    exportSvgElement,
    switchToRtlUnit(unitId) {
      activatePrimaryTab("rtl");
      if (window.RtlExplorer && typeof window.RtlExplorer.selectUnit === "function") {
        window.RtlExplorer.selectUnit(unitId);
      }
    },
  };

  function activatePrimaryTab(tabName) {
    document.querySelectorAll(".tab-btn").forEach((btn) => {
      const on = btn.dataset.tab === tabName;
      btn.classList.toggle("active", on);
      btn.setAttribute("aria-selected", on ? "true" : "false");
    });
    document.querySelectorAll(".tab-panel").forEach((panel) => {
      panel.classList.toggle("active", panel.id === `panel-${tabName}`);
    });
    if (tabName === "rtl" && window.RtlExplorer && typeof window.RtlExplorer.onTabShown === "function") {
      window.RtlExplorer.onTabShown();
    }
  }

  function activateSubview(subName) {
    document.querySelectorAll(".subnav-btn").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.subview === subName);
    });
    document.querySelectorAll(".subview").forEach((view) => {
      view.classList.toggle("active", view.id === `subview-${subName}`);
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    // Theme init
    let saved = "dark";
    try {
      saved = localStorage.getItem(THEME_KEY) || "dark";
    } catch (_) {
      saved = "dark";
    }
    applyTheme(saved);

    document.getElementById("theme-toggle").addEventListener("click", () => {
      const cur = document.documentElement.getAttribute("data-theme") || "dark";
      applyTheme(cur === "dark" ? "light" : "dark");
    });

    // Primary tabs
    document.querySelectorAll(".tab-btn").forEach((btn) => {
      btn.addEventListener("click", () => activatePrimaryTab(btn.dataset.tab));
    });

    // Tab 1 subviews
    document.querySelectorAll(".subnav-btn").forEach((btn) => {
      btn.addEventListener("click", () => activateSubview(btn.dataset.subview));
    });

    // Initialize modules
    if (window.ArchExplorer) window.ArchExplorer.init();
    if (window.RtlExplorer) window.RtlExplorer.init();
  });
})();
