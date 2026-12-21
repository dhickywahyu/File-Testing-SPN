"use strict";
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

/* ikon bawaan - pilih lewat field "icon" di services/*.json */
const ICONS = {
  chip: '<rect x="6" y="6" width="12" height="12" rx="1.5"/><rect x="9.5" y="9.5" width="5" height="5"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
  locker: '<rect x="3" y="2" width="18" height="20" rx="2"/><path d="M12 2v20M8 10v2M16 10v2"/>',
  display: '<rect x="2" y="5" width="20" height="12" rx="1.5"/><path d="M6 9h.01M9 9h.01M12 9h.01M15 9h.01M18 9h.01M6 13h.01M9 13h.01M12 13h.01M15 13h.01M18 13h.01M8 21h8"/>',
  relay: '<rect x="3" y="7" width="18" height="12" rx="2"/><path d="M7 7V4M17 7V4M7 13h4l2-3 2 6 2-3h0"/>',
  serial: '<path d="M4 7h16M4 12h10M4 17h16"/><circle cx="18" cy="12" r="2"/>',
  gauge: '<path d="M12 14l4-4"/><path d="M3.3 17a9 9 0 1 1 17.4 0"/><circle cx="12" cy="14" r="1.2"/>',
  gate: '<path d="M3 21V9M21 21V9M3 13h18M7 13V9M11 13V9M15 13V9M19 13V9"/><circle cx="3" cy="7" r="2"/>',
  power: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  sensor: '<circle cx="12" cy="12" r="2.5"/><path d="M7.8 7.8a6 6 0 0 0 0 8.4M16.2 16.2a6 6 0 0 0 0-8.4M4.9 4.9a10 10 0 0 0 0 14.2M19.1 19.1a10 10 0 0 0 0-14.2"/>',
  generic: '<path d="M14.7 6.3a4 4 0 0 0-5.4 5.4L3 18l3 3 6.3-6.3a4 4 0 0 0 5.4-5.4l-2.5 2.5-2.5-.5-.5-2.5z"/>',
};
const svg = (p) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${p}</svg>`;
const ARROW = svg('<path d="M5 12h14M13 6l6 6-6 6"/>');
const safeColor = (c) => (/^#[0-9a-fA-F]{3,8}$/.test(c) ? c : "#3b82f6");

let DATA = { services: [] };
let cat = "Semua";
let busy = false;

function iconHTML(s) {
  if (ICONS[s.icon]) return svg(ICONS[s.icon]);
  const ini = s.name.split(/\s+/).map((w) => w[0]).join("").slice(0, 2).toUpperCase();
  return `<b>${esc(ini)}</b>`;
}
function stateInfo(st) {
  if (st === "active" || st === "activating" || st === "reloading") return ["on", "AKTIF"];
  if (st === "failed") return ["bad", "GAGAL TERAKHIR"];
  if (st === "not-found") return ["bad", "BELUM TERPASANG"];
  return ["ready", "SIAP"];
}

function render() {
  const q = $("q").value.trim().toLowerCase();
  const list = DATA.services.filter((s) =>
    (cat === "Semua" || s.category === cat) &&
    (!q || (s.name + " " + s.description + " " + s.category + " " + s.unit).toLowerCase().includes(q)));

  // chip kategori (hanya tampil bila lebih dari satu kategori)
  const cats = [...new Set(DATA.services.map((s) => s.category))];
  $("chips").innerHTML = cats.length > 1
    ? ["Semua", ...cats].map((c) => `<button type="button" class="chip${c === cat ? " on" : ""}" data-cat="${esc(c)}">${esc(c)}</button>`).join("")
    : "";
  $("count").textContent = `${list.length} dari ${DATA.services.length} service`;

  $("grid").innerHTML = list.map((s) => {
    const [cls, txt] = stateInfo(s.state);
    const active = cls === "on";
    return `<button type="button" class="card${active ? " active" : ""}${s.state === "not-found" ? " missing" : ""}"
        data-id="${esc(s.id)}" style="--c:${safeColor(s.color)}">
      <div class="card-h">
        <div class="ic">${iconHTML(s)}</div>
        <div><div class="cat">${esc(s.category)}</div><h2>${esc(s.name)}</h2></div>
      </div>
      <p>${esc(s.description)}</p>
      <div class="card-f">
        <span class="meta">${esc(s.unit.replace(/\.service$/, ""))}${s.version ? " · v" + esc(s.version) : ""}</span>
        <span class="pill ${cls}">${txt}</span>
        <span class="go">${active ? "Buka" : "Jalankan"} ${ARROW}</span>
      </div>
    </button>`;
  }).join("");
  $("empty").classList.toggle("hidden", list.length > 0);

  const err = DATA.errors || [];
  $("regErr").classList.toggle("hidden", !err.length);
  $("regErr").textContent = err.length ? "File service tidak terbaca:\n" + err.join("\n") : "";

  const run = DATA.services.find((s) => stateInfo(s.state)[0] === "on");
  const rb = $("running");
  rb.classList.toggle("hidden", !run);
  if (run) {
    rb.innerHTML = `<div class="dot"></div><span><b>${esc(run.name)}</b> sedang berjalan.</span>
      <button type="button" data-act="stop" data-id="${esc(run.id)}">Hentikan</button>
      <button type="button" class="primary" data-act="open" data-id="${esc(run.id)}">Buka</button>`;
  }
}

async function load() {
  try {
    const r = await fetch("/api/services", { cache: "no-store" });
    DATA = await r.json();
    $("host").textContent = DATA.host || "-";
    if (!busy) render();
  } catch (e) { /* launcher sedang menutup */ }
}

function overlay(kind, title, sub, detail) {
  $("ov").classList.add("show");
  $("ovBox").className = "ov-box" + (kind === "err" ? " err" : "");
  $("ovIcon").innerHTML = kind === "err"
    ? svg('<circle cx="12" cy="12" r="9"/><path d="M12 7v6M12 16.5h.01"/>')
    : '<div class="spin"></div>';
  $("ovTitle").textContent = title;
  $("ovSub").textContent = sub || "";
  $("ovDetail").classList.toggle("hidden", !detail);
  $("ovDetail").textContent = detail || "";
  $("ovActions").classList.toggle("hidden", kind !== "err");
}
const hideOverlay = () => $("ov").classList.remove("show");

async function post(path, id) {
  const r = await fetch(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ id }) });
  return r.json();
}

async function launch(id, mode) {
  if (busy) return;
  const s = DATA.services.find((x) => x.id === id);
  if (!s) return;
  if (s.state === "not-found") {
    overlay("err", `${s.name} belum terpasang`, `Unit ${s.unit} tidak ada di systemd. Jalankan installer service tersebut.`);
    return;
  }
  busy = true;
  overlay("wait", mode === "open" ? `Membuka ${s.name}…` : `Menyalakan ${s.name}…`,
    mode === "open" ? "" : "Service lain dihentikan otomatis. Mohon tunggu.");
  try {
    const j = await post(mode === "open" ? "/api/open" : "/api/start", id);
    if (j.ok) {
      $("ovTitle").textContent = `${s.name} siap`;
      location.href = j.url;
      return;
    }
    overlay("err", j.message || "Gagal menjalankan service", "", j.detail || "");
  } catch (e) {
    overlay("err", "Launcher tidak merespon", String(e));
  }
  busy = false;
  load();
}

$("grid").addEventListener("click", (e) => {
  const card = e.target.closest(".card");
  if (card) launch(card.dataset.id, DATA.services.find((s) => s.id === card.dataset.id && stateInfo(s.state)[0] === "on") ? "open" : "start");
});
$("running").addEventListener("click", async (e) => {
  const b = e.target.closest("button");
  if (!b) return;
  if (b.dataset.act === "open") return launch(b.dataset.id, "open");
  b.disabled = true;
  overlay("wait", "Menghentikan service…");
  const j = await post("/api/stop", b.dataset.id).catch(() => ({ ok: false, message: "Launcher tidak merespon" }));
  if (j.ok) hideOverlay(); else overlay("err", j.message || "Gagal");
  load();
});
$("chips").addEventListener("click", (e) => {
  const c = e.target.closest(".chip");
  if (c) { cat = c.dataset.cat; render(); }
});
$("q").addEventListener("input", render);
$("ovClose").addEventListener("click", hideOverlay);
$("btnQuit").addEventListener("click", async () => {
  overlay("wait", "Menutup launcher…");
  try { await fetch("/api/quit", { method: "POST" }); } catch (e) { /* */ }
});

function tick() {
  const d = new Date();
  $("time").textContent = d.toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" });
  $("date").textContent = d.toLocaleDateString("id-ID", { weekday: "long", day: "numeric", month: "long", year: "numeric" });
}
tick();
setInterval(tick, 1000);
load();
setInterval(load, 2500);
