// Shared by the activity page and the reports page
function el(tag, attrs = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) if (v != null) k === "class" ? e.className = v : e.setAttribute(k, v);
  for (const k of kids.flat()) if (k != null && k !== "") e.append(k);
  return e;
}
const $ = id => document.getElementById(id);
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
const LONG = { weekday: "long", day: "numeric", month: "long" };
function ghost() {
  return el("div", { class: "row", "aria-hidden": "true" }, ["45%", "70%"].map(w => el("div", { class: "ghost", style: `width:${w}` })));
}
