// The theme switch. Loaded in <head> without defer, so the stored choice is applied
// before the first paint. Without a choice the page follows the system.
(function () {
  "use strict";

  var KEY = "kelpie-theme";
  var root = document.documentElement;
  var system = window.matchMedia("(prefers-color-scheme: dark)");

  // localStorage can be missing or blocked (private mode); the switch then still
  // works for the page that is open.
  function load() {
    try {
      return window.localStorage.getItem(KEY);
    } catch (error) {
      return null;
    }
  }

  function save(mode) {
    try {
      window.localStorage.setItem(KEY, mode);
    } catch (error) {
      // Nothing to do: the choice lasts as long as this page.
    }
  }

  function chosen() {
    var mode = root.getAttribute("data-theme");
    return mode === "light" || mode === "dark" ? mode : null;
  }

  function current() {
    return chosen() || (system.matches ? "dark" : "light");
  }

  var stored = load();
  if (stored === "light" || stored === "dark") {
    root.setAttribute("data-theme", stored);
  }

  document.addEventListener("DOMContentLoaded", function () {
    var button = document.getElementById("theme-toggle");
    if (!button) {
      return;
    }

    // The label says what a press does. The browser's own bar follows a choice:
    // both theme-color metas get the background of the chosen mode.
    function paint() {
      var label = current() === "dark" ? button.dataset.toLight : button.dataset.toDark;
      button.setAttribute("aria-label", label);
      button.title = label;
      if (chosen()) {
        var background = window.getComputedStyle(root).getPropertyValue("--bg").trim();
        var metas = document.querySelectorAll('meta[name="theme-color"]');
        for (var i = 0; i < metas.length; i++) {
          metas[i].setAttribute("content", background);
        }
      }
    }

    button.addEventListener("click", function () {
      var mode = current() === "dark" ? "light" : "dark";
      root.setAttribute("data-theme", mode);
      save(mode);
      paint();
    });

    system.addEventListener("change", paint);
    button.hidden = false;
    paint();
  });
})();
