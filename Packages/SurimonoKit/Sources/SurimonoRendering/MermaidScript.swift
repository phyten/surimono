import Foundation
import WebKit

@MainActor
enum MermaidScript {
    // Cache the bytes in the host, but evaluate them only once in each document that actually has diagrams.
    static let library = Bundle.module.url(forResource: "mermaid.min", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// The preparation runs as the body of an async function, where the bundle's top-level `var` would stay local
    /// while its last line reads the namespace from `globalThis`; binding both to one object keeps the file unchanged.
    static func loading(_ library: String) -> String {
        """
        "use strict";
        var __esbuild_esm_mermaid_nm = globalThis.__esbuild_esm_mermaid_nm = globalThis.__esbuild_esm_mermaid_nm || {};
        \(library)
        ;return typeof globalThis.mermaid?.render;
        """
    }

    static let probe = "return String(document.querySelectorAll('.mermaid-block > .mermaid-source').length);"

    /// Compiled lists by the images they let through; a document compiles one only for a new set of images. All share
    /// one stored identifier, so the store keeps a single file, and a web view holds only the latest of them.
    private static var offlineRules: [String: WKContentRuleList] = [:]

    /// Blocks every load from now on, except local images the document has already shown. Later preparation (figure
    /// placement, paragraph composition, the flow layout) moves or copies those images, and each copy loads its
    /// image again; blocking them too left LaTeX figures blank once a TikZ picture had been drawn. A copy reads the
    /// same local file again, which is no communication; an image from the network is not let through, so a copy of
    /// it stays blank rather than fetch it a second time. Engines cannot load anything the document did not show.
    /// Only the first 1,000 shown addresses of up to 2,048 characters are let through; copies of others stay blank.
    static func preventResourceLoads(in webView: WKWebView) async throws {
        let shown =
            (try? await webView.evaluateForPrinting(shownImagesScript, until: .now + .seconds(15))) as? [String] ?? []
        let rules = try await offlineRules(keeping: shown)
        webView.configuration.userContentController.add(rules)
    }

    static let shownImagesScript = """
        const urls = new Set();
        for (const image of document.images) {
          const url = image.currentSrc || '';
          if (image.complete && image.naturalWidth && /^[\\x21-\\x7e]{1,2048}$/.test(url)) urls.add(url);
        }
        return Array.from(urls).sort().slice(0, 1000);
        """

    /// Schemes that read a file on this Mac: the document's own folder, the sandbox's handler and a live snapshot.
    static let localSchemes = ["file", LocalResourceSchemeHandler.scheme, SnapshotSchemeHandler.scheme]

    /// The rules: block everything, then let through embedded images and exactly the shown local addresses. WebKit
    /// compares filters without regard to case unless told; `Chart.svg` and `chart.svg` are different images.
    static func offlineRuleSet(keeping images: [String]) -> [[String: Any]] {
        var rules: [[String: Any]] = [
            ["trigger": ["url-filter": ".*"], "action": ["type": "block"]],
            [
                "trigger": ["url-filter": "^data:", "resource-type": ["image"]],
                "action": ["type": "ignore-previous-rules"],
            ],
        ]
        for url in images {
            guard let scheme = url.split(separator: ":", maxSplits: 1).first?.lowercased(),
                localSchemes.contains(scheme)
            else { continue }
            rules.append([
                "trigger": [
                    "url-filter": "^" + escapedFilter(url) + "$", "url-filter-is-case-sensitive": true,
                    "resource-type": ["image"],
                ],
                "action": ["type": "ignore-previous-rules"],
            ])
        }
        return rules
    }

    static func offlineRules(keeping images: [String]) async throws -> WKContentRuleList {
        let key = images.joined(separator: "\n")
        if let cached = offlineRules[key] { return cached }
        let encoded = String(
            decoding: try JSONSerialization.data(withJSONObject: offlineRuleSet(keeping: images)), as: UTF8.self)
        let list: WKContentRuleList
        do {
            list = try await compile(encoded, identifier: "surimono-offline")
        } catch {
            // An address WebKit's filter grammar refuses must not let the engines go online: block everything.
            list = try await compile(
                #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#, identifier: "surimono-offline")
        }
        if offlineRules.count >= 16 { offlineRules.removeAll() }
        offlineRules[key] = list
        return list
    }

    private static var measurementList: WKContentRuleList?

    /// A separate identifier leaves the diagram engines' existing offline rules installed when measurement ends.
    static func measurementRules() async throws -> WKContentRuleList {
        if let measurementList { return measurementList }
        let list = try await compile(
            #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#,
            identifier: "surimono-paper-graphic-measurement")
        measurementList = list
        return list
    }

    private static func compile(_ encoded: String, identifier: String) async throws -> WKContentRuleList {
        try await WebKitReply<WKContentRuleList>.wait(until: .now + .seconds(15)) { reply in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: identifier, encodedContentRuleList: encoded
            ) { list, error in
                if let list {
                    reply(.success(list))
                } else {
                    reply(.failure(error ?? WebPaginator.PaginationError.printFailed))
                }
            }
        }
    }

    /// A URL as a literal in WebKit's content rule filter, a subset of JavaScript regular expressions.
    static func escapedFilter(_ url: String) -> String {
        var escaped = ""
        for character in url {
            if "\\^$.|?*+()[]{}".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        return escaped
    }

    static let fallback = """
        for (const source of document.querySelectorAll('.mermaid-block > .mermaid-source')) {
          source.parentElement.classList.add('mermaid-error');
        }
        """

    static func budgetMilliseconds(count: Int) -> Int {
        min(60_000, 10_000 + min(167, max(0, count)) * 300)
    }

    static let maxTextSize = 50000

    /// Pale grounds for the diagram types that colour their parts in turn (timeline, mindmap, kanban, pie, treemap…).
    /// The neutral theme's own scale runs to dark greys under dark labels; these stay light enough for black text
    /// on every one, use little ink, and alternate in lightness so that neighbours stay apart in black and white.
    static let paperScale = [
        "#D0D0D0", "#E4E4E4", "#B8B8B8", "#DCDCDC", "#C4C4C4", "#E8E8E8",
        "#ADADAD", "#D8D8D8", "#C9C9C9", "#E0E0E0", "#BDBDBD", "#E6E6E6",
    ]

    /// Bars, lines and points of an xychart, in plot order: a mid grey for the usual first bar series, then a dark line.
    static let plotPalette = ["#A3A3A3", "#3D3D3D", "#CFCFCF", "#6E6E6E", "#8A8A8A", "#262626", "#BDBDBD", "#555555"]

    /// Pie slices and their legend. The neutral theme fills them from the scale above at 70% opacity, which squeezes
    /// those pale greys together until four slices cannot be told apart in black and white; these are drawn opaque,
    /// the first four a clear step of lightness apart, all light enough for the near-black slice labels.
    static let piePalette = [
        "#F2F2F2", "#8C8C8C", "#CFCFCF", "#ADADAD", "#E0E0E0", "#9C9C9C",
        "#BEBEBE", "#FFFFFF", "#959595", "#D8D8D8", "#B5B5B5", "#C6C6C6",
    ]

    static let branchColors = ["#999999", "#BBBBBB", "#8C8C8C", "#CCCCCC", "#A6A6A6", "#B3B3B3", "#C4C4C4", "#ADADAD"]
    static let setInks = ["#555555", "#3D3D3D", "#666666", "#4D4D4D", "#5E5E5E", "#444444", "#6B6B6B", "#595959"]

    static var themeVariables: String {
        // Gantt prints white on its critical bars; the neutral red is too light for it.
        var entries = ["scaleLabelColor: '#222222'", "critBkgColor: '#B8321A'"]
        for (index, color) in paperScale.enumerated() {
            entries.append("cScale\(index): '\(color)'")
            entries.append("cScaleLabel\(index): '#222222'")
        }
        for (index, color) in piePalette.enumerated() { entries.append("pie\(index + 1): '\(color)'") }
        entries.append(contentsOf: ["pieOpacity: '1'", "pieSectionTextColor: '#111111'"])
        // gitGraph and venn derive their colours from the scale; branch lines and set names need more ink than a ground.
        for (index, color) in branchColors.enumerated() {
            entries.append("git\(index): '\(color)'")
            entries.append("gitBranchLabel\(index): '#222222'")
        }
        for (index, color) in setInks.enumerated() { entries.append("venn\(index + 1): '\(color)'") }
        entries.append("xyChart: {plotColorPalette: '\(plotPalette.joined(separator: ","))'}")
        return "{" + entries.joined(separator: ", ") + "}"
    }

    /// C4 draws every box label in white with an inline `!important` that no style sheet can override, and its own
    /// defaults (light blues, light greys) leave that white unreadable. Grey grounds dark enough for white text.
    static var c4Colors: String {
        let grounds = [
            ("person", "#3B3B3B"), ("system", "#474747"), ("container", "#555555"), ("component", "#636363"),
        ]
        let entries = grounds.flatMap { kind, ground in
            ["", "_db", "_queue"].flatMap { suffix in
                ["\(kind)\(suffix)_bg_color: '\(ground)'", "external_\(kind)\(suffix)_bg_color: '#6E6E6E'"]
            }
        }
        return "{" + entries.joined(separator: ", ") + "}"
    }

    /// Journey colours its section and task labels with the same class as their boxes, so with SVG text the label
    /// takes the box's fill and disappears; HTML labels avoided this, but are refused below.
    static let journeyLabels = "text.journey-section, text.task { fill: #222222; }"

    /// The library wraps a label greedily and breaks a word without spaces (any Japanese phrase) at the last character
    /// that fits, so a label can end in a line of one or two characters; the sequence diagram also adds a hyphen at
    /// such a break, which Japanese does not use. Both are evened out after drawing, inside the space already laid out.
    static let labelRepairs = #"""
        const graphemes = text => Intl.Segmenter ? [...new Intl.Segmenter().segment(text)].map(s => s.segment)
          : [...text];
        // Scripts written without spaces between words: a line break between two of them split one word.
        const unspaced = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}ー々〆〇・、。「」『』（）]/u;
        // A line boundary the library made by wrapping, rather than a break or hyphen written in the source: the
        // characters on either side stand together in the source. When unsure, a label is left as drawn.
        const joined = (source, before, after) => {
          // Only the letters at the boundary: the library adds brackets around some labels (sequence loops).
          const letters = graphemes(before), next = graphemes(after);
          let from = letters.length;
          while (from > 0 && letters.length - from < 3 && unspaced.test(letters[from - 1])) from--;
          let to = 0;
          while (to < next.length && to < 3 && unspaced.test(next[to])) to++;
          const tail = letters.slice(from).join(''), head = next.slice(0, to).join('');
          // The same letters written elsewhere in the source with a break or a hyphen make it unclear which
          // label this is; leave it.
          const written = [tail + '-', tail + '<br'].some(form => source.toLowerCase().includes(form.toLowerCase()));
          return tail.length > 0 && head.length > 0 && source.includes(tail + head) && !written;
        };
        function balanceLabels(svg, source) {
          for (const text of svg.querySelectorAll('text')) {
            const rows = Array.from(text.children).filter(row => row.classList.contains('text-outer-tspan'));
            for (let end = rows.length - 1; end > 0; end--) {
              // A run of rows that each hold one piece of the same word, ending in the row that holds its tail.
              const pieces = [];
              let at = end;
              const part = row => row.children.length === 1 && row.firstElementChild.classList.contains('text-inner-tspan')
                ? row.firstElementChild : null;
              while (at >= 0) {
                const piece = part(rows[at]);
                if (!piece) break;
                const value = piece.textContent;
                if (pieces.length) {
                  const next = pieces[0].textContent;
                  if (!unspaced.test(value.slice(-1)) || !unspaced.test(next[0] || '') || /^\s/.test(next) ||
                    !joined(source, value, next)) break;
                }
                pieces.unshift(piece);
                at--;
              }
              if (pieces.length < 2) continue;
              const characters = graphemes(pieces.map(piece => piece.textContent).join(''));
              const lengths = pieces.map(piece => graphemes(piece.textContent).length);
              // Only a short tail is evened out; lines already near equal stay as the library made them.
              if (lengths[lengths.length - 1] * 2 > lengths[lengths.length - 2]) { end = at + 1; continue; }
              const each = Math.ceil(characters.length / pieces.length);
              pieces.forEach((piece, index) => {
                piece.textContent = characters.slice(index * each, (index + 1) * each).join('');
              });
              end = at + 1;
            }
          }
        }
        // Some diagram types (eventmodeling) lay their labels out in HTML even with HTML labels off. A label that is
        // only text, in plain inline elements without classes (math labels carry KaTeX classes), becomes SVG text
        // centred in the box the library reserved for it; anything else keeps the whole diagram refused.
        const svgNS = 'http://www.w3.org/2000/svg';
        const plainTags = new Set(['div', 'span', 'b', 'strong', 'i', 'em', 'br', 'p']);
        function plainLabels(svg) {
          const objects = Array.from(svg.querySelectorAll('foreignObject'));
          const plain = object => Array.from(object.querySelectorAll('*'))
            .every(node => plainTags.has(node.localName) && !node.hasAttribute('class'));
          if (!objects.every(plain)) return;
          for (const object of objects) {
            const lines = [''];
            let bold = false, italic = false;
            const walk = node => {
              for (const child of node.childNodes) {
                if (child.nodeType === Node.TEXT_NODE) {
                  lines[lines.length - 1] += child.textContent.replace(/\s+/g, ' ');
                  bold ||= !!child.parentElement?.closest('b,strong');
                  italic ||= !!child.parentElement?.closest('i,em');
                } else if (child.localName === 'br') {
                  lines.push('');
                } else {
                  if (['div', 'p'].includes(child.localName) && lines[lines.length - 1].trim()) lines.push('');
                  walk(child);
                }
              }
            };
            walk(object);
            const kept = lines.map(line => line.trim()).filter(Boolean);
            const x = parseFloat(object.getAttribute('x')) || 0, y = parseFloat(object.getAttribute('y')) || 0;
            const width = parseFloat(object.getAttribute('width')) || 0;
            const height = parseFloat(object.getAttribute('height')) || 0;
            const text = svg.ownerDocument.createElementNS(svgNS, 'text');
            text.setAttribute('x', String(x + width / 2));
            text.setAttribute('y', String(y + height / 2));
            text.setAttribute('text-anchor', 'middle');
            text.setAttribute('dominant-baseline', 'central');
            text.dataset.surimonoBox = String(width);
            if (bold) text.setAttribute('font-weight', 'bold');
            if (italic) text.setAttribute('font-style', 'italic');
            kept.forEach((line, index) => {
              const row = svg.ownerDocument.createElementNS(svgNS, 'tspan');
              row.setAttribute('x', String(x + width / 2));
              row.setAttribute('dy', index ? '1.2em' : `${-0.6 * (kept.length - 1)}em`);
              row.textContent = line;
              text.append(row);
            });
            object.replaceWith(text);
          }
        }
        // Converted labels were laid out by HTML, which may have wrapped them; reduce a line that is now too long.
        function fitPlainLabels(svg) {
          for (const text of svg.querySelectorAll('text[data-surimono-box]')) {
            const room = parseFloat(text.dataset.surimonoBox);
            const length = Math.max(...Array.from(text.children, row => row.getComputedTextLength()));
            if (room > 0 && length > room) {
              const size = parseFloat(getComputedStyle(text).fontSize) || 16;
              text.style.fontSize = (size * room / length) + 'px';
            }
            delete text.dataset.surimonoBox;
          }
        }
        function dropHyphens(svg, source) {
          if (svg.getAttribute('aria-roledescription') !== 'sequence') return;
          const texts = Array.from(svg.querySelectorAll('text'));
          texts.forEach((text, index) => {
            const next = texts[index + 1];
            const value = text.textContent;
            if (!next || next.getAttribute('class') !== text.getAttribute('class') || !value.endsWith('-')) return;
            if (!unspaced.test(value.slice(-2, -1)) || !unspaced.test(next.textContent.trimStart()[0] || '')) return;
            if (!joined(source, value.slice(0, -1), next.textContent.trimStart())) return;
            const holder = text.querySelector('tspan') ?? text;
            holder.textContent = holder.textContent.replace(/-$/, '');
          });
        }
        """#

    static func rendering(budgetMilliseconds: Int) -> String {
        """
        \(fallback)
        \(labelRepairs)
        const sources = Array.from(document.querySelectorAll('.mermaid-block > .mermaid-source'));
        const deadline = performance.now() + \(budgetMilliseconds);
        const fontFamily = getComputedStyle(document.body).fontFamily;
        if (typeof mermaid === 'undefined') return;
        // Lock configuration from directives/front matter too: diagrams cannot opt into HTML, CSS or web fonts.
        // Journey labels default to foreignObject, which the checks below refuse; flowchart's default wrapping width
        // breaks eight Japanese characters onto two lines.
        mermaid.initialize({
          startOnLoad: false, theme: 'neutral', securityLevel: 'strict', fontFamily,
          themeVariables: \(themeVariables), themeCSS: '\(journeyLabels)', c4: \(c4Colors),
          htmlLabels: false, flowchart: {htmlLabels: false, wrappingWidth: 200}, journey: {textPlacement: 'tspan'},
          suppressErrorRendering: true, deterministicIds: true, maxTextSize: \(maxTextSize), maxEdges: 500,
          secure: [...Object.keys(mermaid.mermaidAPI.defaultConfig), 'htmlLabels', 'themeCSS', 'fontFamily', 'flowchart']
        });
        for (const source of sources) source.parentElement.classList.add('mermaid-timeout');
        let stopped = false;
        for (const [index, source] of sources.entries()) {
          const block = source.parentElement;
          const remaining = deadline - performance.now();
          if (stopped || remaining <= 0) continue;
          // Over the limit, the library draws a placeholder diagram instead of throwing; keep the source instead.
          if (source.textContent.length > \(maxTextSize)) {
            block.classList.remove('mermaid-timeout');
            continue;
          }
          const staging = document.createElement('div');
          // Layout needs a connected element; keep unfinished work out of the printed flow.
          staging.style.cssText = 'position:absolute;left:-100000px;top:0;visibility:hidden';
          // Diagrams that fill their container (gantt) would otherwise lay out in a few hundred pixels.
          const blockStyle = getComputedStyle(block);
          const columnWidth = block.clientWidth - parseFloat(blockStyle.paddingLeft) - parseFloat(blockStyle.paddingRight);
          if (columnWidth > 0) staging.style.width = columnWidth + 'px';
          document.body.appendChild(staging);
          let timer;
          try {
            const result = await Promise.race([
              mermaid.render('surimono-mermaid-' + index, source.textContent, staging),
              new Promise((_, reject) => { timer = setTimeout(() => {
                stopped = true;
                reject(new Error('timeout'));
              }, remaining); })
            ]);
            const parsed = new DOMParser().parseFromString(result.svg, 'image/svg+xml');
            const svg = parsed.documentElement;
            if (svg.localName !== 'svg' || parsed.querySelector('parsererror')) throw new Error('svg');
            // Keep the result static and local, even for diagram types that accept image or link syntax.
            // A diagram whose labels need HTML (math labels use foreignObject even without htmlLabels) or images
            // would lose content once those parts are removed, so it fails as a whole and keeps its source.
            plainLabels(svg);
            if (svg.querySelector('script,foreignObject,image')) throw new Error('unsupported');
            for (const node of svg.querySelectorAll('a')) node.replaceWith(...node.childNodes);
            const width = svg.viewBox.baseVal.width;
            if (width > 0) svg.style.width = width + 'px';
            svg.style.maxWidth = '100%';
            svg.style.height = 'auto';
            const rendered = document.importNode(svg, true);
            block.replaceChildren(rendered);
            fitPlainLabels(rendered);
            balanceLabels(rendered, source.textContent);
            dropHyphens(rendered, source.textContent);
            // Some diagrams (radar) set their title or labels a little outside their own view box. The print moves
            // a whole drawing to the next page by its box, which would leave that overflow on the page before.
            // Gantt's today line sits at today's date, which may be decades away from the chart's own dates;
            // counting it would shrink the chart to nothing. It stays clipped by the view box as before.
            const today = rendered.getAttribute('aria-roledescription') === 'gantt'
              ? Array.from(rendered.querySelectorAll('g.today')) : [];
            const todayDisplay = today.map(node => node.style.display);
            try {
              today.forEach(node => { node.style.display = 'none'; });
              const view = rendered.viewBox.baseVal;
              const ink = rendered.getBBox();
              today.forEach((node, i) => { node.style.display = todayDisplay[i]; });
              if (view && view.width > 0 && view.height > 0 && ink.width > 0 && ink.height > 0) {
                const left = Math.min(view.x, ink.x), top = Math.min(view.y, ink.y);
                const right = Math.max(view.x + view.width, ink.x + ink.width);
                const bottom = Math.max(view.y + view.height, ink.y + ink.height);
                if (left < view.x - 0.5 || top < view.y - 0.5 || right > view.x + view.width + 0.5 ||
                    bottom > view.y + view.height + 0.5) {
                  const scale = (right - left) / view.width;
                  rendered.setAttribute('viewBox', `${left} ${top} ${right - left} ${bottom - top}`);
                  if (rendered.style.width) rendered.style.width = parseFloat(rendered.style.width) * scale + 'px';
                }
              }
            } catch {
              today.forEach((node, i) => { node.style.display = todayDisplay[i]; });
            }
            // Gantt lets d3 choose its date ticks regardless of label width; keep every n-th label so none overlap,
            // down to the first label alone. Measured once, with every label shown, then hidden once.
            if (rendered.getAttribute('aria-roledescription') === 'gantt') {
              for (const axis of rendered.querySelectorAll('g.grid')) {
                const labels = Array.from(axis.querySelectorAll('.tick text'));
                const boxes = labels.map(label => label.getBoundingClientRect());
                let step = 1;
                while (step < labels.length && !boxes.every((box, i) =>
                  i % step || i < step || box.left >= boxes[i - step].right)) step++;
                labels.forEach((label, i) => { if (i % step) label.style.display = 'none'; });
              }
            }
            globalThis.surimonoRenderedDiagrams?.add(rendered);
            // Only drawings the engine produced and checked are resized or cut later (diagram-pages.js).
            (globalThis.surimonoCheckedDiagrams ??= new Set()).add(rendered);
            block.classList.remove('mermaid-error', 'mermaid-timeout');
          } catch (error) {
            // Syntax failures keep their individual diagnostics; a diagram that parsed but needs HTML or images says
            // so, since checking its syntax would not help.
            if (!stopped) block.classList.remove('mermaid-timeout');
            if (error?.message === 'unsupported') block.classList.add('mermaid-unsupported');
          } finally {
            clearTimeout(timer);
            staging.remove();
          }
        }
        """
    }
}
