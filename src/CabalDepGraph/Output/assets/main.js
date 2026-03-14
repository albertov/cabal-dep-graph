/* cabal-graph interactive behaviours — offline/self-contained */
(function () {
  "use strict";

  /* ── Collapsible why-depends tree nodes ── */
  function initCollapsible() {
    var nodes = document.querySelectorAll("li[data-wd-collapsible]");
    nodes.forEach(function (li) {
      /* insert a toggle indicator before the first text node */
      var toggle = document.createElement("span");
      toggle.className = "toggle";
      toggle.textContent = "\u25BE"; /* ▾ */
      li.insertBefore(toggle, li.firstChild);

      li.addEventListener("click", function (e) {
        /* only toggle the clicked node, not bubbled child nodes */
        if (e.target === li || e.target === toggle) {
          li.classList.toggle("collapsed");
          toggle.textContent = li.classList.contains("collapsed")
            ? "\u25B8"  /* ▸ */
            : "\u25BE"; /* ▾ */
          e.stopPropagation();
        }
      });
    });
  }

  /* ── Sortable table columns ── */
  function initSortable() {
    var tables = document.querySelectorAll("table");
    tables.forEach(function (table) {
      var headers = table.querySelectorAll("th[data-sortable]");
      headers.forEach(function (th, colIdx) {
        th.addEventListener("click", function () {
          var currentDir = th.getAttribute("data-sort") || "none";
          var nextDir = currentDir === "asc" ? "desc" : "asc";

          /* reset all headers in this table */
          headers.forEach(function (h) { h.removeAttribute("data-sort"); });
          th.setAttribute("data-sort", nextDir);

          sortTableByColumn(table, colIdx, nextDir);
        });
      });
    });
  }

  function sortTableByColumn(table, colIdx, direction) {
    var tbody = table.querySelector("tbody");
    if (!tbody) return;
    var rows = Array.prototype.slice.call(tbody.querySelectorAll("tr"));

    rows.sort(function (a, b) {
      var aText = (a.cells[colIdx] ? a.cells[colIdx].textContent : "").trim();
      var bText = (b.cells[colIdx] ? b.cells[colIdx].textContent : "").trim();
      var aNum  = parseFloat(aText);
      var bNum  = parseFloat(bText);
      var cmp;
      if (!isNaN(aNum) && !isNaN(bNum)) {
        cmp = aNum - bNum;
      } else {
        cmp = aText < bText ? -1 : aText > bText ? 1 : 0;
      }
      return direction === "asc" ? cmp : -cmp;
    });

    rows.forEach(function (r) { tbody.appendChild(r); });
  }

  /* ── Evolution line-chart (interactive SVG with zoom and tooltip) ──
   *
   * EVOLUTION_MODE-FR-006 / EVOLUTION_MODE-SC-009
   *
   * Architecture:
   *   1. Parse data rows from the accessible <table data-evolution-chart>.
   *   2. Compute scaled (x,y) coordinates (SVG viewport 800x300, margins 60/20).
   *   3. Write <polyline> points and add invisible hit-target <circle> elements.
   *   4. Wire hover events on circles to show/hide the tooltip.
   *   5. Wire wheel events on the wrapper [data-evolution-zoom] for simple
   *      x-axis scale zoom (transform on the points group and the polyline).
   */
  function initEvolutionChart() {
    /* ── 1a. Fallback bar-chart for tables without SVG partner ── */
    var tables = document.querySelectorAll("table[data-evolution-chart]");
    tables.forEach(function (table) {
      var valCells = Array.prototype.slice.call(table.querySelectorAll("td.val"));
      var max = valCells.reduce(function (m, td) {
        var n = parseFloat(td.textContent);
        return isNaN(n) ? m : Math.max(m, n);
      }, 0);

      if (max === 0) return;

      valCells.forEach(function (td) {
        var n = parseFloat(td.textContent);
        if (!isNaN(n)) {
          var pct = Math.round((n / max) * 100);
          var bar = document.createElement("span");
          bar.title = n;
          bar.style.display       = "inline-block";
          bar.style.marginLeft    = "0.5em";
          bar.style.height        = "0.8em";
          bar.style.width         = pct + "px";
          bar.style.background    = "#4a90d9";
          bar.style.verticalAlign = "middle";
          td.appendChild(bar);
        }
      });
    });

    /* ── 1b. Wire interactive SVG line chart ── */
    var svgEls = document.querySelectorAll("svg[data-evolution-line-chart]");
    svgEls.forEach(function (svg) {
      /* locate the zoom wrapper */
      var wrapper = svg.closest
        ? svg.closest("[data-evolution-zoom]")
        : svg.parentElement;
      if (!wrapper) return;

      /* find the data table in a sibling div */
      var dataTable = null;
      var sibling = wrapper.nextElementSibling;
      while (sibling) {
        var t = sibling.querySelector
          ? sibling.querySelector("table[data-evolution-chart]")
          : null;
        if (t) { dataTable = t; break; }
        sibling = sibling.nextElementSibling;
      }
      if (!dataTable) return;

      var rows = Array.prototype.slice.call(
        dataTable.querySelectorAll("tbody tr")
      );
      if (rows.length === 0) return;

      /* collect (commit, date, value) triples */
      var points = [];
      rows.forEach(function (tr) {
        var commit = tr.getAttribute("data-commit") || "";
        var date   = tr.getAttribute("data-date") || "";
        var valTd  = tr.querySelector("td.val");
        var val    = valTd ? parseFloat(valTd.textContent) : NaN;
        if (!isNaN(val)) {
          points.push({ commit: commit, date: date, val: val });
        }
      });
      if (points.length === 0) return;

      /* ── 2. Compute SVG coordinates ── */
      var MARGIN_L = 60, MARGIN_R = 20, MARGIN_T = 20, MARGIN_B = 40;
      var W = 800, H = 300;
      var chartW = W - MARGIN_L - MARGIN_R;
      var chartH = H - MARGIN_T - MARGIN_B;

      var maxVal = points.reduce(function (m, p) { return Math.max(m, p.val); }, 0);
      if (maxVal === 0) return;

      var n = points.length;
      var coords = points.map(function (p, i) {
        var x = MARGIN_L + (n === 1 ? chartW / 2 : (i / (n - 1)) * chartW);
        var y = MARGIN_T + chartH - (p.val / maxVal) * chartH;
        return { x: x, y: y, p: p };
      });

      /* ── 3. Update polyline points ── */
      var polyline = svg.querySelector("[data-evolution-polyline]");
      if (polyline) {
        var ptStr = coords.map(function (c) {
          return c.x.toFixed(1) + "," + c.y.toFixed(1);
        }).join(" ");
        polyline.setAttribute("points", ptStr);
      }

      /* ── 4. Add hit-target circles and wire tooltip ── */
      var pointsGroup = svg.querySelector("[data-evolution-points]");
      if (!pointsGroup) return;

      var tooltip = wrapper.querySelector
        ? wrapper.querySelector("[data-evolution-tooltip]")
        : null;

      /* SVG namespace — split string so the literal does not appear in embedded HTML */
      var NS = "http:" + "//www.w3.org/2000/svg";

      coords.forEach(function (c) {
        /* visible dot */
        var dot = document.createElementNS(NS, "circle");
        dot.setAttribute("cx", c.x.toFixed(1));
        dot.setAttribute("cy", c.y.toFixed(1));
        dot.setAttribute("r", "4");
        dot.setAttribute("fill", "#4a90d9");
        dot.setAttribute("stroke", "#fff");
        dot.setAttribute("stroke-width", "1.5");

        /* invisible larger hit target */
        var hit = document.createElementNS(NS, "circle");
        hit.setAttribute("cx", c.x.toFixed(1));
        hit.setAttribute("cy", c.y.toFixed(1));
        hit.setAttribute("r", "10");
        hit.setAttribute("fill", "transparent");
        hit.style.cursor = "pointer";

        if (tooltip) {
          hit.addEventListener("mouseover", function (e) {
            tooltip.textContent =
              c.p.commit.slice(0, 8) + "  " + c.p.date + "  val=" + c.p.val;
            tooltip.style.display = "block";
            tooltip.style.left = (e.clientX + 12) + "px";
            tooltip.style.top  = (e.clientY - 24) + "px";
          });
          hit.addEventListener("mousemove", function (e) {
            tooltip.style.left = (e.clientX + 12) + "px";
            tooltip.style.top  = (e.clientY - 24) + "px";
          });
          hit.addEventListener("mouseout", function () {
            tooltip.style.display = "none";
          });
        }

        pointsGroup.appendChild(dot);
        pointsGroup.appendChild(hit);
      });

      /* ── 5. Wheel zoom on [data-evolution-zoom] wrapper ── */
      var zoomScale = 1.0;
      var cx = (MARGIN_L + W - MARGIN_R) / 2;

      wrapper.addEventListener("wheel", function (e) {
        e.preventDefault();
        var delta = e.deltaY || e.wheelDelta || 0;
        var factor = delta > 0 ? 0.9 : 1.1;
        zoomScale = Math.max(0.2, Math.min(10, zoomScale * factor));

        var transform =
          "translate(" + cx + ",0) scale(" + zoomScale + ",1) translate(-" + cx + ",0)";

        if (polyline) { polyline.setAttribute("transform", transform); }
        if (pointsGroup) { pointsGroup.setAttribute("transform", transform); }
      }, { passive: false });
    });
  }

  /* ── Bootstrap ── */
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () {
      initCollapsible();
      initSortable();
      initEvolutionChart();
    });
  } else {
    initCollapsible();
    initSortable();
    initEvolutionChart();
  }
}());
