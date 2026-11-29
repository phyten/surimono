// Runs in the retained surimono world after every engine has drawn, with `pageHeight` (CSS px of the printed body)
// and `slices` (whether a diagram may continue over several pages) given by the caller.
//
// A diagram no taller than a page stays whole: WebKit moves it to the next page rather than break it. A taller one
// used to be cut wherever the page ended, through a box or a line of text. It is now reduced to the page when that
// costs little, and otherwise printed at its full size in page-high strips, each cut where no label is crossed.
const rendered = globalThis.surimonoRenderedDiagrams;
const pieces = [];
{
  const zoom = parseFloat(getComputedStyle(document.documentElement).zoom) || 1;
  for (const svg of document.querySelectorAll('.mermaid-block > svg,.graphviz-block > svg,.plantuml-block > svg')) {
    const block = svg.parentElement;
    const view = svg.viewBox.baseVal;
    if (!(view && view.width > 0 && view.height > 0)) continue;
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
    const whole = Math.min(across, room / (box.height * unit));
    // Reducing a tall diagram to the page keeps it in one piece; past 70% of the size it would otherwise have,
    // its text becomes small enough that strips at that size read better.
    const cuts = slices && whole < across * 0.7 ? stripCuts(svg, box, room / (across * unit)) : [];
    const strips = cuts.length > 2;
    const scale = strips ? across : whole;
    if (block.classList.contains('graphviz-block') || block.classList.contains('plantuml-block')) {
      // A diagram reduced below half its size prints text too small to read; the print check says so.
      if (scale < 0.5) block.dataset.diagramScale = String(Math.max(1, Math.round(scale * 100)));
      else delete block.dataset.diagramScale;
    }
    if (!strips) {
      svg.style.width = natural * scale + 'px';
      svg.style.maxWidth = '100%';
      svg.style.height = 'auto';
      continue;
    }
    // The saved copy of every strip is the complete diagram, at the size of the complete diagram.
    const complete = svg.cloneNode(true);
    const parts = [];
    for (let at = 0; at + 1 < cuts.length; at++) {
      const part = at ? svg.cloneNode(true) : svg;
      const top = cuts[at], height = cuts[at + 1] - top;
      part.setAttribute('viewBox', `${box.x} ${top} ${box.width} ${height}`);
      part.setAttribute('width', natural);
      part.setAttribute('height', height * unit);
      part.style.cssText += `;width:${natural * scale}px;max-width:100%;height:auto;display:block;` +
        'margin-block:0;overflow:hidden;break-inside:avoid;page-break-inside:avoid';
      part.dataset.surimonoStrip = String(at);
      part.surimonoWhole = complete;
      parts.push(part);
    }
    // The first strip is the drawn element itself, so references to it (markers, the engine's style) stay in place.
    svg.after(...parts.slice(1));
    for (const part of parts.slice(1)) rendered?.add(part);
    pieces.push(parts.length);
  }
}
return JSON.stringify(pieces);

// Where to cut a diagram into strips of at most `limit` units of its view box: the lowest place in the second half
// of each strip that crosses no node and no label, or failing that no label, or failing that the limit itself.
function stripCuts(svg, box, limit) {
  const frame = svg.getBoundingClientRect();
  if (!(frame.height > 0)) return [];
  const unit = box.height / frame.height;
  const span = element => {
    const rect = element.getBoundingClientRect();
    return rect.height > 0 ? [box.y + (rect.top - frame.top) * unit, box.y + (rect.bottom - frame.top) * unit] : null;
  };
  const labels = Array.from(svg.querySelectorAll('text'), span).filter(Boolean);
  // Frames around groups (clusters, loops, packages) are taller than a strip and may be crossed.
  const shapes = Array.from(svg.querySelectorAll('g.node,rect,ellipse,polygon,circle'), span)
    .filter(found => found && found[1] - found[0] < limit / 3);
  const clear = (y, spans) => spans.every(([top, bottom]) => y <= top || y >= bottom);
  const cuts = [box.y];
  const end = box.y + box.height;
  while (end - cuts[cuts.length - 1] > limit) {
    const start = cuts[cuts.length - 1];
    let cut = null;
    for (const [spans, from] of [[[...labels, ...shapes], 0.5], [labels, 0.25]]) {
      for (let y = start + limit; y > start + limit * from && cut === null; y -= 0.5) {
        if (clear(y, spans)) cut = y;
      }
      if (cut !== null) break;
    }
    cuts.push(cut ?? start + limit);
    if (cuts.length > 200) return [];
  }
  cuts.push(end);
  return cuts;
}
