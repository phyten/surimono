import Foundation
import PDFKit
import SurimonoCore

/// Only the disposable print pass carries links. It uses the same WebKit session so diagram engines run once.
@MainActor
enum DiagramGeometry {
    static func hasBlocks(in html: String) -> Bool {
        ["mermaid-block", "graphviz-block", "plantuml-block", "class=\"tikz-block\""].contains { html.contains($0) }
    }

    /// PaperComposer draws the source crop box at the origin of a new page.
    static func redrawn(_ rect: CGRect, on page: PDFPage?, shift: CGFloat = 0) -> CGRect {
        guard let page else { return rect }
        let box = page.bounds(for: .cropBox).intersection(page.bounds(for: .mediaBox))
        return rect.offsetBy(dx: shift - box.minX, dy: -box.minY)
    }

    struct Source: Decodable {
        let svg: String
        let heightToWidth: CGFloat
        var widthFraction: CGFloat?
        var formulaSource: String?
        var blockID: String?
        var blockRule: BlockBreakChoice?
        var canSetBlockBreak: Bool?
        var canSetTableHeader: Bool?
        var inheritedTableHeader: Bool?
        var tableHeaderOverride: Bool?
        var kind: RenderedDiagram.Kind?
        var verticalBox: PrintedFragmentLinks.Box?

        func graphic(number: Int, page: Int, rect: CGRect, kind: RenderedDiagram.Kind) -> RenderedDiagram {
            RenderedDiagram(
                number: number, pageIndex: page, rect: rect, kind: kind, blockID: blockID, blockRule: blockRule,
                canSetBlockBreak: canSetBlockBreak, canSetTableHeader: canSetTableHeader ?? false,
                inheritedTableHeader: inheritedTableHeader ?? true, tableHeaderOverride: tableHeaderOverride)
        }
    }

    @MainActor
    struct Pass {
        let document: PDFDocument
        let sources: [Source]
        let token: String

        func diagrams(transform: ((PDFDocument) throws -> PDFDocument)?) throws -> [RenderedDiagram] {
            let measured = try transform?(document) ?? document
            var diagrams: [RenderedDiagram] = []
            var fragmentedGraphics: Set<Int> = []
            let prefix = "surimono-diagram:\(token)/"
            for pageIndex in 0..<measured.pageCount {
                guard let page = measured.page(at: pageIndex) else { continue }
                var graphicRects: [Int: CGRect] = [:]
                for link in page.annotations {
                    guard let url = link.url ?? (link.action as? PDFActionURL)?.url,
                        url.absoluteString.hasPrefix(prefix),
                        let index = Int(url.absoluteString.dropFirst(prefix.count)),
                        sources.indices.contains(index)
                    else { continue }
                    let rect = link.bounds.intersection(page.bounds(for: .cropBox))
                    if !rect.isEmpty, !rect.isNull {
                        let source = sources[index]
                        if source.kind != nil {
                            // Row probes span the table's outer width. A different horizontal extent on the
                            // same sheet means their bounding box would also include content in another column.
                            if let prior = graphicRects[index],
                                abs(prior.minX - rect.minX) > 1 || abs(prior.maxX - rect.maxX) > 1
                            {
                                fragmentedGraphics.insert(index)
                            }
                            graphicRects[index] = (graphicRects[index] ?? .null).union(rect)
                            continue
                        }
                        let width = link.bounds.width * (source.widthFraction ?? 1)
                        // WebKit splits a tall link at page breaks. Its printed width still gives the scale of the
                        // complete SVG, whose DOM rectangle supplied the aspect ratio before pagination.
                        let height = width * source.heightToWidth
                        let size = CGSize(
                            width: width,
                            height: source.formulaSource == nil && abs(height - link.bounds.height) <= 1
                                ? link.bounds.height : height)
                        diagrams.append(
                            RenderedDiagram(
                                number: index + 1, pageIndex: pageIndex, rect: rect, svg: source.svg, pointSize: size,
                                formulaSource: source.formulaSource))
                    }
                }
                for (index, rect) in graphicRects {
                    if let kind = sources[index].kind {
                        diagrams.append(
                            sources[index].graphic(number: index + 1, page: pageIndex, rect: rect, kind: kind))
                    }
                }
            }
            diagrams.removeAll { fragmentedGraphics.contains($0.number - 1) }
            return diagrams.sorted { ($0.number, $0.pageIndex) < ($1.number, $1.pageIndex) }
        }
    }

    static func vertical(_ sources: [Source], layout: PrintedFragmentLinks.VerticalLayout) throws -> [RenderedDiagram] {
        var diagrams: [RenderedDiagram] = []
        for (index, source) in sources.enumerated() {
            guard let box = source.verticalBox else { continue }
            if let hit = layout.wholeRegion(box) {
                if let kind = source.kind {
                    diagrams.append(source.graphic(number: index + 1, page: hit.page, rect: hit.bounds, kind: kind))
                } else {
                    diagrams.append(
                        RenderedDiagram(number: index + 1, pageIndex: hit.page, rect: hit.bounds, svg: source.svg))
                }
            } else if source.kind == .table, source.canSetTableHeader == true {
                // The paper can identify a tile, but stitching these rectangles would lose repeated
                // headers and could put horizontally tiled columns underneath one another.
                for hit in try layout.regions([box]) {
                    var tile = source.graphic(number: index + 1, page: hit.page, rect: hit.bounds, kind: .table)
                    tile.canExportGraphic = false
                    diagrams.append(tile)
                }
            }
        }
        return diagrams
    }

    static let placeAnchors = """
        function placePaperAnchors(probes) {
          if (!probes.length) return;
          const style = document.createElement('style');
          style.textContent = '.surimono-diagram-anchor::before,.surimono-diagram-anchor::after{content:none!important}';
          document.head.append(style);
          // A vertical display formula is turned inside its wrapper. The probe's screen box is placed in the
          // unturned wrapper, where left and top still mean across and down the paper.
          for (const p of probes) p.host = p.host.closest('.vertical-display-formula') ?? p.host;
          // Probe every host before reading positions. Interleaving writes and reads forces a layout per formula.
          for (const p of probes) p.position = getComputedStyle(p.host).position;
          for (const p of probes) {
            if (p.position === 'static') p.host.style.setProperty('position','relative','important');
            const anchor = document.createElement('a');
            anchor.className = 'surimono-diagram-anchor';
            anchor.href = p.href;
            const rules = {all:'initial',position:'absolute',display:'block',left:'0',top:'0',width:'1px',height:'1px',
              margin:'0',padding:'0',border:'0',background:'transparent','line-height':'0','font-size':'0','pointer-events':'none'};
            for (const [key,value] of Object.entries(rules)) anchor.style.setProperty(key,value,'important');
            p.host.append(anchor);
            p.anchor = anchor;
          }
          for (const p of probes) p.origin = p.anchor.getBoundingClientRect();
          // A one-pixel probe includes all ancestor zoom factors, including zoom from a custom theme.
          for (const {anchor,origin,box} of probes) {
            if (!origin.width || !origin.height) continue;
            for (const [key,value] of Object.entries({left:(box.left-origin.left)/origin.width,
              top:(box.top-origin.top)/origin.height,width:box.width/origin.width,height:box.height/origin.height})) {
              anchor.style.setProperty(key,value+'px','important');
            }
          }
        }
        """

    static func anchors(printWidth: CGFloat?, token: String) -> String {
        """
        \(placeAnchors)
        const vertical = \(printWidth == nil);
        const visible = (el, css) => css.visibility === 'visible' ||
          vertical && el.closest('.surimono-vertical .surimono-off-page');
        const rendered = globalThis.surimonoRenderedDiagrams;
        const diagrams = [...document.querySelectorAll('.mermaid-block > svg,.graphviz-block > svg,.plantuml-block > svg,.tikz-block > svg')]
          .filter(svg => rendered?.has(svg));

        const ignored = '.math,.callout-icon,[aria-hidden="true"],.mermaid-block,.graphviz-block,.plantuml-block,.tikz-block';
        const candidates = [];
        const lineSelector = ':scope > code > .code-line,:scope > code > .source-line,:scope > code > [data-flow-source-line]';
        let budget = 4096;
        let visited = 0;
        for (const element of document.querySelectorAll('img,svg,table,pre[data-surimono-page-block]')) {
          if (++visited > 16000 || !budget) break;
          if (!element.parentElement || element.closest(ignored) || element.parentElement.closest('svg')) continue;
          if (element.localName === 'img' && !element.naturalWidth) continue;
          if (element.localName === 'pre' && !globalThis.surimonoPageBlocks?.has(element.dataset.surimonoPageBlock)) continue;
          let cost = 1;
          if (!vertical && element.localName === 'table') cost += element.rows.length;
          if (!vertical && element.localName === 'pre') cost += element.querySelectorAll(lineSelector).length;
          // Skip the complete oversized table: offering only its first rows would silently truncate the PNG.
          if (cost > budget) continue;
          candidates.push(element);
          budget -= cost;
        }
        if (!candidates.length && !diagrams.length) return '[]';
        const root = document.documentElement;
        const prior = root.style.cssText;
        const zoom = parseFloat(getComputedStyle(root).zoom) || 1;
        if (!vertical) root.style.width = (\(printWidth ?? 0) / zoom) + 'px';
        const sources = [];
        const probes = [];
        // A diagram printed in strips (diagram-pages.js) is one entry, which every strip on paper points to.
        const indices = new Map();
        for (const svg of diagrams) {
          const css = getComputedStyle(svg);
          const box = svg.getBoundingClientRect();
          if (!box.width || !box.height || !visible(svg, css)) continue;
          const whole = svg.surimonoWhole ?? svg;
          if (indices.has(whole)) {
            probes.push({host:svg.parentElement,box,href:'surimono-diagram:\(token)/'+indices.get(whole)});
            continue;
          }
          const clone = whole.cloneNode(true);
          // Percentage lengths and the print stylesheet fit the paper. A standalone SVG needs intrinsic dimensions.
          for (const axis of ['width', 'height']) {
            const length = whole[axis].baseVal;
            const size = whole.hasAttribute(axis) && length.unitType !== SVGLength.SVG_LENGTHTYPE_PERCENTAGE && length.value > 0
              ? length.value : whole.viewBox.baseVal[axis];
            clone.setAttribute(axis, size);
            clone.style.removeProperty(axis);
            clone.style.removeProperty('max-' + axis);
          }
          clone.style.fontFamily = css.fontFamily;
          clone.style.color = css.color;
          const index = sources.length;
          indices.set(whole, index);
          const ratio = whole === svg ? box.height / box.width
            : whole.viewBox.baseVal.height / whole.viewBox.baseVal.width;
          sources.push({svg: new XMLSerializer().serializeToString(clone), heightToWidth: ratio,
            verticalBox:vertical ? globalThis.surimonoVerticalFragment(box) : undefined});
          if (vertical) continue;
          probes.push({host:svg.parentElement,box,href:'surimono-diagram:\(token)/'+index});
        }
        // Only the trusted diagram engines provide executable SVG markup for export. All other graphics use
        // the clean PDF's pixels. No URL, author markup, canvas or new resource request is needed.
        for (const element of candidates) {
          const box = element.getBoundingClientRect();
          if (!box.width || !box.height || !visible(element, getComputedStyle(element))) continue;
          const tag = element.localName;
          if (!vertical && tag === 'table') {
            // A union of disjoint columns includes unrelated paper. PDF annotations can already
            // share that union's X bounds, so rejecting it only after the print pass is too late.
            let minLeft = Infinity, maxLeft = -Infinity, minRight = Infinity;
            for (const fragment of element.getClientRects()) {
              if (fragment.width <= 0 || fragment.height <= 0) continue;
              minLeft = Math.min(minLeft, fragment.left);
              maxLeft = Math.max(maxLeft, fragment.left);
              minRight = Math.min(minRight, fragment.right);
            }
            if (maxLeft - minLeft > 1 && maxLeft >= minRight - 1) continue;
          }
          const block = globalThis.surimonoPageBlocks?.get(element.dataset.surimonoPageBlock);
          const kind = tag === 'pre' ? 'code' : tag === 'table' ? 'table' : tag === 'svg' ? 'illustration' : 'image';
          let index = block && indices.get(block.id);
          if (index == null) {
            index = sources.length;
            if (block) indices.set(block.id,index);
            sources.push({svg:'',heightToWidth:box.height / box.width,kind,blockID:block?.id,blockRule:block?.rule,
              canSetBlockBreak:block?.canSetBlockBreak,canSetTableHeader:block?.canSetTableHeader,
              inheritedTableHeader:block?.inheritedHeader,tableHeaderOverride:block?.headerOverride,
              verticalBox:vertical ? globalThis.surimonoVerticalFragment(box) : undefined});
          }
          const href = 'surimono-diagram:\(token)/' + index;
          if (vertical) continue;
          if (tag === 'pre') {
            const lines = element.querySelectorAll(lineSelector);
            if (lines.length) for (const line of lines) {
              const r = line.getBoundingClientRect();
              if (r.width && r.height) probes.push({host:line,box:r,href});
            } else { probes.push({host:element,box,href}); }
          } else if (tag === 'table') {
            // Anchor each strip in its own row so it follows the printed page break. Its horizontal
            // extent includes the outer border and cell spacing. Only the first and last strips
            // include the table's top and bottom edges.
            let first, last;
            function addStrip(host, rect) {
              if (!host || !rect.width || !rect.height) return;
              const probe = {host,box:new DOMRect(box.left, rect.top, box.width, rect.height),href};
              probes.push(probe);
              if (!first || rect.top < first.box.top) first = probe;
              if (!last || rect.bottom > last.box.bottom) last = probe;
            }
            for (const row of element.rows) addStrip(row.cells[0],row.getBoundingClientRect());
            if (element.caption) addStrip(element.caption,element.caption.getBoundingClientRect());
            if (first && last) {
              const top = Math.min(first.box.top, box.top);
              first.box.height += first.box.top - top;
              first.box.y = top;
              last.box.height = Math.max(last.box.bottom, box.bottom) - last.box.top;
            } else {
              probes.push({host:element.parentElement,box,href});
            }
          } else {
            probes.push({host:element.parentElement,box,href});
          }
        }
        if (!vertical) {
          placePaperAnchors(probes);
          root.style.cssText = prior;
        }
        return JSON.stringify(sources);
        """
    }
}
