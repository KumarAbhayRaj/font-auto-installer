// Donation settings. Fill these in; the fund section stays hidden while both links are empty.
const DONATE = {
  upiId: "singularenigma@ptyes",
  upiName: "Kumar Abhay Raj",
  kofiUrl: "https://ko-fi.com/singularenigma",
  goal: 600000,       // RTX 5090 price in rupees (cheapest Indian listing ~5.8 lakh, Nov 2026)
  raised: 0           // update by hand when money comes in
};

const MILESTONES = [
  [0.02, "Screws"],
  [0.15, "Fan 1"],
  [0.30, "Fan 2"],
  [0.50, "32 GB VRAM"],
  [0.75, "The die"],
  [0.95, "16-pin cable (pray)"],
  [1.00, "Unboxing video"]
];

const rupees = n => "₹" + Math.round(n).toLocaleString("en-IN");

(function setupDonations() {
  const section = document.getElementById("support");
  if (!section) return;
  const upiBox = section.querySelector(".upi");
  const kofiBox = section.querySelector(".kofi");

  if (DONATE.upiId) {
    // No amount in the link: the payer types any amount they like.
    const link = "upi://pay?pa=" + encodeURIComponent(DONATE.upiId) +
                 "&pn=" + encodeURIComponent(DONATE.upiName) + "&cu=INR" +
                 "&tn=" + encodeURIComponent("RTX 5090 fund");
    document.getElementById("upi-id").textContent = DONATE.upiId;
    upiBox.querySelector(".upi-link").href = link;
    drawQr(link);
    upiBox.hidden = false;
  }

  if (DONATE.kofiUrl) {
    const a = kofiBox.querySelector(".kofi-link");
    a.href = DONATE.kofiUrl;
    a.rel = "noopener";
    kofiBox.hidden = false;
  }

  if (!DONATE.upiId && !DONATE.kofiUrl) return;
  section.hidden = false;
  drawFund(section);
})();

function drawFund(section) {
  const share = Math.min(1, Math.max(0, DONATE.raised / DONATE.goal));
  const bar = section.querySelector(".gpu");
  bar.setAttribute("aria-valuemax", DONATE.goal);
  bar.setAttribute("aria-valuenow", DONATE.raised);
  document.getElementById("raised").textContent = rupees(DONATE.raised);

  const next = MILESTONES.find(m => share < m[0]);
  document.getElementById("goal-text").textContent =
    "of " + rupees(DONATE.goal) + " · " + (share * 100).toFixed(1) + "%" +
    (next ? " · next: " + next[1] : " · ordering now");

  const list = document.getElementById("milestones");
  MILESTONES.forEach(m => {
    const li = document.createElement("li");
    li.textContent = m[1];
    if (share >= m[0]) li.className = "done";
    list.appendChild(li);
  });

  // Animate when the bar scrolls into view. A sliver always shows so ₹0 doesn't look broken.
  const fill = bar.querySelector("i");
  const show = () => { fill.style.width = Math.max(share * 100, 1.5) + "%"; };
  if ("IntersectionObserver" in window) {
    new IntersectionObserver((entries, obs) => {
      if (entries[0].isIntersecting) { show(); obs.disconnect(); }
    }).observe(bar);
  } else show();
}

// Keeps "Stop. It's 2026." current without editing the page every January.
const yr = document.getElementById("yr");
if (yr) yr.textContent = new Date().getFullYear();

// Mac visitors get the Mac download first, filled in, and in the header button. Windows stays the default.
(function preferMacDownload() {
  const isMac = /Macintosh|Mac OS X/.test(navigator.userAgent) && !/iPhone|iPad/.test(navigator.userAgent);
  const win = document.getElementById("dl-win"), mac = document.getElementById("dl-mac"), pill = document.getElementById("dl-pill");
  if (!isMac || !win || !mac) return;
  win.classList.add("alt");
  mac.classList.remove("alt");
  mac.parentNode.insertBefore(mac, win);
  if (pill) {
    pill.href = mac.href;
    pill.dataset.goatcounterClick = "download-mac-header";
    pill.dataset.goatcounterTitle = "Download Mac (header)";
  }
})();

(function syncChapters() {
  const video = document.getElementById("demo");
  if (!video) return;
  const items = [...document.querySelectorAll(".chapters li")];
  video.addEventListener("timeupdate", () => {
    const t = video.currentTime;
    items.forEach(li => {
      const from = +li.dataset.from, to = +li.dataset.to;
      const p = Math.min(1, Math.max(0, (t - from) / (to - from)));
      li.querySelector("i").style.width = p * 100 + "%";
      li.classList.toggle("on", t >= from && t < to);
    });
  });
})();

function drawQr(text) {
  const target = document.getElementById("upi-qr");
  const render = () => {
    if (typeof qrcode !== "function") return;
    const qr = qrcode(0, "M");
    qr.addData(text);
    qr.make();
    target.innerHTML = qr.createSvgTag({ cellSize: 4, margin: 0, scalable: true });
  };
  if (typeof qrcode === "function") render();
  else window.addEventListener("load", render);
}
