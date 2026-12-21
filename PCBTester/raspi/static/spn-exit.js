/* SPN Test Launcher - tombol "Keluar Service" (dipakai bersama oleh semua service).
 *
 * Pemakaian di halaman service:
 *   <link rel="stylesheet" href="spn-exit.css">
 *   <button type="button" class="spn-exit" id="spnExit" data-endpoint="/api/exit_service"></button>
 *   <script src="spn-exit.js"></script>
 *
 * Tekan sekali -> tombol berubah "Yakin keluar?" (3 detik). Tekan lagi -> POST ke data-endpoint.
 * Backend service wajib berhenti sendiri dengan bersih (exit code 0) setelah membalas.
 * SPN Test Launcher mendeteksi service berhenti lalu menutup layar kiosk -> kembali ke desktop.
 */
(function () {
  "use strict";
  const ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" ' +
    'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v8"/>' +
    '<path d="M6.3 7.2a8 8 0 1 0 11.4 0"/></svg>';

  function init() {
    const btn = document.getElementById("spnExit");
    if (!btn) return;
    const endpoint = btn.dataset.endpoint || "/api/exit_service";
    let armed = false, timer = null, busy = false;

    const label = (t) => { btn.innerHTML = ICON + "<span>" + t + "</span>"; };
    const disarm = () => { armed = false; btn.classList.remove("armed"); label("Keluar Service"); };
    label("Keluar Service");
    btn.title = "Hentikan service ini dan kembali ke desktop";

    function overlay(title, sub, isErr) {
      let ov = document.getElementById("spnExitOverlay");
      if (!ov) {
        ov = document.createElement("div");
        ov.id = "spnExitOverlay";
        ov.className = "spn-exit-overlay";
        document.body.appendChild(ov);
      }
      ov.innerHTML = '<div class="spn-exit-box' + (isErr ? " err" : "") + '">' +
        (isErr ? "" : '<div class="spn-exit-spin"></div>') +
        "<b>" + title + "</b><small>" + sub + "</small>" +
        (isErr ? '<button type="button" class="spn-exit-close">Tutup</button>' : "") + "</div>";
      ov.classList.add("show");
      const c = ov.querySelector(".spn-exit-close");
      if (c) c.onclick = () => ov.classList.remove("show");
    }

    btn.addEventListener("click", async () => {
      if (busy) return;
      if (!armed) {
        armed = true;
        btn.classList.add("armed");
        label("Yakin keluar? Tekan lagi");
        clearTimeout(timer);
        timer = setTimeout(disarm, 3000);
        return;
      }
      clearTimeout(timer);
      busy = true;
      overlay("Menghentikan service…", "Semua output dimatikan, layar kembali ke desktop.");
      try {
        const r = await fetch(endpoint, { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" });
        const j = await r.json().catch(() => ({}));
        if (r.ok && j.ok !== false) {
          overlay("Service dihentikan", "Buka <b>SPN Test Launcher</b> di desktop untuk memilih service lagi.");
          window.dispatchEvent(new Event("spn-exit"));
        } else {
          throw new Error(j.message || j.msg || ("HTTP " + r.status));
        }
      } catch (e) {
        busy = false;
        disarm();
        const msg = String(e.message || e).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
        overlay("Gagal menghentikan service", msg, true);
      }
    });
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
