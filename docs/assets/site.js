/* Site entry: boots shared behaviour, loads the compiled MoonBit engine and
   mounts the interactive widgets for the current page. */

import { initShared, applyLang, loadEngine, engineErrorMarkup } from "./shared.js";
import { mountMachine } from "./machine.js";
import { mountTerrain } from "./terrain.js";
import { initLab } from "./lab.js";

initShared();

loadEngine().then((engine) => {
  let firstMachine = null;
  document.querySelectorAll("[data-machine]").forEach((root) => {
    if (!engine) {
      root.classList.remove("machine");
      root.classList.add("engine-error");
      root.innerHTML = engineErrorMarkup();
      return;
    }
    try {
      const controller = mountMachine(root, engine);
      if (!firstMachine) firstMachine = controller;
    } catch (err) {
      console.error("moonmind machine failed:", err);
      root.classList.remove("machine");
      root.innerHTML = engineErrorMarkup();
    }
  });

  const terrainRoot = document.querySelector("[data-terrain]");
  if (terrainRoot) {
    if (!engine) {
      terrainRoot.classList.add("engine-error");
      terrainRoot.innerHTML = engineErrorMarkup();
    } else {
      try {
        mountTerrain(terrainRoot, engine);
      } catch (err) {
        console.error("moonmind terrain failed:", err);
        terrainRoot.classList.add("engine-error");
        terrainRoot.innerHTML = engineErrorMarkup();
      }
    }
  }

  if (document.body.dataset.page === "playground") {
    initLab(engine, firstMachine);
  }

  // Widgets are mounted after the first language pass; translate them too.
  applyLang();
});
