// The native caller hashes the full structured content. Nothing from the manuscript is retained in preferences.
const positions = new WeakMap();
globalThis.surimonoBlockPositions = positions;
const blocks = [], headings = [];
let budget = 2 * 1024 * 1024;
const outline = document.body.matches('.format-org,.format-rst') ? '[data-surimono-heading-level]' : 'h1,h2,h3,h4,h5,h6';
for (const el of document.querySelectorAll(outline + ',table,pre:has(> code)')) {
    if (el.matches(outline)) {
        const level = Number(el.dataset.surimonoHeadingLevel ?? el.tagName[1]);
        while (headings.length && headings.at(-1)[0] >= level) headings.pop();
        // Read the authored heading, independent of generated section numbers and view controls.
        const decor = '.secnum,.sectnum,[aria-hidden="true"],button';
        let title = el.dataset.surimonoHeadingTitle;
        if (title == null) {
            let heading = el;
            if (el.querySelector(decor)) {
                heading = el.cloneNode(true);
                for (const generated of heading.querySelectorAll(decor)) generated.remove();
            }
            title = heading.textContent.slice(Number(el.dataset.surimonoHeadingPrefix) || 0);
        }
        if (title.length > budget) return null;
        headings.push([level, title.trim().normalize('NFC')]);
        continue;
    }
    if (blocks.length >= 2048) return null;
    if (el.textContent.length > budget) return null;
    let body;
    if (el.dataset.surimonoOrgTable) {
        body = el.dataset.surimonoOrgTable;
    } else if (el.tagName === 'TABLE') {
        if (el.rows.length > 4096) return null;
        if (el.querySelectorAll('td,th').length > 16384) return null;
        body = Array.from(el.rows, row => Array.from(row.cells, cell =>
            [cell.tagName, cell.rowSpan, cell.colSpan, cell.textContent.trim().normalize('NFC')]));
    } else {
        const code = el.querySelector(':scope > code');
        const rows = Array.from(code.children).filter(child => child.matches('.code-line,.source-line'));
        const text = rows.length ? rows.map(row => (row.querySelector('.code-src,.source-ink') || row).textContent).join('\n')
            : code.textContent;
        // Truncation labels and line numbers are siblings of the original text, including on a clipped line.
        body = [Array.from(code.classList).find(name => name.startsWith('language-')) || '', text.replace(/\r\n?/g,'\n').replace(/\n$/,'')];
    }
    const content = JSON.stringify([el.tagName,headings,body]);
    budget -= content.length;
    if (budget < 0) return null;
    positions.set(el, blocks.length);
    blocks.push(content);
}
return blocks;
