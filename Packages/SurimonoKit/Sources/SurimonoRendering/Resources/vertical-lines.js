// Coordinates sent back to Swift are page coordinates in CSS pixels, including the reader's zoom.
trace.call = 'initialize vertical strip';
const root = document.documentElement;
const body = document.body;
for (const element of [root, body]) {
    element.style.setProperty('writing-mode', 'horizontal-tb', 'important');
    element.style.setProperty('direction', 'ltr', 'important');
}
const strip = document.createElement('div');
strip.className = 'surimono-vertical';
const zoom = parseFloat(getComputedStyle(root).zoom) || 1;
strip.style.setProperty('--body-size', font + 'pt');
strip.style.setProperty('--content-width', (width / zoom) + 'px');
strip.style.setProperty('--content-height', (height / zoom) + 'px');
while (body.firstChild) strip.appendChild(body.firstChild);
body.appendChild(strip);

// Older WebKit reports DOMRects before CSS zoom. Compare a known physical length in the same coordinate system.
const probe = document.createElement('div');
probe.style.cssText = 'all:initial!important;position:absolute!important;height:100px!important';
body.appendChild(probe);
const unit = 100 * zoom / probe.getBoundingClientRect().height;
probe.remove();
// Report read-only fragment geometry in the same document coordinates as WKPDFConfiguration.rect.
let sliceAtX = () => 0;
globalThis.surimonoVerticalFragment = rect => ({
    slice: sliceAtX((rect.left + rect.right) / 2),
    x: (rect.left + window.scrollX) * unit, y: (rect.top + window.scrollY) * unit,
    width: rect.width * unit, height: rect.height * unit
});

// Keep additions bounded even if a short source produces a very large DOM.
const limit = 250000;
let wrappers = strip.querySelectorAll('.explicit-tcy,.tcy,.upright-digit').length;
function wrapper(tag, className) {
    if (++wrappers > limit) throw new Error('Vertical layout exceeds the fragment limit');
    const element = document.createElement(tag);
    element.className = className;
    return element;
}

// A LaTeX class with chapters restarts its note numbers in each chapter. The notes collected at the end then
// repeat them, so each chapter's notes open under the chapter's number.
trace.call = 'label chapter notes';
for (const note of strip.querySelectorAll('.footnotes li[data-latex-note-chapter]')) {
    const label = note.dataset.latexNoteChapter;
    if (!label) continue;
    const heading = wrapper('li', 'vertical-note-chapter');
    for (const part of label.split(/(\d{1,2})/u)) {
        if (!part) continue;
        if (/^\d+$/u.test(part)) heading.appendChild(wrapper('span', 'tcy')).textContent = part;
        else heading.append(part);
    }
    note.before(heading);
}

// pTeX and jlreq turn a LaTeX display formula along the vertical line, with its number at the foot of the line.
// Such a formula takes the columns of its height, instead of the columns of its width as an upright box would.
trace.call = 'turn display formulas';
const turnedFormulas = body.classList.contains('format-latex')
    ? [...strip.querySelectorAll('.math-block')].filter(block =>
        !block.parentElement.closest('.math-block,table,figure,li,.explicit-tcy,.footnotes'))
    : [];
for (const block of turnedFormulas) {
    const turn = wrapper('div', 'vertical-display-formula');
    block.replaceWith(turn);
    turn.appendChild(block);
}

// The pre holding a plain-text document inherits the body's type and remains in vertical flow.
const horizontal = 'pre:not(.surimono-plain),table,figure,img,.math-block,.math-display,'
    + '.mermaid-block,.graphviz-block,.plantuml-block';
trace.call = 'wrap horizontal boxes';
for (const box of strip.querySelectorAll(horizontal)) {
    if (box.closest('.explicit-tcy,.vertical-display-formula')) continue;
    if (box.localName === 'pre') box.classList.add('vertical-code');
    if (box.parentElement.closest('.horizontal-box')) continue;
    const line = wrapper('div', 'horizontal-box-line');
    box.replaceWith(line);
    line.appendChild(box);
    box.classList.add('horizontal-box');
}
// Keep structured runs atomic. Plain short labels share the surrounding prose's one-cell advance.
for (const run of strip.querySelectorAll('.explicit-tcy')) {
    if (!run.parentElement.closest('.explicit-tcy,.horizontal-box') && !run.childElementCount &&
        /^(?:[A-Za-z0-9]{1,3}|[!?]{2})$/u.test(run.textContent)) run.classList.replace('explicit-tcy', 'tcy');
}
// Real separator and label boxes give the capture pass measurable ink.
trace.call = 'prepare vertical notes';
for (const list of strip.querySelectorAll('section.footnotes > ol')) {
    const rule = wrapper('hr', 'vertical-note-rule');
    list.before(rule);
    let number = list.start;
    for (const item of list.children) {
        if (item.localName !== 'li' || item.classList.contains('vertical-note-chapter')) continue;
        if (item.hasAttribute('value')) number = item.value;
        if (item.style.listStyleType !== 'none') {
            const label = wrapper('span', 'vertical-note-number');
            label.dataset.number = String(number);
            if (number >= 10 && number < 100) {
                // WebKit can stack the digits of generated content when printing. Use the same inline run as prose.
                const digits = wrapper('span', 'tcy');
                digits.textContent = label.dataset.number;
                label.append(digits);
            } else if (number >= 0 && number < 10) {
                label.classList.add('vertical-single-number');
            } else {
                item.style.setProperty('--note-label-width', label.dataset.number.length + 'ch');
            }
            item.classList.add('vertical-numbered-note');
            const leading = [...item.childNodes].find(n => n.nodeType === Node.ELEMENT_NODE || n.textContent.trim());
            if (leading?.localName === 'p') leading.prepend(label);
            else item.prepend(label);
        }
        ++number;
    }
}
// A shoulder mark belongs to its base even at a line break. Take one whole grapheme
// so that combining marks and variation selectors stay on the same piece of paper.
const segments = new Intl.Segmenter('ja', {granularity: 'grapheme'});
for (const note of strip.querySelectorAll('sup.footnote-ref')) {
    if (note.closest('.horizontal-box,.explicit-tcy')) continue;
    let base = note.previousSibling;
    const whole = '.explicit-tcy,.tcy,.upright-digit,ruby,.math-inline,img,svg';
    while (base?.matches?.('a,b,code,del,em,i,mark,s,small,span,strong,sub,sup,u') && !base.matches(whole)) {
        base = base.lastChild;
    }
    if (base?.nodeType === Node.TEXT_NODE && /\S$/u.test(base.data)) {
        const last = segments.segment(base.data).containing(base.length - 1);
        if (last.index) base = base.splitText(last.index);
    } else if (!base?.matches?.(whole)) continue;
    // Keep the final glyph's formatting and link, without nesting the note link
    // inside the author's link or making a whole emphasized passage unbreakable.
    while (base.parentElement !== note.parentElement) {
        const parent = base.parentElement;
        if (!base.previousSibling) {
            base = parent;
            continue;
        }
        if (++wrappers > limit) throw new Error('Vertical layout exceeds the fragment limit');
        const tail = parent.cloneNode(false);
        tail.removeAttribute('id');
        tail.removeAttribute('name');
        parent.after(tail);
        tail.append(base);
        base = tail;
    }
    const group = wrapper('span', 'vertical-note-base');
    base.before(group);
    group.append(base, note);
}

// Shape horizontally, include ink outside the nominal math box (e.g. subscripts), then
// turn the entire SVG once. Reserve one body cell across the line, including for tall formulas.
const formulas = [...strip.querySelectorAll('.math-inline > svg')].filter(svg => !svg.closest('.horizontal-box,.explicit-tcy'));
for (const svg of formulas) svg.parentElement.classList.add('vertical-inline-formula');
// Request the vertical glyphs and math faces before measuring their final advances.
strip.getBoundingClientRect();
trace.call = 'document.fonts.ready';
await document.fonts.ready;
// The turned formula's thickness across the lines is its height, read before the turn is applied.
trace.call = 'measure turned formulas';
const turnedHeights = turnedFormulas.map(block => block.getBoundingClientRect().height * unit / zoom);
turnedFormulas.forEach((block, i) => {
    const turn = block.parentElement;
    turn.style.blockSize = turnedHeights[i] + 'px';
    turn.style.setProperty('--turned-height', turnedHeights[i] + 'px');
    turn.classList.add('turned');
});
trace.call = 'inline SVG getBBox';
const formulaSizes = formulas.map(svg => {
    const vb = svg.viewBox.baseVal;
    if (!vb.width || !vb.height) return null;
    const ink = svg.getBBox();
    const x = Math.min(vb.x, ink.x), y = Math.min(vb.y, ink.y);
    const w = Math.max(vb.x + vb.width, ink.x + ink.width) - x;
    const h = Math.max(vb.y + vb.height, ink.y + ink.height) - y;
    const em = parseFloat(getComputedStyle(svg.parentElement).fontSize);
    const scale = Math.min(svg.width.baseVal.value / vb.width, em / h, height / zoom / w);
    return {x,y,w,h,scale};
});
formulas.forEach((svg, i) => {
    const size = formulaSizes[i];
    if (!size) {
        svg.parentElement.classList.remove('vertical-inline-formula');
        return;
    }
    const {x,y,w,h,scale} = size;
    svg.setAttribute('viewBox', [x,y,w,h].join(' '));
    svg.style.width = svg.parentElement.style.height = (w * scale) + 'px';
    svg.style.height = (h * scale) + 'px';
});
const atomic = '.vertical-title-space,.explicit-tcy,.horizontal-box,.vertical-display-formula,.vertical-inline-formula,.vertical-note-base,.vertical-note-number,ruby,.tcy,svg,canvas,input,hr';
const excluded = 'style,script,template,noscript';
const heading = 'h1,h2,h3,h4,h5,h6';
// LaTeX titles and sections also use heading tags. Only the reader knows which command opened a chapter.
const latex = body.classList.contains('format-latex');
const chapter = latex ? '[data-latex-heading="chapter"],template[data-latex-break] + h2[id^="sec-"]' : 'h1';
const annotations = latex ? 'em,.kenten,.bousen' : 'em';
const breaksChapters = latex ? body.dataset.latexChapters === 'true' : booklet;
// The reader marks what TeX ships on a page of its own. A separate title and an explicit page break end the
// page after them; contents, lists and the bibliography of a class with chapters open one like a chapter.
// \newpage ends only the row in the two-row layout (TeX's column); \clearpage, \include and the book matter end
// the page. An opening side is not padded with a blank page here, so right and left start the next page.
const breakAfter = latex
    ? '.latex-pagebreak,[data-latex-break],.latex-titlepage,body[data-latex-title-layout="separate"] .latex-title-block,'
        + 'body[data-latex-chapters="true"]:not([data-latex-title-layout]) .latex-title-block' : null;
const breakBefore = latex ? '[data-latex-chapter-opening]' : null;
// A title page of its own is centred across the page (tategaki.css). The page is cut at its first measured band,
// so the room before the title is held by an empty band of its own, grown by the flex layout.
if (latex) {
    const titles = 'body[data-latex-title-layout="separate"] .latex-title-block,'
        + 'body[data-latex-chapters="true"]:not([data-latex-title-layout]) .latex-title-block';
    for (const block of strip.querySelectorAll(titles)) {
        for (const end of ['prepend', 'append']) {
            const space = document.createElement('div');
            space.className = 'vertical-title-space';
            space.setAttribute('aria-hidden', 'true');
            block[end](space);
        }
    }
}
const breakKind = element => element.dataset.latexBreak === 'column' ? 'column' : 'page';

const range = document.createRange();
function paintBounds(element, box = element.getBoundingClientRect()) {
    // Orthogonal and absolutely positioned children can paint beyond their parent's border box.
    range.selectNodeContents(element);
    const ink = range.getBoundingClientRect();
    if (!ink.width || !ink.height) return box;
    if (!box.width || !box.height) return ink;
    const x = Math.min(box.left, ink.left), y = Math.min(box.top, ink.top);
    return new DOMRect(x, y, Math.max(box.right, ink.right)-x, Math.max(box.bottom, ink.bottom)-y);
}

// Measure first and then change zoom together. Interleaving reads and writes lays out the entire novel for each box.
const fits = [];
const readableBoxes = new WeakSet();
const retryAtFloor = [];
const bodyFont = parseFloat(getComputedStyle(strip).fontSize);
trace.call = 'fit boxes / Range bounds';
for (const box of strip.querySelectorAll(atomic)) {
    if (box.parentElement.closest(atomic)) continue;
    const rect = paintBounds(box);
    if (!rect.width || !rect.height) continue;
    const line = box.closest('.horizontal-box-line');
    const padding = line ? 2 * parseFloat(getComputedStyle(line).paddingTop) * zoom : 0;
    const scale = Math.min(width / (rect.width * unit), Math.max(1, height - padding) / (rect.height * unit));
    if (scale >= 1) continue;
    const textBoxes = box.matches('table,pre') ? [box] : [...box.querySelectorAll('table,pre')];
    if (line && textBoxes.length) {
        // Sequoia can report a zoomed descendant's DOMRect in its own coordinate system.
        // Reduce the actual type size instead, then measure the reflowed rows on the strip.
        const floors = [];
        for (const textBox of textBoxes) {
            const natural = parseFloat(getComputedStyle(textBox).fontSize);
            const floor = Math.min(natural, bodyFont * 0.7);
            const size = Math.max(floor, natural * scale);
            fits.push([textBox, 'fontSize', size + 'px']);
            if (size > floor) floors.push([textBox, floor]);
        }
        if (floors.length) retryAtFloor.push([box, floors]);
        readableBoxes.add(box);
    } else {
        fits.push([box, 'zoom', scale * (parseFloat(getComputedStyle(box).zoom) || 1)]);
    }
}
for (const [box, property, value] of fits) box.style[property] = value;
// Borders and authored cell sizes need not shrink with the font. Try the floor
// before reserving a continuation row for a box that could still fit in one.
function overflowsRow(rect) {
    return rect.height * unit > height || rect.width * unit > width;
}
const retries = retryAtFloor.filter(([box]) => overflowsRow(paintBounds(box)));
for (const [, floors] of retries) {
    for (const [box, floor] of floors) box.style.fontSize = floor + 'px';
}

// The parent flows right to left. Its block advance is the horizontal box's
// physical width, irrespective of the box's height or an orthogonal intrinsic size.
const boxes = [...strip.querySelectorAll('.horizontal-box-line > .horizontal-box')];
const widths = boxes.map(box => paintBounds(box).width * unit / zoom);
boxes.forEach((box, i) => box.parentElement.style.blockSize = widths[i] + 'px');

// A collapsible space usually already has zero advance at a soft break. Preserve that
// break opportunity if a WebKit version leaves a residual advance. Work in batches so a
// changed break can restore a gap that has moved back into the middle of the next line.
const gaps = [...strip.querySelectorAll('.aki,.v-before-open,.v-pair-space')];
const pairs = [];
for (const gap of gaps) {
    if (!gap.dataset.pair || !gap.nextElementSibling?.matches('.v-half')) continue;
    const [close, open] = gap.dataset.pair;
    if (inkEdges[close] === undefined || inkEdges[open] === undefined) continue;
    const kern = inkEdges[close] - inkEdges[open];
    gap.style.setProperty('--pair-kern', kern + 'em');
    pairs.push({gap, opener:gap.nextElementSibling, advance:0.5+kern});
}
function neighboringUnit(gap, forward) {
    const root = gap.closest('p,pre,li,h1,h2,h3,h4,h5,h6,blockquote') || strip;
    let n = gap;
    while (n !== root) {
        const sibling = forward ? n.nextSibling : n.previousSibling;
        if (!sibling) { n = n.parentNode; continue; }
        n = sibling;
        while (n.nodeType === Node.ELEMENT_NODE) {
            if (n.matches('br,' + excluded)) return null;
            if (n.matches(atomic + ',code')) return () => n.getBoundingClientRect();
            const child = forward ? n.firstChild : n.lastChild;
            if (!child) break;
            n = child;
        }
        if (n.nodeType === Node.TEXT_NODE && n.length) {
            const at = forward ? 0 : n.length - 1;
            return () => {
                range.setStart(n, at); range.setEnd(n, at + 1);
                return range.getBoundingClientRect();
            };
        }
    }
    return null;
}
function stabilizeEdges() {
    const edges = gaps.map(gap => [neighboringUnit(gap, false), neighboringUnit(gap, true)]);
    for (let pass = 0; gaps.length && pass < 3; ++pass) {
        const changes = [], suppressedPositions = [], unstableLines = [];
        for (const [i,gap] of gaps.entries()) {
            const a = edges[i][0]?.(), b = edges[i][1]?.();
            const edge = !a || !b || (a.width && b.width && (a.right <= b.left || b.right <= a.left));
            const suppressed = gap.classList.contains('v-edge');
            const used = suppressed || [...gap.getClientRects()].some(r => r.height > 0);
            const changed = Boolean(edge && used) !== suppressed;
            if (changed) changes.push(gap);
            if (pass === 2 && (changed || suppressed)) {
                for (const rect of [a,b]) {
                    if (!rect?.width) continue;
                    if (changed) unstableLines.push((rect.left + rect.right)/2);
                    if (suppressed) suppressedPositions.push([rect,gap]);
                }
            }
        }
        if (!changes.length) break;
        if (pass < 2) {
            for (const gap of changes) gap.classList.toggle('v-edge');
            continue;
        }
        // Restore native spacing throughout a fluctuating line, including its other end.
        // Sweep the fractional column positions once after reading all of the geometry.
        const restore = new Set(changes);
        unstableLines.sort((a,b) => a-b);
        suppressedPositions.sort(([a],[b]) => a.left-b.left);
        let line = 0;
        for (const [rect,gap] of suppressedPositions) {
            while (line < unstableLines.length && unstableLines[line] < rect.left) ++line;
            if (line < unstableLines.length && unstableLines[line] <= rect.right) restore.add(gap);
        }
        for (const gap of restore) gap.classList.remove('v-edge');
    }
}

// Justification may stretch the boundary between two full-width punctuation glyphs.
// Keep the half-cell ink gap on the same line without suppressing a legal break between them.
function positionPairedOpeners() {
    for (const {opener} of pairs) opener.style.top = '';
    const offsets = pairs.map(({gap,opener,advance}) => {
        const previous = neighboringUnit(gap, false)?.();
        range.selectNodeContents(opener);
        const current = range.getBoundingClientRect();
        if (!previous || current.left >= previous.right || previous.left >= current.right) return 0;
        const em = parseFloat(getComputedStyle(opener).fontSize);
        return Math.min(0, em * advance - (current.top - previous.top) * unit / zoom);
    });
    pairs.forEach(({opener},i) => { if (offsets[i] < -0.01) opener.style.top = offsets[i] + 'px'; });
}

function layoutRect(el) {
    if (el.matches('ruby,.vertical-note-base')) {
        let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
        for (const child of el.childNodes) {
            if (child.matches?.('rt,rp,sup.footnote-ref')) continue;
            range.selectNodeContents(child);
            const rect = range.getBoundingClientRect();
            if (!rect.width || !rect.height) continue;
            left = Math.min(left, rect.left); right = Math.max(right, rect.right);
            top = Math.min(top, rect.top); bottom = Math.max(bottom, rect.bottom);
        }
        if (right > left) return new DOMRect(left, top, right-left, bottom-top);
    }
    return el.getBoundingClientRect();
}
// Leading space belongs between blocks. Keeping the absolute strip positions preserves it inside
// a row, while a capture that starts with a heading can begin at its text just like a body line.
function headingRight(element, rect) {
    range.selectNodeContents(element);
    const content = range.getBoundingClientRect();
    if (content.width) return Math.min(rect.right, content.right);
    const padding = parseFloat(getComputedStyle(element).paddingRight) * zoom / unit;
    return Math.max(rect.left, rect.right - padding);
}
globalThis.surimonoVerticalX = element => {
    const rect = element.getBoundingClientRect();
    const right = element.matches(heading) ? headingRight(element, rect) : rect.right;
    return (right + window.scrollX) * unit;
};
let originX, originY;
// Measure rows on the intact table so column widths, captions and spanning cells
// keep their original positions. Code may have syntax spans across a printed line.
function horizontalBreaks(box, stripTop, trace) {
    trace.call = 'horizontal rows / getBoundingClientRect';
    const intervals = [];
    function include(rect) {
        if (rect.height <= 0 || rect.width <= 0) return;
        if (intervals.length >= limit) throw new Error('Vertical layout exceeds the fragment limit');
        intervals.push([rect.top, rect.bottom]);
    }
    for (const el of box.querySelectorAll('tr,td[rowspan],th[rowspan],img,svg,br')) include(el.getBoundingClientRect());
    trace.call = 'horizontal text / Range.getClientRects';
    const text = document.createTreeWalker(box, NodeFilter.SHOW_TEXT);
    for (let n = text.nextNode(); n; n = text.nextNode()) {
        if (n.parentElement.closest('tr,svg,style,script')) continue;
        range.selectNodeContents(n);
        for (const rect of range.getClientRects()) include(rect);
    }
    intervals.sort((a,b) => a[0]-b[0]);
    const cuts = [];
    let bottom;
    for (const [top,end] of intervals) {
        if (bottom !== undefined && top >= bottom - 0.01) cuts.push(((bottom + top)/2 - stripTop) * unit);
        bottom = Math.max(bottom ?? end, end);
    }
    return cuts;
}
// The compositor needs sRGB components, not pixels. Canvas readback can fail
// even for a 1x1 swatch when WebKit has no readable graphics buffer.
function srgbComponents(value) {
    const rgb = /^rgba?\(([^)]+)\)$/.exec(value);
    const components = rgb || /^color\(srgb ([^)]+)\)$/.exec(value);
    if (!components) return null;
    const channels = components[1].trim().split(/[\s,/]+/).map((part, i) => {
        const scale = part.endsWith('%') ? 100 : (rgb && i < 3 ? 255 : 1);
        return part === 'none' ? 0 : Math.max(0, Math.min(1, parseFloat(part) / scale));
    });
    if (channels.length === 3) channels.push(1);
    return channels.length === 4 && channels.every(Number.isFinite) ? channels : null;
}
function ruleColor(value) {
    const color = srgbComponents(value);
    if (color) return color;
    // Let the CSS engine convert wide-gamut colors before handing them to Quartz.
    // Keep the probe outside the strip so it cannot become part of a printed row.
    const probe = document.createElement('span');
    probe.style.cssText = 'all:initial!important;display:none!important;color:#888!important';
    probe.style.setProperty('color', 'color(from ' + value + ' srgb r g b / alpha)', 'important');
    body.appendChild(probe);
    try {
        // If WebKit cannot serialize a color, keep the table readable with the theme's gray rule.
        return srgbComponents(getComputedStyle(probe).color) ?? [8/15, 8/15, 8/15, 1];
    } finally {
        probe.remove();
    }
}
// A distinct longtable header is normally hidden. Measure and capture its own rows in the
// original table so the theme, column tracks and spans also apply to the continuation.
const alternateHeads = [];
let restoreHead;
globalThis.surimonoShowVerticalTableHead = (index, sourceX = 0) => {
    restoreHead?.();
    restoreHead = null;
    const template = alternateHeads[index];
    if (!template) return null;
    const table = template.parentElement, first = table.tHead;
    const origin = (first || table).getBoundingClientRect();
    const x = origin.left + scrollX, y = origin.top + scrollY;
    const firstStyle = first?.style.cssText, templateStyle = template.style.cssText, tableStyle = table.style.cssText;
    const width = getComputedStyle(table).width;
    restoreHead = () => {
        template.hidden = true;
        table.style.cssText = tableStyle;
        template.style.cssText = templateStyle;
        if (first) first.style.cssText = firstStyle;
    };
    table.style.setProperty('width', width, 'important');
    if (first) first.style.setProperty('display', 'none', 'important');
    template.hidden = false;
    template.style.setProperty('display', 'table-header-group', 'important');
    const rect = template.getBoundingClientRect();
    // An unbreakable label can still force the sample wider. Project the entire matching
    // horizontal interval into the original column instead of cropping the end of the label.
    const scaleX = rect.width / origin.width || 1;
    const left = (rect.left + scrollX) * unit + (sourceX - x * unit) * scaleX;
    return [left, (rect.top + scrollY - y) * unit, rect.height * unit, scaleX];
};
// Resolve the authored lower edge in strips: a rowspan can own the final edge
// even when its cell is not part of the last row's DOM children.
const collapsedBorderRank = ['none','inset','groove','outset','ridge','dotted','dashed','solid','double'];
// WebKit supplies no DOMRects for <col> or <colgroup>. Locate their logical
// boundaries using cells that actually expose each edge, never equal-width guesses.
function tableColumns(table, bounds, rtl) {
    const columns = [], groups = [];
    let offset = 0;
    for (const group of table.querySelectorAll(':scope > colgroup')) {
        const groupStart = offset;
        const children = group.querySelectorAll(':scope > col');
        if (!children.length) offset += group.span;
        for (const element of children) {
            const start = offset;
            offset += element.span;
            columns.push({start, end: offset, element, group});
        }
        groups.push({start: groupStart, end: offset, element: group});
    }
    if (!groups.length) return [[], []];
    if (columns.length + groups.length > limit) throw new Error('Vertical layout exceeds the fragment limit');
    const wanted = new Set([...columns, ...groups].flatMap(c => [c.start, c.end]));
    const edges = new Map();
    const remember = (index, x) => {
        if (wanted.delete(index)) edges.set(index, Math.min(bounds.right, Math.max(bounds.left, x)));
    };
    remember(0, rtl ? bounds.right : bounds.left);
    let group, active = [], seen = 0;
    for (const row of table.rows) {
        if (!wanted.size) break;
        if (row.parentElement !== group) { group = row.parentElement; active = []; }
        const index = row.sectionRowIndex;
        active = active.filter(a => a.until > index).sort((a,b) => a.start - b.start);
        let col = 0, span = 0;
        const next = [];
        for (const cell of row.cells) {
            if (++seen > limit) throw new Error('Vertical layout exceeds the fragment limit');
            const r = cell.getBoundingClientRect();
            // Zero-width layout cells still occupy logical tracks. Hidden, non-layout cells do not.
            if ((!r.width || !r.height) && !cell.getClientRects().length) continue;
            while (active[span] && active[span].start <= col) {
                col = Math.max(col, active[span++].end);
            }
            const end = col + cell.colSpan;
            remember(col, rtl ? r.right : r.left);
            remember(end, rtl ? r.left : r.right);
            if (cell.rowSpan !== 1) {
                next.push({start: col, end, until: cell.rowSpan === 0 ? group.rows.length : index + cell.rowSpan});
            }
            col = end;
        }
        active = active.concat(next);
    }
    // In a fixed table, explicitly sized columns can expose an otherwise hidden colspan edge.
    // Accept those sizes only when they reconcile with the actual measured group width.
    if (wanted.size && getComputedStyle(table).tableLayout === 'fixed') {
        const explicit = new Map();
        for (const col of columns) {
            if (!explicit.has(col.group)) explicit.set(col.group, []);
            explicit.get(col.group).push(col);
        }
        for (const group of groups) {
            const x1 = edges.get(group.start), x2 = edges.get(group.end);
            const children = explicit.get(group.element) ?? [];
            if (x1 === undefined || x2 === undefined || !children.length) continue;
            const widths = children.map(c => {
                const used = getComputedStyle(c.element).width;
                // WebKit also reports a zero used width for columns with no layout rectangle.
                const value = parseFloat(used) > 0 ? used : c.element.style.width;
                return c.end - c.start === 1 && value.endsWith('px') ? parseFloat(value) * zoom / unit : NaN;
            });
            const total = widths.reduce((sum, w) => sum + w, 0);
            if (!Number.isFinite(total) || total <= 0 || Math.abs(total - Math.abs(x2-x1)) > 1) continue;
            let advance = 0;
            for (let i = 0; i < children.length - 1; ++i) {
                advance += widths[i];
                remember(children[i].end, x1 + (x2-x1) * advance / total);
            }
        }
    }
    // Group bounds can be known even when colspan hides a boundary between its columns.
    return [columns, groups].map(entries => entries.flatMap(c => {
        const x1 = edges.get(c.start), x2 = edges.get(c.end);
        if (x1 === undefined || x2 === undefined || x1 === x2) return [];
        return [{left: Math.min(x1,x2), right: Math.max(x1,x2), element: c.element}];
    }));
}
function tableClosingRules(table, bounds, group, row) {
    const style = new Map();
    const colors = new Map();
    function css(element) {
        if (!element) return null;
        if (!style.has(element)) style.set(element, getComputedStyle(element));
        return style.get(element);
    }
    const outer = css(table);
    const collapsed = outer.borderCollapse === 'collapse';
    function resolve(cell, column, columnGroup) {
        const fallback = css(cell) || outer;
        let winner, width = 0, rank = 0;
        // Collapsed ties go to the more specific owner. Separate tables prefer their own edge.
        const candidates = collapsed ? [table, columnGroup, column, group, row, cell] : [cell, table];
        for (const element of candidates) {
            if (!element) continue;
            const candidate = css(element);
            const kind = candidate.borderBottomStyle;
            if (kind === 'hidden' && collapsed) return {ruleWidth: 0, color: [0, 0, 0, 0]};
            const points = parseFloat(candidate.borderBottomWidth);
            const candidateRank = collapsedBorderRank.indexOf(kind);
            if (!(points > 0) || candidateRank <= 0) continue;
            if (collapsed && (points < width || (points === width && candidateRank < rank))) continue;
            winner = candidate;
            width = points;
            rank = candidateRank;
        }
        const color = (winner || fallback).borderBottomColor;
        if (!colors.has(color)) colors.set(color, ruleColor(color));
        return {ruleWidth: (winner ? width : 2/3) * zoom, color: colors.get(color)};
    }
    // A separate table already has an independent outer border. Preserve the
    // continuous closing rule across its spacing when only cell borders exist.
    if (!collapsed || !row || !bounds.width) {
        return [{inset: 0, width: bounds.width * unit, ...resolve(row?.cells[0], null, null)}];
    }

    const last = row.sectionRowIndex;
    function track(element, columnGroup) {
        const r = element.getBoundingClientRect();
        return {left: Math.max(bounds.left, r.left), right: Math.min(bounds.right, r.right), element, columnGroup};
    }
    const cells = [...row.cells].map(cell => track(cell, null));
    // Only cells with a rowspan can reach the final row from earlier in this group.
    for (const cell of group.querySelectorAll(':scope > tr > :is(td,th)[rowspan]')) {
        const owner = cell.parentElement;
        if (owner.sectionRowIndex < last && (cell.rowSpan === 0 || owner.sectionRowIndex + cell.rowSpan > last)) {
            cells.push(track(cell, null));
        }
    }
    const [columns, columnGroups] = tableColumns(table, bounds, outer.direction === 'rtl');
    // Build a common boundary list for colspan / colgroup edges. Track cursors advance
    // along increasing physical x, so the sweep doesn't compare every cell to every column.
    if (cells.length + columns.length + columnGroups.length > limit) throw new Error('Vertical layout exceeds the fragment limit');
    const tracks = [cells, columns, columnGroups].map(entries => entries.filter(t => t.right > t.left));
    for (const entries of tracks) entries.sort((a,b) => a.left - b.left || a.right - b.right);
    function side(property, choose) {
        const owners = [table, group, row, ...tracks.map(entries => choose(entries)?.element)];
        const width = owners.reduce((w, owner) => Math.max(w, parseFloat(css(owner)?.[property]) || 0), 0);
        return (width / 2 + 1) * zoom / unit;
    }
    const leftEdge = side('borderLeftWidth', entries => entries[0]);
    const rightEdge = side('borderRightWidth', entries => entries.at(-1));
    for (const entries of tracks) {
        const first = entries[0], last = entries.at(-1);
        // Include the outer half of the winning edge, not unoccupied logical columns.
        if (first && first.left - bounds.left <= leftEdge) first.left = bounds.left;
        if (last && bounds.right - last.right <= rightEdge) last.right = bounds.right;
    }
    const edges = [bounds.left, bounds.right];
    for (const entries of tracks) {
        for (const t of entries) if (t.right > t.left) edges.push(t.left, t.right);
    }
    edges.sort((a,b) => a-b);
    const cursor = tracks.map(() => 0);
    function at(x, index) {
        const list = tracks[index];
        while (cursor[index] < list.length && list[cursor[index]].right <= x) ++cursor[index];
        const t = list[cursor[index]];
        return t && t.left <= x ? t : null;
    }
    const result = [];
    for (let i = 1; i < edges.length; ++i) {
        const left = edges[i-1], right = edges[i];
        if (right <= left) continue;
        const x = (left + right) / 2;
        const rule = resolve(at(x, 0)?.element, at(x, 1)?.element, at(x, 2)?.element);
        const width = (right - left) * unit;
        const previous = result.at(-1);
        if (previous && previous.ruleWidth === rule.ruleWidth && previous.color.every((c, j) => c === rule.color[j])) {
            previous.width += width;
        } else {
            result.push({inset: (left - bounds.left) * unit, width, ...rule});
        }
    }
    return result;
}
function tableRegion(table, paint, stripTop, trace) {
    trace.call = 'table/header getBoundingClientRect';
    const r = table.getBoundingClientRect();
    const repeats = !table.hasAttribute('data-flow-omit-table-head');
    const first = table.tHead?.getBoundingClientRect();
    const template = repeats && table.querySelector(':scope > [data-latex-repeat-head][hidden]');
    const head = repeats && (first || (template && r));
    let headHeight = head ? head.height * unit : null, headTemplate;
    if (template) {
        headTemplate = alternateHeads.push(template) - 1;
        try { headHeight = globalThis.surimonoShowVerticalTableHead(headTemplate)[2]; }
        finally { globalThis.surimonoShowVerticalTableHead(-1); }
    }
    let lastGroup, lastRow;
    for (const group of [table.tFoot, ...[...table.tBodies].reverse()]) {
        if (!group || group.hidden || !group.getClientRects().length) continue;
        const row = [...group.rows].findLast(row => row.getBoundingClientRect().height > 0);
        if (row) { lastGroup = group; lastRow = row; break; }
    }
    trace.call = 'table bottom border computed style';
    const ruleSegments = tableClosingRules(table, r, lastGroup, lastRow);
    const ruleWidth = ruleSegments.reduce((width, rule) => Math.max(width, rule.ruleWidth), 0);
    return {leftInset: (r.left - paint.left) * unit + 1, width: r.width * unit,
        top: (r.top - stripTop) * unit, bottom: (r.bottom - stripTop) * unit,
        headTop: head ? (head.top - stripTop) * unit : null, headHeight, headTemplate,
        firstHeadEnd: template ? ((first?.bottom ?? r.top) - stripTop) * unit : undefined,
        ruleWidth, ruleSegments};
}
function measureLayout(trace) {
    alternateHeads.length = 0;
    trace.call = 'stabilize line edges';
    strip.style.left = '';
    strip.style.top = '';
    stabilizeEdges();
    trace.call = 'position paired openers';
    positionPairedOpeners();
    const bands = [];
    originX = window.scrollX;
    const stripTop = strip.getBoundingClientRect().top;
    // null, 'column' or 'page': a page break wins over a column break waiting for the same band.
    let pendingBreak = null;
    let openBreak = null;
    function request(kind) { if (pendingBreak !== 'page') pendingBreak = kind; }
    function add(rect, keepNext, paint = rect, rightInk = 0, chapter = false, continuation) {
        if (!rect.width || !rect.height) return;
        if (bands.length >= limit) throw new Error('Vertical layout exceeds the fragment limit');
        chapter ||= pendingBreak === 'page';
        const columnBreak = !chapter && pendingBreak === 'column' || undefined;
        pendingBreak = null;
        // Keep the line advance independent of the ink allowance, even when two neighboring
        // lines' ruby or emphasis marks overlap. Both use the same fractional CSS coordinates.
        bands.push({start: -(rect.right + originX) * unit, end: -(rect.left + originX) * unit,
            keepNext, chapter, columnBreak, continuation, ink: {start: -(paint.right + originX) * unit - rightInk - 1,
                end: -(paint.left + originX) * unit + 1, top: (paint.top - stripTop) * unit,
                bottom: (paint.bottom - stripTop) * unit}});
    }
    function emphasisInk(emphasis) {
        return emphasis && !emphasis.hasAttribute('data-vertical-latin')
            ? parseFloat(getComputedStyle(emphasis).fontSize) * zoom * 0.5 : 0;
    }
    const walker = document.createTreeWalker(strip, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
        acceptNode(n) {
            // A break template has no layout, but it is where the reader put the book matter's page break.
            if (n.nodeType === Node.ELEMENT_NODE && n.matches(excluded))
                return latex && n.matches('template[data-latex-break]') ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
            if (n.parentElement.closest(atomic)) return NodeFilter.FILTER_REJECT;
            return NodeFilter.FILTER_ACCEPT;
        }
    });
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
        trace.call = 'measure band / DOM bounds';
        if (openBreak && !openBreak.contains(n)) {
            request(breakKind(openBreak));
            openBreak = null;
        }
        if (n.nodeType === Node.ELEMENT_NODE) {
            if (breakAfter && n.matches(breakAfter)) openBreak = n;
            if (breakBefore && n.matches(breakBefore)) request('page');
            if (n.localName === 'template') continue;
        }
        if (n.nodeType === Node.TEXT_NODE) {
            trace.call = 'measure text / Range.getClientRects';
            const parent = n.parentElement;
            const keep = !!parent.closest(heading);
            const extra = emphasisInk(parent.closest(annotations));
            // A plain-text book can be a single text node. Bound each temporary DOMRectList.
            for (let offset = 0; offset < n.length; offset += 32768) {
                range.setStart(n, offset);
                range.setEnd(n, Math.min(n.length, offset + 32768));
                for (const rect of range.getClientRects()) add(rect, keep, rect, extra);
            }
        } else if (n.matches(heading)) {
            // Keep the trailing space with the heading, without joining it to the next block at a shared edge.
            const rect = n.getBoundingClientRect();
            const right = headingRight(n, rect);
            const layout = new DOMRect(rect.left, rect.top, right - rect.left, rect.height);
            add(layout, true, layout, 0, breaksChapters && n.matches(chapter));
        } else if (n.matches('blockquote')) {
            const rect = n.getBoundingClientRect();
            const style = getComputedStyle(n);
            const firstLine = parseFloat(style.paddingRight) + parseFloat(style.borderRightWidth) + parseFloat(style.lineHeight);
            const reserved = Math.min(rect.width, firstLine * zoom / unit);
            add(new DOMRect(rect.right - reserved, rect.top, reserved, rect.height), false);
        } else if (n.matches(atomic)) {
            const paint = paintBounds(n);
            const layout = layoutRect(n);
            const emphasis = n.closest(annotations) || n.querySelector(latex ? 'em:not([data-vertical-latin]),.kenten,.bousen' : 'em:not([data-vertical-latin])');
            const split = readableBoxes.has(n) && overflowsRow(paint);
            // Collapsed cell borders can paint beyond the measured bottom edge. Extend only
            // the last capture, so internal row boundaries and the measured type size stay intact.
            const continuation = split ? {
                breaks: horizontalBreaks(n, stripTop, trace),
                gap: Math.max(0, parseFloat(getComputedStyle(n.parentElement).marginBlockStart) || 0) * zoom,
                bottomBleed: n.matches('table') || n.querySelector('table') ? 2 : 0,
                tables: (n.matches('table') ? [n] : [...n.querySelectorAll('table')].filter(t => !t.parentElement.closest('table')))
                    .map(table => tableRegion(table, paint, stripTop, trace))
            } : undefined;
            add(layout.width && layout.height ? layout : paint, n.matches('.vertical-note-rule') || !!n.closest(heading), paint, emphasisInk(emphasis), false,
                continuation);
        }
    }
    // A vertical-rl child can overflow the intrinsic strip to the left of the document.
    // WKPDFConfiguration captures positive page coordinates. Move the entire measured strip
    // before cutting; clamping individual boxes here would silently truncate the last rows.
    trace.call = 'position measured strip';
    const shift = bands.reduce((right, band) => Math.max(right, band.ink.end, band.end), 0);
    if (shift > 0) {
        const left = strip.getBoundingClientRect().left + originX;
        strip.style.position = 'relative';
        strip.style.left = ((shift + 1) / zoom) + 'px';
        originX = window.scrollX;
        const delta = (strip.getBoundingClientRect().left + originX - left) * unit;
        for (const band of bands) {
            band.start -= delta;
            band.end -= delta;
            band.ink.start -= delta;
            band.ink.end -= delta;
        }
    }
    const topInk = bands.reduce((top, band) => Math.min(top, band.ink.top), 0);
    if (topInk < 0) {
        strip.style.position = 'relative';
        strip.style.top = ((1 - topInk) / zoom) + 'px';
    }
    originY = (strip.getBoundingClientRect().top + window.scrollY) * unit;
    return JSON.stringify({bands, originY});
}
// WebKit paints off-slice glyphs into createPDF's clipped content stream. Hide complete
// subtrees and split only text nodes crossing a cut, preserving the strip's line layout.
const indexedText = new WeakSet();
globalThis.surimonoIndexSlices = (slices, trace) => {
    trace.call = 'index text ranges and box bounds';
    const cuts = slices.map((slice, i) => i+1 < slices.length ? (slice[1]+slices[i+1][0])/2 : slice[1]);
    const pages = cuts.map(() => []);
    function pageAt(x) {
        const coordinate = -(x + originX) * unit;
        let lo = 0, hi = cuts.length - 1;
        while (lo < hi) {
            const mid = (lo + hi) >>> 1;
            if (coordinate <= cuts[mid]) hi = mid;
            else lo = mid + 1;
        }
        return lo;
    }
    sliceAtX = pageAt;
    const replacements = [];
    const tree = document.createTreeWalker(strip, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
        acceptNode(n) {
            if (n.nodeType === Node.TEXT_NODE) return NodeFilter.FILTER_ACCEPT;
            if (n.matches(excluded)) return NodeFilter.FILTER_REJECT;
            const border = n.getBoundingClientRect();
            const indivisible = n.matches(atomic);
            // Measuring all descendants of a book-length paragraph is unnecessary when
            // even its border box crosses a cut: its children must be indexed separately.
            if (!indivisible && pageAt(border.left) !== pageAt(border.right)) return NodeFilter.FILTER_SKIP;
            const rect = indivisible ? layoutRect(n) : paintBounds(n, border);
            if (indivisible && rect.width) {
                pages[pageAt((rect.left + rect.right) / 2)].push(n);
                return NodeFilter.FILTER_REJECT;
            }
            const page = pageAt(rect.right);
            if (rect.width && page === pageAt(rect.left)) {
                pages[page].push(n);
                return NodeFilter.FILTER_REJECT;
            }
            return NodeFilter.FILTER_SKIP;
        }
    });
    for (let n = tree.nextNode(); n; n = tree.nextNode()) {
        range.selectNodeContents(n);
        const bounds = range.getBoundingClientRect();
        if (!bounds.width || !bounds.height) continue;
        const firstPage = pageAt(bounds.right);
        const lastPage = pageAt(bounds.left);
        function at(i) {
            range.setStart(n, i);
            range.setEnd(n, i + 1);
            const rect = range.getBoundingClientRect();
            if (rect.width && rect.height) return pageAt((rect.left + rect.right) / 2);
            // Collapsed whitespace has no position. Keep it with the preceding visible text.
            range.setStart(n, 0);
            const prefix = range.getBoundingClientRect();
            return prefix.width ? pageAt(prefix.left) : firstPage;
        }
        if (indexedText.has(n.parentElement) && at(0) === at(n.length - 1)) {
            pages[at(0)].push(n.parentElement);
            continue;
        }
        const pieces = document.createDocumentFragment();
        for (let start = 0; start < n.length;) {
            const page = start === 0 ? firstPage : at(start);
            let lo = page === lastPage ? n.length : start + 1, hi = n.length;
            while (lo < hi) {
                const mid = lo + Math.floor((hi - lo) / 2);
                if (at(mid) <= page) lo = mid + 1;
                else hi = mid;
            }
            const span = wrapper('span', '');
            span.textContent = n.data.slice(start, lo);
            indexedText.add(span);
            pages[page].push(span);
            pieces.appendChild(span);
            start = lo;
        }
        replacements.push([n, pieces]);
    }
    // Batch DOM writes after all range queries so measuring later paragraphs cannot force repeated layout.
    if (replacements.length) {
        trace.call = 'replace indexed text ranges';
        for (const [node, pieces] of replacements) node.replaceWith(pieces);
        // Inline visibility spans normally leave shaping alone, but only the final DOM's
        // measurements may drive a capture. Re-index these persistent pieces at the new cuts.
        return measureLayout(trace);
    }
    // The theme sampler may still inspect the full document before choosing its first capture.
    let previous;
    globalThis.surimonoCaptureSlice = index => {
        if (index >= slices.length) return null;
        if (previous) {
            for (const el of previous) el.classList.add('surimono-off-page');
        } else {
            for (const page of pages) for (const el of page) el.classList.add('surimono-off-page');
        }
        previous = pages[index];
        for (const el of previous) el.classList.remove('surimono-off-page');
        const [,,right,left,top,bottom] = slices[index];
        return [right/unit-originX, left/unit-originX, (originY+top)/unit-window.scrollY, (originY+bottom)/unit-window.scrollY];
    };
    return null;
};
// Filled page references can rewrap lines; the strip is then measured and indexed again from scratch.
globalThis.surimonoRemeasureVertical = trace => measureLayout(trace);
const measured = measureLayout(trace);
trace.call = 'formula index';
globalThis.surimonoFormulaIndex?.native();
return measured;
