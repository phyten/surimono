// Called in the isolated print world, after code fitting, at the same width as the native print.
const root = document.documentElement;
function atPrintWidth(work) {
    const prior = root.style.cssText;
    try {
        root.style.width = (width / (parseFloat(getComputedStyle(root).zoom) || 1)) + 'px';
        return work();
    } finally { root.style.cssText = prior; }
}
function inside(element, value) {
    element.style.setProperty('break-inside', value, 'important');
    element.style.setProperty('page-break-inside', value, 'important');
}
function shell(element) {
    const copy = element.cloneNode(false);
    copy.removeAttribute('id');
    copy.removeAttribute('data-surimono-block');
    return copy;
}
// Existing numbered, cut, and source-file rows already own their indentation and inline markup.
// Plain highlighted blocks may have a comment span crossing a newline. Reopen its inline ancestors
// on the next line, leaving arbitrary HTML and blocks with embedded objects to the native printer.
function codeRows(code) {
    const existing = Array.from(code.children).filter(el => el.matches('.code-line,.source-line'));
    if (existing.length) {
        const numbered = Array.from(code.childNodes).every(node => node.nodeType === Node.TEXT_NODE
            ? !node.data.trim() : node.nodeType === Node.ELEMENT_NODE && node.matches('.code-line,.source-line,.source-digits'));
        return numbered ? existing : [];
    }
    const text = code.textContent;
    if (text.length > 1_048_576 || !text.includes('\n') || code.querySelector(':not(span),[id]')) return [];
    const walker = document.createTreeWalker(code, NodeFilter.SHOW_TEXT);
    const result = [], fragment = document.createDocumentFragment();
    let line, previous = [], parents = [];
    function newLine() {
        line = document.createElement('span');
        line.style.display = 'block';
        result.push(line);
        fragment.append(line);
        previous = [];
        parents = [];
    }
    newLine();
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        const path = [];
        for (let el = node.parentElement; el !== code; el = el.parentElement) {
            if (path.length >= 64) return [];
            path.push(el);
        }
        path.reverse();
        for (const [i, piece] of node.data.split('\n').entries()) {
            if (result.length >= 65536) return [];
            if (i) newLine();
            if (!piece) continue;
            let same = 0;
            while (same < path.length && previous[same] === path[same]) same++;
            parents.length = same;
            for (const el of path.slice(same)) {
                const span = shell(el);
                (parents.at(-1) || line).append(span);
                parents.push(span);
            }
            (parents.at(-1) || line).append(piece);
            previous = path;
        }
    }
    if (!line.firstChild) { line.remove(); result.pop(); }
    for (const row of result) if (!row.firstChild) row.append(document.createElement('br'));
    code.replaceChildren(fragment);
    return result;
}
// Connected rowspans are one indivisible unit, including rowspan=0 through the end of its own tbody.
function tableUnits(table) {
    const units = [];
    for (const group of table.tBodies) {
        if (group.matches('[data-latex-last-foot],[data-latex-repeat-head],[data-latex-repeat-foot]')) continue;
        const rows = Array.from(group.rows);
        let end = 0;
        for (const [i, row] of rows.entries()) {
            if (i === 0 || i === end) units.push([]);
            units.at(-1).push(row);
            end = Math.max(end, i + 1);
            for (const cell of row.cells) end = Math.max(end, cell.rowSpan ? i + cell.rowSpan : rows.length);
        }
    }
    return units;
}
const candidates = [];
const pageBlocks = new Map();
globalThis.surimonoPageBlocks = pageBlocks;
const excluded = 'td,th,nav,[hidden],[data-latex-float],.latex-minipage,.latex-box-row,.latex-graphic-box,' +
    '.mermaid-block,.graphviz-block,.plantuml-block,.beamer-frame,.latex-fbox,[data-latex-tcolorbox]:not([data-latex-breakable])';
function continuationHead(table) {
    return table.querySelector(':scope > [data-latex-repeat-head]') ||
        ((!table.hasAttribute('data-latex-paged-table') || table.hasAttribute('data-latex-repeat-first')) && table.tHead);
}
function collect(block) {
    const table = block.tagName === 'TABLE';
    if (block.parentElement.closest(excluded)) return;
    const code = table ? null : block.querySelector(':scope > code');
    const latex = document.body.classList.contains('format-latex');
    const figure = block.closest('figure');
    if (figure && !figure.matches('.table-figure,.org-figure,.latex-longtable,.latex-listing')) return;
    if (latex && (table ? !block.matches('.latex-longtable') : !code?.hasAttribute('data-latex-listing'))) return;
    if (table && block.parentElement.closest('table')) return;
    const position = globalThis.surimonoBlockPositions?.get(block);
    const id = Number.isInteger(position) ? keys[position] : null;
    const head = table && continuationHead(block);
    // A LaTeX continuation band can consist solely of a horizontal rule.
    const hasHeader = head && head.querySelector(':scope > tr:not([data-latex-rule-only])');
    const canSetTableHeader = !!(id && hasHeader);
    const headerOverride = canSetTableHeader ? (headerOverrides[id] ?? null) : null;
    if (table) {
        const repeats = !hasHeader || (headerOverride ?? repeatHeaders);
        // WebKit may paginate natively if probing is skipped or runs out of time. The original
        // heading keeps its cells and borders, but an ordinary row group is printed only once.
        if (block.tHead && (!head || !repeats || head !== block.tHead)) {
            block.tHead.style.setProperty('display', 'table-row-group', 'important');
        }
        if (!repeats || !head) block.setAttribute('data-flow-omit-table-head', '');
        else block.removeAttribute('data-flow-omit-table-head');
    }
    function register(canSetBlockBreak, rule) {
        const token = prefix + position;
        block.dataset.surimonoPageBlock = token;
        pageBlocks.set(token, {id, rule, canSetBlockBreak, canSetTableHeader, headerOverride, inheritedHeader:repeatHeaders});
    }
    if (canSetTableHeader) register(false, null);
    if (vertical || (table && block.tHead?.querySelector('img,svg,canvas,object,iframe'))) return;
    const box = block.getBoundingClientRect();
    if (!(box.height > 0)) return;
    const wrapper = block.closest('.table-figure,figure.org-figure,figure.latex-longtable,figure.latex-listing');
    if (wrapper && wrapper.querySelector('img,svg:not(.source-no):not(.source-digits),canvas')) return;
    const safeRows = id && (table ? tableUnits(block).length >= 2 : code &&
        (code.querySelector(':scope > .code-line ~ .code-line,:scope > .source-line ~ .source-line') ||
         code.textContent.replace(/\r?\n$/, '').includes('\n')));
    const attached = block.closest('[style*="break-inside"],[style*="page-break-inside"]');
    const mayChoose = safeRows && !attached && !block.querySelector('img,svg:not(.source-no):not(.source-digits),canvas,object,iframe');
    const choice = mayChoose ? (overrides[id] || null) : null;
    if (mayChoose) {
        // The random marker survives print-only clones. Only this isolated world's map can authorize an action.
        register(true, choice);
    }
    const keep = choice ? choice === 'keep' : table ? keepTables : keepCode;
    if (latexFlow) {
        if (table) {
            // The compositor measures again at column width, after the float queue has settled.
            if (!block.hasAttribute('data-latex-paged-table') && block.tHead) block.dataset.latexRepeatFirst = '';
            block.dataset.latexPagedTable = '';
            block.dataset.flowTableKeep = keep ? 'whole' : choice === 'split' ? 'split' : 'short';
            for (const group of tableUnits(block)) {
                for (const row of group.slice(1)) row.dataset.flowJoinedRow = '';
            }
        } else if (code) {
            const rows = codeRows(code);
            if (rows.length > 1) {
                block.dataset.flowListing = keep ? 'whole' : choice === 'split' ? 'split' : 'short';
                // The compositor can now sample this listing's outline itself. Keep unrelated
                // protruding ink atomic, including any surrounding float or minipage.
                block.removeAttribute('data-flow-ink-block');
                if (block.parentElement.matches('.latex-frame-single,.latex-frame-lines') &&
                    block.parentElement.children.length === 1) block.parentElement.removeAttribute('data-flow-ink-block');
                code.style.display = 'block';
                for (const row of rows) row.dataset.flowSourceLine = '';
            }
        }
        return;
    }
    if ((!choice && box.height <= height / 4) || (keep && box.height <= height)) {
        inside(wrapper || block, 'avoid');
        return;
    }
    if (!table && !code) return;
    // Screenless source files already have break-safe rows and a number gutter. An unframed
    // source file never needs a measurement print, even if it contains tens of thousands of lines.
    const style = getComputedStyle(block);
    const framed = parseFloat(style.borderTopWidth) || parseFloat(style.borderBottomWidth) ||
        (style.outlineStyle !== 'none' && parseFloat(style.outlineWidth));
    if (block.matches('.surimono-source') && !framed) {
        inside(block, 'auto');
        return;
    }
    const units = table ? tableUnits(block) : codeRows(code).map(row => [row]);
    if (units.length < 2) {
        inside(wrapper || block, box.height <= height ? 'avoid' : 'auto');
        return;
    }
    if (wrapper) inside(wrapper, 'auto');
    inside(block, 'auto');
    if (!table) {
        code.style.display = 'block';
        for (const [row] of units) inside(row, 'avoid');
        if (!framed) return;
    }
    const first = table ? (block.tHead?.rows[0] || units[0][0]).cells[0] : units[0][0];
    const finalRow = units.at(-1).at(-1);
    const last = table ? finalRow.cells[0] : finalRow;
    if (!first || !last) return;
    function mark(host, role) {
        const link = document.createElement('a');
        link.style.cssText = 'all:initial!important;position:absolute!important;display:block!important;width:1px!important;height:1px!important;font-size:0!important;pointer-events:none!important';
        link.href = prefix + role + candidates.length;
        link.setAttribute('aria-hidden', 'true');
        host.prepend(link);
        return link;
    }
    const start = mark(first, 's'), stop = mark(last, 'e');
    candidates.push({block, table, code, units, start, stop});
}
function repeat(element) {
    const copy = element.cloneNode(true);
    copy.removeAttribute('id');
    for (const el of copy.querySelectorAll('[id]')) el.removeAttribute('id');
    for (const el of copy.querySelectorAll('.surimono-issue-anchor')) el.remove();
    return copy;
}
// Rows here are measured bands; a band may include several rows joined by a spanning cell.
function pageCuts(bounds, room, top, bottom, continuedTop, continuedBottom) {
    // Native print rounds line boxes to device pixels and includes the table's before spacing.
    const inset = 14;
    let available = Math.min(height, room) - top - inset, from = 0;
    const cuts = [];
    for (const [i, row] of bounds.entries()) {
        const foot = i === bounds.length - 1 ? bottom : continuedBottom;
        if (row.bottom - bounds[from].top + foot <= available) continue;
        if (i > from) { cuts.push(i); from = i; }
        available = height - (from ? continuedTop : top) - inset;
        // Native printing can lay out even a single wrapped row taller than an empty sheet.
        if (row.bottom - bounds[from].top + foot > available) return [];
    }
    return cuts;
}
function split(item, room) {
    const {block, table, code, units} = item;
    const template = role => table && block.querySelector(':scope > [data-latex-' + role + ']');
    const lastFoot = template('last-foot');
    const nextHead = table && !block.hasAttribute('data-flow-omit-table-head') && continuationHead(block);
    const nextFoot = template('repeat-foot') || (table && block.hasAttribute('data-latex-repeat-last') && lastFoot);
    function band(template, tag) {
        const section = document.createElement(tag);
        for (const row of template.rows) section.append(repeat(row));
        return section;
    }
    function bandHeight(section, tag) {
        if (!section) return 0;
        if (!section.hidden) return section.getBoundingClientRect().height;
        const sample = band(section, tag);
        block.append(sample);
        try { return sample.getBoundingClientRect().height; }
        finally { sample.remove(); }
    }
    const continuedHeader = bandHeight(nextHead, 'thead'), continuedFooter = bandHeight(nextFoot, 'tbody');
    const box = block.getBoundingClientRect();
    const bounds = units.map(rows => ({
        top: rows[0].getBoundingClientRect().top, bottom: rows.at(-1).getBoundingClientRect().bottom
    }));
    // Include padding, collapsed borders and the different first, continued and final bands.
    const top = bounds[0].top - box.top, bottom = box.bottom - bounds.at(-1).bottom;
    const continuedTop = table ? top - bandHeight(block.tHead, 'thead') + continuedHeader : top;
    const continuedBottom = table ? bottom - bandHeight(lastFoot || block.tFoot, 'tbody') + continuedFooter : bottom;
    const cuts = pageCuts(bounds, room, top, bottom, continuedTop, continuedBottom);
    if (!cuts.length) return;
    if (table) {
        // Preserve column tracks across fragments even when the widest or spanning cell changes pages.
        // Use measured lengths; percentages on an intrinsically narrow table can rewrap even a short CJK cell.
        const zoom = box.width / block.offsetWidth || 1;
        const widths = Array.from(block.rows).filter(row => !row.parentNode.hidden).flatMap(row =>
            Array.from(row.cells, cell => [cell, cell.getBoundingClientRect().width / zoom]));
        block.style.width = getComputedStyle(block).width;
        for (const [cell, width] of widths) {
            cell.style.boxSizing = 'border-box';
            cell.style.width = width + 'px';
            cell.style.minWidth = width + 'px';
        }
    }
    let previous = block;
    inside(block, 'avoid');
    for (const [index, cut] of cuts.entries()) {
        const rows = units.slice(cut, cuts[index + 1] ?? units.length).flat();
        const part = shell(block);
        part.style.setProperty('break-before', 'page', 'important');
        part.style.setProperty('page-break-before', 'always', 'important');
        part.style.marginBlockStart = '0';
        previous.after(part);
        if (table) {
            for (const cols of block.querySelectorAll(':scope > colgroup')) part.append(repeat(cols));
            if (nextHead) part.append(nextHead === block.tHead ? repeat(nextHead) : band(nextHead, 'thead'));
            let original, body;
            for (const row of rows) {
                if (original !== row.parentNode) {
                    original = row.parentNode;
                    body = shell(original);
                    part.append(body);
                }
                body.append(row);
            }
            if (nextFoot) previous.append(band(nextFoot, 'tbody'));
            if (index === cuts.length - 1) {
                if (lastFoot) part.append(lastFoot);
                if (block.tFoot) part.append(block.tFoot);
            }
        } else {
            part.removeAttribute('data-code-label');
            const content = shell(code);
            part.append(content);
            for (const row of rows) {
                const newline = row.nextSibling;
                content.append(row);
                if (newline?.nodeType === Node.TEXT_NODE && newline.data === '\n') content.append(newline);
            }
        }
        previous = part;
    }
}
if (vertical) {
    for (const table of document.querySelectorAll('table')) collect(table);
    return 0;
}
atPrintWidth(() => {
    for (const block of document.querySelectorAll('table,pre:has(> code)')) collect(block);
});
if (candidates.length) globalThis.surimonoFinishBlocks = (through, room) => atPrintWidth(() => {
    for (let i = 0; i <= through && i < candidates.length; i++) {
        const item = candidates[i];
        if (!item.start.isConnected) continue;
        const cut = i === through && Number.isFinite(room);
        // After the width changes back from native printing, WebKit can retain the absolute link's
        // static position from the previous layout. Its in-flow cell or code line tracks the block.
        const offset = cut
            ? item.start.parentElement.getBoundingClientRect().top - item.block.getBoundingClientRect().top : 0;
        item.start.remove();
        item.stop.remove();
        if (cut) split(item, room + offset);
    }
});
return candidates.length;
