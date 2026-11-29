// Runs in the retained surimono world after every engine has drawn, with `pageHeight` (CSS px of the printed body),
// `printWidth` (CSS px the print lays the page out in), `slices` (whether a diagram may continue over several pages)
// and `keepsLeads` (whether the print keeps headings with their text) given by the caller.
//
// A diagram no taller than a page stays whole: WebKit moves it to the next page rather than break it. A taller one
// used to be cut wherever the page ended, through a box or a line of text. It is now reduced to the page when that
// costs little, and otherwise printed at its full size in page-high strips, each cut where no label or node is
// crossed and holding only its own labels. A diagram that cannot be cut so, or that would take too many strips or
// copies, is reduced to the page instead.
//
// Only drawings an engine produced and checked are touched: the engines record them in `surimonoCheckedDiagrams`,
// which lives in this world only. An SVG written into the document itself is never resized, cut or indexed.
const maxStrips = 40;
// The most of a page a heading and its introduction may take for the diagram after them to be reduced to the rest
// (the share heading-keep.js may move to the next page: `HeadingKeep.Limits.maximumMove`).
const leadShare = 0.25;
// Elements this document may still copy for strips: each strip after the first and the saved complete copy count.
let copyRemaining = copyBudget;
const rendered = globalThis.surimonoRenderedDiagrams;
const checked = globalThis.surimonoCheckedDiagrams;
const pieces = [];
if (checked) {
  const root = document.documentElement;
  const prior = root.style.cssText;
  const zoom = parseFloat(getComputedStyle(root).zoom) || 1;
  // The print lays the page out wider than the web view; measure the column it will really have.
  if (printWidth > 0) root.style.width = (printWidth / zoom) + 'px';
  try {
    const selector = '.mermaid-block > svg,.graphviz-block > svg,.plantuml-block > svg';
    for (const svg of Array.from(document.querySelectorAll(selector)).filter(svg => checked.has(svg))) {
      const parts = place(svg, zoom);
      if (parts > 1) pieces.push(parts);
    }
  } finally {
    root.style.cssText = prior;
  }
}
return JSON.stringify(pieces);

function place(svg, zoom) {
  const block = svg.parentElement;
  const view = svg.viewBox.baseVal;
  if (!(view && view.width > 0 && view.height > 0)) return 1;
  const box = {x: view.x, y: view.y, width: view.width, height: view.height};
  // The drawing's own size in CSS px: Graphviz states it in points over a view box in points, Mermaid leaves the
  // width relative and draws one px per unit of its view box.
  const length = svg.width.baseVal;
  const natural = svg.hasAttribute('width') && length.unitType !== SVGLength.SVG_LENGTHTYPE_PERCENTAGE &&
    length.value > 0 ? length.value : box.width;
  const unit = natural / box.width;
  const style = getComputedStyle(block);
  const spacing = ['marginTop', 'marginBottom', 'paddingTop', 'paddingBottom', 'borderTopWidth', 'borderBottomWidth']
    .reduce((total, property) => total + (parseFloat(style[property]) || 0), 2);
  const room = Math.max(1, pageHeight / zoom - spacing);
  const column = block.clientWidth - (parseFloat(style.paddingLeft) || 0) - (parseFloat(style.paddingRight) || 0);
  // Never enlarge a drawing.
  const across = Math.min(1, column > 0 ? column / natural : 1);
  // A heading, with a short sentence that only introduces the diagram, goes to the diagram's page (heading-keep.js).
  // A diagram reduced to a whole page leaves them no room there, so it is reduced to what they leave, when they take
  // little of the page. Strips are cut to the page as before, and a print that leaves headings where they fall (HTML
  // export, the correction switched off) gives them no room.
  const lead = keepsLeads ? leadHeight(block) : 0;
  // 12 px more: offsets are whole pixels, and the block's line box takes a few pixels more than its drawing (a
  // margin of 4 px still left the diagram a page of its own in the tests, 10 px did not).
  const fitted = lead > 0 && lead <= room * leadShare ? room - lead - 12 : room;
  const whole = Math.min(across, room / (box.height * unit));
  const wholeAfterLead = Math.min(across, fitted / (box.height * unit));
  const reduced = scale => {
    if (block.classList.contains('graphviz-block') || block.classList.contains('plantuml-block')) {
      // A diagram reduced below half its size prints text too small to read; the print check says so.
      if (scale < 0.5) block.dataset.diagramScale = String(Math.max(1, Math.round(scale * 100)));
      else delete block.dataset.diagramScale;
    }
  };
  if (wholeAfterLead >= across) {
    // As tall as a page or less: the engines' natural width, kept within the column by max-width.
    reduced(across);
    return 1;
  }
  if (wholeAfterLead >= across * 0.7) {
    // A little taller than the room its heading leaves: reduced to it, in one piece.
    svg.style.width = natural * wholeAfterLead + 'px';
    svg.style.maxWidth = '100%';
    svg.style.height = 'auto';
    reduced(wholeAfterLead);
    return 1;
  }
  // Reducing a tall diagram to the page keeps it in one piece; past 70% of the size it would otherwise have,
  // its text becomes small enough that strips at that size read better.
  let plan = slices && whole < across * 0.7 ? stripPlan(svg, box, room / (across * unit)) : null;
  // Counted on the cuts actually chosen, before anything is copied: strips after the first and the saved copy.
  const copied = plan ? svg.getElementsByTagName('*').length * (plan.cuts.length - 1) : 0;
  if (plan && copied > copyRemaining) plan = null;
  if (!plan) {
    svg.style.width = natural * wholeAfterLead + 'px';
    svg.style.maxWidth = '100%';
    svg.style.height = 'auto';
    reduced(wholeAfterLead);
    return 1;
  }
  reduced(across);
  copyRemaining -= copied;
  const {cuts, groups} = plan;
  // The saved copy of every strip is the complete diagram, at the size of the complete diagram.
  const complete = svg.cloneNode(true);
  const strips = [];
  for (let at = 0; at + 1 < cuts.length; at++) {
    const part = at ? svg.cloneNode(true) : svg;
    strips.push(part);
  }
  strips.forEach((part, at) => {
    const top = cuts[at], bottom = cuts[at + 1];
    // Each strip keeps only the labels, nodes, edges and groups that reach into it, so that a label is printed,
    // and found in the PDF's text, once.
    const members = part.querySelectorAll(groups.selector);
    groups.spans.forEach((span, index) => {
      if (span && (span[1] <= top || span[0] >= bottom)) members[index]?.remove();
    });
    part.setAttribute('viewBox', `${box.x} ${top} ${box.width} ${bottom - top}`);
    part.setAttribute('width', natural);
    part.setAttribute('height', (bottom - top) * unit);
    part.style.cssText += `;width:${natural * across}px;max-width:100%;height:auto;display:block;` +
      'margin-block:0;overflow:hidden;break-inside:avoid;page-break-inside:avoid';
    part.surimonoWhole = complete;
  });
  // The first strip is the drawn element itself, so references to it (markers, the engine's style) stay in place.
  svg.after(...strips.slice(1));
  for (const part of strips.slice(1)) {
    checked.add(part);
    rendered?.add(part);
  }
  return strips.length;
}

// The height from the top margin of the heading right before the block (or before the one short paragraph that comes
// between them) to the top of the block, in the block's own CSS px; 0 when no heading leads to it. Short means at most
// 160 characters, as heading-keep.js counts an introduction.
function leadHeight(block) {
  const visible = element => element && getComputedStyle(element).display !== 'none';
  let previous = block.previousElementSibling;
  while (previous && !visible(previous)) previous = previous.previousElementSibling;
  if (previous && previous.matches('p') && previous.textContent.trim().length <= 160) {
    let before = previous.previousElementSibling;
    while (before && !visible(before)) before = before.previousElementSibling;
    previous = before && before.matches('h1,h2,h3,h4,h5,h6') ? before : null;
  } else if (!previous || !previous.matches('h1,h2,h3,h4,h5,h6')) {
    previous = null;
  }
  if (!previous || previous.offsetParent !== block.offsetParent) return 0;
  // With the heading's own top margin, which the print may keep at the head of a page.
  return Math.max(0, block.offsetTop - previous.offsetTop + (parseFloat(getComputedStyle(previous).marginTop) || 0));
}

// Where to cut a diagram into strips of at most `limit` units of its view box, and which of its parts each strip
// keeps; null when it cannot be cut without crossing a label or a node, or would cost too much to copy.
function stripPlan(svg, box, limit) {
  const frame = svg.getBoundingClientRect();
  if (!(frame.height > 0) || !(limit > 0)) return null;
  // At least this many strips, whatever the cuts: give up early when even they would not be allowed.
  const count = Math.ceil(box.height / limit);
  if (count > maxStrips || svg.getElementsByTagName('*').length * count > copyRemaining) return null;
  const unit = box.height / frame.height;
  const span = element => {
    const rect = element.getBoundingClientRect();
    return rect.height > 0 ? [box.y + (rect.top - frame.top) * unit, box.y + (rect.bottom - frame.top) * unit] : null;
  };
  const labels = Array.from(svg.querySelectorAll('text'), span).filter(Boolean);
  // Frames around groups (clusters, loops, packages) are taller than a strip and may be crossed; nodes and other
  // shapes not.
  const shapes = [
    ...Array.from(svg.querySelectorAll('g.node'), span).filter(Boolean),
    ...Array.from(svg.querySelectorAll('rect,ellipse,polygon,circle'), span)
      .filter(found => found && found[1] - found[0] < limit / 3),
  ];
  // A cluster's title belongs with the first node under it: a cut between them leaves the title alone at the foot
  // of a strip. Graphviz draws the nodes outside the cluster's group, so they are found inside its frame.
  const nodeBoxes = Array.from(svg.querySelectorAll('g.node'), node => node.getBoundingClientRect());
  for (const cluster of svg.querySelectorAll('g.cluster')) {
    const title = cluster.querySelector('text')?.getBoundingClientRect();
    const edge = cluster.querySelector('polygon,path,rect')?.getBoundingClientRect();
    if (!title || !edge || !(title.height > 0)) continue;
    const first = nodeBoxes.filter(node => node.left >= edge.left && node.right <= edge.right &&
      node.top >= title.bottom && node.bottom <= edge.bottom).sort((a, b) => a.top - b.top)[0];
    if (!first) continue;
    const together = [box.y + (title.top - frame.top) * unit, box.y + (first.bottom - frame.top) * unit];
    if (together[1] - together[0] < limit / 3) shapes.push(together);
  }
  // Merged once into sorted, disjoint intervals; a cut is any place outside them.
  const blocked = [];
  for (const [top, bottom] of [...labels, ...shapes].sort((a, b) => a[0] - b[0])) {
    const last = blocked[blocked.length - 1];
    if (last && top < last[1]) last[1] = Math.max(last[1], bottom);
    else blocked.push([top, bottom]);
  }
  // The interval that contains y, if any (binary search).
  const holding = y => {
    let low = 0, high = blocked.length - 1;
    while (low <= high) {
      const middle = (low + high) >> 1;
      const [top, bottom] = blocked[middle];
      if (y <= top) high = middle - 1;
      else if (y >= bottom) low = middle + 1;
      else return blocked[middle];
    }
    return null;
  };
  const end = box.y + box.height;
  const cuts = [box.y];
  while (end - cuts[cuts.length - 1] > limit) {
    const start = cuts[cuts.length - 1];
    const inside = holding(start + limit);
    const cut = inside ? inside[0] : start + limit;
    // A strip less than a third of a page would print mostly empty paper; such a diagram is reduced instead.
    if (cut <= start + limit * 0.3) return null;
    cuts.push(cut);
    if (cuts.length > maxStrips) return null;
  }
  // The last strip should hold labels, not just the end of a frame: move its cut up as far as the strip allows.
  if (cuts.length > 1 && !labels.some(([top]) => top >= cuts[cuts.length - 1])) {
    const floor = Math.max(end - limit, cuts[cuts.length - 2]);
    const inside = holding(floor);
    const earliest = inside ? inside[1] : floor;
    if (earliest < cuts[cuts.length - 1] && earliest > cuts[cuts.length - 2]) cuts[cuts.length - 1] = earliest;
  }
  cuts.push(end);
  const selector = 'g.node,g.edge,g.cluster,text';
  return {cuts, groups: {selector, spans: Array.from(svg.querySelectorAll(selector), span)}};
}
