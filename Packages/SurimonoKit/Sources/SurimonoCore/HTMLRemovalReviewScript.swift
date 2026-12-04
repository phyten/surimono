import Foundation

/// Coordinates belong to live nodes, but markers are written only to a detached HTML snapshot.
public enum HTMLRemovalReviewScript {
    public static func attribute(_ marker: UUID) -> String {
        "data-surimono-r77-" + marker.uuidString.lowercased()
    }

    public static func snapshot(marker: UUID) -> String { HTMLSnapshotScript.reviewJavaScript(marker: marker) }

    public static func trace(_ preparation: String, marker: UUID) -> String {
        """
        const attribute = '\(attribute(marker))';
        const records = new Map();
        const shown = new Map();
        const rendered = node => {
          if (!node || !node.isConnected) return false;
          if (shown.has(node)) return shown.get(node);
          const style = getComputedStyle(node);
          const value = style.display !== 'none' && style.opacity !== '0'
            && (node.parentElement === null || rendered(node.parentElement));
          shown.set(node, value);
          return value;
        };
        const visible = node => rendered(node) && getComputedStyle(node).visibility === 'visible'
          && Array.from(node.getClientRects()).some(rect => rect.width > 0 && rect.height > 0);
        for (const node of document.body?.querySelectorAll('[' + attribute + ']') || []) {
          const slot = Number(node.getAttribute(attribute));
          if (Number.isSafeInteger(slot) && slot >= 0 && visible(node)) {
            let parent = node.parentElement;
            while (parent && !records.has(parent)) parent = parent.parentElement;
            records.set(node, {slot, parent, survives: false, removed: false});
          }
        }
        const candidateJSON = await (async () => {
        \(preparation)
        })();
        shown.clear();
        for (const [node, record] of records) record.removed = !visible(node);
        // A keep-only preset can move an article out of a discarded wrapper. Do not veil that surviving article.
        for (const record of Array.from(records.values()).reverse()) {
          if ((!record.removed || record.survives) && record.parent) records.get(record.parent).survives = true;
        }
        const removedSlots = [];
        const covered = new Set();
        for (const [node, record] of records) {
          if (record.parent && covered.has(record.parent)) {
            covered.add(node);
          } else if (record.removed && !record.survives) {
            removedSlots.push(record.slot);
            covered.add(node);
          }
        }
        return JSON.stringify({ removedSlots, candidates: candidateJSON ? JSON.parse(candidateJSON) : [] });
        """
    }

    public static let geometry = #"""
        const capture = globalThis.surimonoRemovalReview;
        if (!capture || capture.marker !== marker || capture.changed || document.body !== capture.body.deref()) return null;
        const viewport = innerWidth;
        const height = innerHeight;
        const rects = [];
        for (const slot of slots) {
          const node = capture.nodes[slot]?.deref();
          if (!node?.isConnected || node.ownerDocument !== document) continue;
          for (const rect of node.getClientRects()) {
            const x = Math.max(0, rect.left), y = Math.max(0, rect.top);
            const w = Math.min(viewport, rect.right) - x, h = Math.min(height, rect.bottom) - y;
            if (w > 0 && h > 0) rects.push({ x, y, w, h });
          }
        }
        return JSON.stringify({ viewport, rects });
        """#

    public static let clear = #"""
        const capture = globalThis.surimonoRemovalReview;
        if (capture?.marker === marker) {
          capture.observer.disconnect();
          delete globalThis.surimonoRemovalReview;
        }
        """#

}
