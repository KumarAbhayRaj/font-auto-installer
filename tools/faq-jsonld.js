// Rebuilds the FAQPage JSON-LD from the visible <details> FAQ so the two never drift.
// Usage: node tools/faq-jsonld.js site/index.html
const fs = require("fs");
const p = process.argv[2];
let t = fs.readFileSync(p, "utf8");
const strip = s => s.replace(/<[^>]+>/g, "").replace(/&gt;/g, ">").replace(/&amp;/g, "&").trim();
const qs = [...t.matchAll(/<details><summary>(.*?)<\/summary><p>(.*?)<\/p><\/details>/g)].map(m => ({
  "@type": "Question", name: strip(m[1]), acceptedAnswer: { "@type": "Answer", text: strip(m[2]) }
}));
const a = t.indexOf('"mainEntity": [');
const end = "\n        ]";
const b = t.indexOf(end, a) + end.length;
t = t.slice(0, a) + '"mainEntity": [\n' + qs.map(q => "          " + JSON.stringify(q)).join(",\n") + end + t.slice(b);
fs.writeFileSync(p, t);
JSON.parse(t.match(/ld\+json">([\s\S]*?)<\/script>/)[1]);
console.log(qs.length + " questions, JSON valid, em dashes: " + (t.match(/—/g) || []).length);
