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

  /* ── Evolution chart (simple HTML table visualisation) ── */
  function initEvolutionChart() {
    var tables = document.querySelectorAll("table[data-evolution-chart]");
    tables.forEach(function (table) {
      /* find the max numeric value in .val cells to draw a bar column */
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
          bar.style.display      = "inline-block";
          bar.style.marginLeft   = "0.5em";
          bar.style.height       = "0.8em";
          bar.style.width        = pct + "px";
          bar.style.background   = "#4a90d9";
          bar.style.verticalAlign = "middle";
          td.appendChild(bar);
        }
      });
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
