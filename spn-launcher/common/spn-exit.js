/* SPN Test Launcher - tombol "Keluar Service" (dipakai bersama oleh semua service).
 *
 * Pemakaian di halaman service:
 *   <link rel="stylesheet" href="spn-exit.css">
 *   <button type="button" class="spn-exit" id="spnExit" data-endpoint="/api/exit_service"></button>
 *   <script src="spn-exit.js"></script>
 *
 * Tekan tombol -> dialog konfirmasi (tidak ada batas waktu). "Ya, keluar" -> POST ke data-endpoint.
 * Backend service wajib berhenti sendiri dengan bersih (exit code 0) setelah membalas.
 * SPN Test Launcher mendeteksi service berhenti lalu menutup layar kiosk -> kembali ke desktop.
 */
(function () {
  "use strict";
  const ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" ' +
    'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v8"/>' +
    '<path d="M6.3 7.2a8 8 0 1 0 11.4 0"/></svg>';
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

  function init() {
    const btn = document.getElementById("spnExit");
    if (!btn) return;
    const endpoint = btn.dataset.endpoint || "/api/exit_service";
    let busy = false;
    btn.innerHTML = ICON + "<span>Keluar Service</span>";
    btn.title = "Hentikan service ini dan kembali ke desktop";

    function overlay(html) {
      let ov = document.getElementById("spnExitOverlay");
      if (!ov) {
        ov = document.createElement("div");
        ov.id = "spnExitOverlay";
        ov.className = "spn-exit-overlay";
        document.body.appendChild(ov);
      }
      ov.innerHTML = html;
      ov.classList.add("show");
      return ov;
    }
    const hide = () => { const ov = document.getElementById("spnExitOverlay"); if (ov) ov.classList.remove("show"); };

    function confirmBox() {
      const ov = overlay('<div class="spn-exit-box">' +
        "<b>Keluar dari service ini?</b>" +
        "<small>Semua output dimatikan, service dihentikan, dan layar kembali ke desktop.</small>" +
        '<div class="spn-exit-actions">' +
        '<button type="button" class="spn-exit-cancel">Batal</button>' +
        '<button type="button" class="spn-exit-yes">Ya, keluar</button></div></div>');
      ov.querySelector(".spn-exit-cancel").onclick = hide;
      ov.querySelector(".spn-exit-yes").onclick = doExit;
    }

    async function doExit() {
      if (busy) return;
      busy = true;
      overlay('<div class="spn-exit-box"><div class="spn-exit-spin"></div><b>Menghentikan service…</b>' +
        "<small>Semua output dimatikan, layar kembali ke desktop.</small></div>");
      try {
        const r = await fetch(endpoint, { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" });
        const j = await r.json().catch(() => ({}));
        if (!r.ok || j.ok === false) throw new Error(j.message || j.msg || ("HTTP " + r.status));
        overlay('<div class="spn-exit-box"><div class="spn-exit-spin"></div><b>Service dihentikan</b>' +
          "<small>Buka <b>SPN Test Launcher</b> di desktop untuk memilih service lagi.</small></div>");
        window.dispatchEvent(new Event("spn-exit"));
      } catch (e) {
        busy = false;
        const ov = overlay('<div class="spn-exit-box err"><b>Gagal menghentikan service</b><small>' +
          esc(e.message || e) + '</small><div class="spn-exit-actions">' +
          '<button type="button" class="spn-exit-cancel">Tutup</button></div></div>');
        ov.querySelector(".spn-exit-cancel").onclick = hide;
      }
    }

    btn.addEventListener("click", () => { if (!busy) confirmBox(); });
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
