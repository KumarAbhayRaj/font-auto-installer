// Donation settings. Fill these in; a section stays hidden while its value is empty.
const DONATE = {
  upiId: "",       // e.g. "yourname@okaxis" (avoid one that contains your phone number)
  upiName: "Kumar Abhay Raj",
  kofiUrl: ""      // e.g. "https://ko-fi.com/yourname"
};

(function setupDonations() {
  const section = document.getElementById("support");
  const upiBox = section.querySelector(".upi");
  const kofiBox = section.querySelector(".kofi");

  if (DONATE.upiId) {
    // No amount in the link: the payer types any amount they like.
    const link = "upi://pay?pa=" + encodeURIComponent(DONATE.upiId) +
                 "&pn=" + encodeURIComponent(DONATE.upiName) + "&cu=INR" +
                 "&tn=" + encodeURIComponent("Font Auto Installer");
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

  if (DONATE.upiId || DONATE.kofiUrl) section.hidden = false;
  else document.querySelectorAll('a[href="#support"]').forEach(a => a.remove());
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
