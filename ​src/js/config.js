export const APP_CONFIG = Object.freeze({
  schoolName: "Dedu Secondary School",
  specVersion: "v3.0",
  minViewportWidth: 360,
  minTouchTargetPx: 44,
  supabaseUrl: "",
  supabaseAnonKey: ""
});

function initStepOneCheck() {
  const button = document.getElementById("btn-test-config");
  const output = document.getElementById("test-output");
  const pill = document.getElementById("env-status");

  if (!button || !output || !pill) {
    return;
  }

  button.addEventListener("click", () => {
    const width = window.innerWidth;
    const widthOk = width >= APP_CONFIG.minViewportWidth;
    const navButtons = Array.from(document.querySelectorAll(".nav-item"));
    const allTouchTargetsOk = navButtons.every((el) => el.getBoundingClientRect().height >= APP_CONFIG.minTouchTargetPx);

    pill.textContent = widthOk && allTouchTargetsOk ? "Step 1 Verified" : "Check Viewport";
    pill.className = `status-pill ${widthOk && allTouchTargetsOk ? "status-ok" : "status-pending"}`;

    output.innerHTML = [
      `<strong>School:</strong> ${APP_CONFIG.schoolName} (${APP_CONFIG.specVersion})`,
      `<strong>Viewport Width:</strong> ${width}px (min ${APP_CONFIG.minViewportWidth}px)`,
      `<strong>Touch Targets (>=44px):</strong> ${allTouchTargetsOk ? "PASS" : "CHECK"}`,
      `<strong>Module Status:</strong> ES module loaded cleanly.`
    ].join("<br>");
  });
}

initStepOneCheck();

