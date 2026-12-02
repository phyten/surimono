// Read the heading groups of the printable DOM and what has to share their page. Nothing in the DOM is changed.
// The text is read as printed-fragments.js reads it, so that offsets match the glyphs of the printed PDF.
// Arguments: limit (UTF-16 units of text), milliseconds (time budget).
const end = performance.now() + milliseconds;
let units = 0, visits = 0;
const over = () => ++visits > 400000 || units > limit || performance.now() >= end;
const chunks = [], offsets = new Map(), shown = new Map();
let length = 0;
const skipped = 'script,style,template,svg,math,textarea,noscript';
function visible(element) {
    let answer = shown.get(element);
    if (answer === undefined) {
        const box = element.getBoundingClientRect();
        answer = getComputedStyle(element).visibility === 'visible' && (box.width > 0 || box.height > 0);
        shown.set(element, answer);
    }
    return answer;
}
function visit(node, depth) {
    if (over()) throw Error('budget');
    if (depth > 256) throw Error('depth');
    if (node.nodeType === Node.TEXT_NODE) {
        units += node.length;
        const value = node.data.replace(/[\s­​]/gu, '');
        if (!value.length || !node.parentElement || !visible(node.parentElement)) return;
        offsets.set(node, [length, length + value.length]);
        chunks.push(value);
        length += value.length;
        return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE || node.matches(skipped)) return;
    if (getComputedStyle(node).display === 'none') return;
    for (let child = node.firstChild; child; child = child.nextSibling) visit(child, depth + 1);
}
// The first and the end offset of the text of an element, from its own text nodes in reading order. The walk stops
// once the text reaches `cap` units, so that a container holding a whole chapter costs no more than its start.
function span(element, cap = Infinity) {
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    let first = null, last = null;
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        const range = offsets.get(node);
        if (!range) continue;
        if (!first) first = range;
        last = range;
        if (last[1] - first[0] >= cap) break;
    }
    return first ? [first[0], last[1]] : null;
}
function afterSubtree(element) {
    let node = element;
    while (node && node !== document.body && !node.nextElementSibling) node = node.parentElement;
    return !node || node === document.body ? null : node.nextElementSibling;
}
const forcedBreaks = new Set(['page', 'left', 'right', 'recto', 'verso']);
// Tables whose header already travels with a heading's group.
const ledTables = new Set();
const graphic = 'img,svg,canvas,video,picture,iframe,object,embed';
// A listing's file name or caption opens its code as a heading opens its text, and a notebook's short code cell
// opens its output.
const keepItems = 'h1,h2,h3,h4,h5,h6,dt,.code-filename,.notebook-input.notebook-short';
const leadIns = 'p.org-planning,p[data-org-planning],pre.org-drawer';
function holdsText(element) {
    for (const child of element.childNodes) {
        if (child.nodeType === Node.TEXT_NODE) {
            if (offsets.has(child)) return true;
        } else if (child.nodeType === Node.ELEMENT_NODE) {
            const display = getComputedStyle(child).display;
            if (display.startsWith('inline') && display !== 'inline-block' && span(child, 1)) return true;
            if (!display.startsWith('inline')) return false;
        }
    }
    return false;
}
function eligible(heading) {
    if (!span(heading, 1)) return false;
    // The converter marks a code cell whose own output follows it; a cell without one has nothing to keep, whatever
    // the next block is.
    if (heading.matches('.notebook-input') && !heading.hasAttribute('data-notebook-output')) return false;
    if (heading.closest('nav,table,figure,.paper-toc-row,[aria-hidden="true"]')) return false;
    // Inside a block that keeps together, the heading already travels with its text.
    for (let node = heading.parentElement; node && node !== document.body; node = node.parentElement) {
        if (getComputedStyle(node).breakInside.startsWith('avoid')) return false;
    }
    return true;
}
// A table's header rows (in thead, or leading rows of th cells only) as one text range, and the start of its first
// row of data: what a heading before the table and the table's own group both keep together.
function tableParts(table) {
    const rows = Array.from(table.rows);
    let header = 0;
    while (header < rows.length && (rows[header].parentElement.tagName === 'THEAD' ||
        (rows[header].cells.length && Array.from(rows[header].cells).every(cell => cell.tagName === 'TH')))) {
        header++;
    }
    let head = null;
    for (const row of rows.slice(0, header)) {
        const found = span(row);
        if (found) head = head ? [head[0], found[1]] : found;
    }
    let first = null;
    for (const row of rows.slice(header)) {
        first = span(row, 32);
        if (first) break;
    }
    return {head, first};
}
const diagrams = '.mermaid-block,.graphviz-block,.plantuml-block';
// A short paragraph whose next block is a picture without text of its own.
function introducesGraphic(paragraph) {
    if (!paragraph.matches('p')) return false;
    const text = span(paragraph, 161);
    if (!text || text[1] - text[0] > 160) return false;
    let next = afterSubtree(paragraph);
    while (next && getComputedStyle(next).display === 'none') next = afterSubtree(next);
    if (!next || next.getBoundingClientRect().height <= 0) return false;
    return (next.matches(diagrams) || next.matches(graphic) || !!next.querySelector(graphic)) && !span(next, 1);
}
const headings = 'h1,h2,h3,h4,h5,h6';
// Whether `element` ends the section that `opener` begins: a heading of the same or a higher level (any heading, when
// the opener is no heading), a table of contents, or the end notes. A heading of a lower level is more of the section.
function endsSection(element, opener) {
    if (element.closest('nav,.footnotes')) return true;
    const heading = element.closest(headings);
    if (!heading) return false;
    return !opener.matches(headings) || Number(heading.tagName[1]) <= Number(opener.tagName[1]);
}
// A paragraph of one printed line, with more text of the same section after it: under a heading it reads as the
// heading's statement of what follows ("The old format is still in use."), and left at the foot of a page with its
// heading it ends the page on a heading in all but name. When the next text is the next section or the end notes,
// the line is the whole of the section's text and may stay with its heading wherever the two fit.
function introducesText(paragraph, opener) {
    if (!paragraph.matches('p') || !span(paragraph, 1)) return false;
    const style = getComputedStyle(paragraph);
    const line = parseFloat(style.lineHeight) || 1.5 * (parseFloat(style.fontSize) || 16);
    if (!(paragraph.getBoundingClientRect().height <= 1.5 * line)) return false;
    let next = afterSubtree(paragraph);
    while (next) {
        if (over()) throw Error('budget');
        const nextStyle = getComputedStyle(next);
        if (nextStyle.display === 'none') { next = afterSubtree(next); continue; }
        if (forcedBreaks.has(nextStyle.breakBefore)) return false;
        if (span(next, 1)) break;
        if (forcedBreaks.has(nextStyle.breakAfter)) return false;
        next = afterSubtree(next);
    }
    if (!next || endsSection(next, opener)) return false;
    // A wrapper (a section, a div) counts by the block its text starts in.
    const walker = document.createTreeWalker(next, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        if (offsets.has(node)) return !endsSection(node.parentElement, opener);
    }
    return false;
}
// What after the group has to share its page: [kind, start, end, lines].
function follow(cursor, group, items) {
    while (cursor) {
        if (over()) throw Error('budget');
        const style = getComputedStyle(cursor);
        if (style.display === 'none' || cursor.matches(skipped)) { cursor = afterSubtree(cursor); continue; }
        // A break counts as it is laid out: a page-break marker that the print settings switch off (break-after:
        // auto) is no break, and the text after it still has to share the heading's page.
        if (forcedBreaks.has(style.breakBefore) || (forcedBreaks.has(style.breakAfter) && !span(cursor, 1))) {
            return ['none'];
        }
        if (items.has(cursor) && !cursor.hasAttribute('data-surimono-keep')) {
            group.push(cursor);
            cursor = afterSubtree(cursor);
            continue;
        }
        if (cursor.matches(leadIns) && span(cursor, 1)) {
            group.push(cursor);
            cursor = afterSubtree(cursor);
            continue;
        }
        // A sentence or two that only introduces the picture after it ("Figure 2", one line, then the diagram), or a
        // one-line paragraph before more text, travels with the heading instead of standing as the heading's text.
        const opener = group[group.length - 1];
        if (items.has(opener) && (introducesGraphic(cursor) || introducesText(cursor, opener))) {
            group.push(cursor);
            cursor = afterSubtree(cursor);
            continue;
        }
        const text = span(cursor, 1200);
        if (!text) {
            const box = cursor.getBoundingClientRect();
            if (box.height > 0 && (cursor.matches(graphic) || cursor.querySelector(graphic))) return ['graphic'];
            cursor = afterSubtree(cursor);
            continue;
        }
        if (cursor.matches('table')) {
            // A long table may break between rows: its header rows and first row of data stay with the heading.
            const parts = tableParts(cursor);
            if (!parts.first) return ['block', text[0], text[0] + 1];
            ledTables.add(cursor);
            return ['block', parts.first[0], parts.first[0] + 1];
        }
        if (cursor.matches('pre,figure,.table-figure,blockquote,.math-block,.mermaid-block,.graphviz-block,.plantuml-block') ||
            style.breakInside.startsWith('avoid') || /^(table|flex|grid|inline-)/.test(style.display)) {
            // A block that moves whole is on one page, so any of its first characters tells which: its very first
            // may be printed out of order (a floated label is painted before the text around it) or repeat the
            // heading above it, and then cannot be placed.
            // pre, blockquote and figures carry break-inside: avoid in the shared CSS but still split when long.
            // A captioned table (a figure around it) may break between rows too: its first row of data stays.
            const table = cursor.matches('figure,.table-figure') ? cursor.querySelector('table') : null;
            const parts = table && tableParts(table);
            if (parts?.first) {
                ledTables.add(table);
                return ['block', parts.first[0], parts.first[0] + 1];
            }
            const whole = !cursor.matches('pre,figure,blockquote,.math-block,' + diagrams) &&
                (style.breakInside.startsWith('avoid') || /^(flex|grid|inline-)/.test(style.display));
            // A block that can split names only its start, long enough (32) to tell it from other copies of its
            // first character.
            return ['block', text[0], Math.min(text[1], text[0] + (whole ? 256 : 32))];
        }
        if (holdsText(cursor) || cursor.matches('p,li,dd')) {
            const lines = Math.min(5, Math.max(2, parseInt(style.orphans, 10) || 2));
            return ['text', text[0], Math.min(text[1], text[0] + 1200), lines];
        }
        cursor = cursor.firstElementChild ?? afterSubtree(cursor);
    }
    return ['none'];
}
try {
    visit(document.body, 0);
    const items = new Set([...document.body.querySelectorAll(keepItems)].filter(eligible));
    const groups = [], elements = [], consumed = new Set();
    for (const heading of document.body.querySelectorAll(keepItems)) {
        if (!items.has(heading) || consumed.has(heading)) continue;
        const group = [heading];
        const [kind, start, stop, lines] = follow(afterSubtree(heading), group, items);
        for (const member of group) consumed.add(member);
        const first = span(group[0], 1), last = span(group[group.length - 1]);
        const entry = {h: [first[0], last[1]], k: kind};
        if (start !== undefined) entry.f = [start, stop];
        if (lines !== undefined) entry.n = lines;
        groups.push(entry);
        elements.push(heading);
        if (groups.length > 8192) throw Error('budget');
    }
    // A table that breaks between its rows keeps its header rows (and its caption) with its first row of data, as a
    // heading keeps its text; one that a heading leads is already kept by that heading's group.
    for (const table of document.body.querySelectorAll('table')) {
        if (ledTables.has(table) || table.closest('nav,[aria-hidden="true"],.paper-toc-row')) continue;
        if (getComputedStyle(table).display === 'none') continue;
        let whole = false;
        for (let node = table; node && node !== document.body; node = node.parentElement) {
            if (getComputedStyle(node).breakInside.startsWith('avoid')) { whole = true; break; }
        }
        if (whole) continue;
        const {head: header, first} = tableParts(table);
        if (!header || !first) continue;
        let head = header;
        // A caption opens the group, and a figure that holds only its caption and the table is what moves.
        let element = table;
        const caption = table.caption && span(table.caption);
        if (caption) head = [caption[0], header[1]];
        const figure = table.parentElement;
        if (figure?.matches('figure') && figure.children.length === 2 &&
            figure.firstElementChild.matches('figcaption') && figure.lastElementChild === table) {
            const found = span(figure.firstElementChild);
            if (found) { head = [found[0], header[1]]; element = figure; }
        }
        groups.push({h: head, k: 'block', f: [first[0], first[1]]});
        elements.push(element);
        if (groups.length > 8192) throw Error('budget');
    }
    globalThis.surimonoKeepGroups = elements;
    return JSON.stringify({text: chunks.join(''), groups});
} catch (error) {
    globalThis.surimonoKeepGroups = [];
    return JSON.stringify({unmeasured: String(error.message) === 'budget' ? 'budget' : 'failed'});
}
