import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

public final class LabelIndex {
    private static final class Node {
        final Map<Character, Node> children = new TreeMap<>();
        boolean terminal;
    }

    private final Node root = new Node();

    public void add(String label) {
        Node cursor = root;
        for (char letter : label.toCharArray()) {
            cursor = cursor.children.computeIfAbsent(letter, key -> new Node());
        }
        cursor.terminal = true;
    }

    public List<String> find(String prefix) {
        Node cursor = root;
        for (char letter : prefix.toCharArray()) {
            cursor = cursor.children.get(letter);
            if (cursor == null) return List.of();
        }
        List<String> result = new ArrayList<>();
        collect(cursor, prefix, result);
        return List.copyOf(result);
    }

    private void collect(Node node, String prefix, List<String> result) {
        if (node.terminal) result.add(prefix);
        node.children.forEach((letter, child) -> collect(child, prefix + letter, result));
    }

    public static void main(String[] args) {
        LabelIndex index = new LabelIndex();
        for (String label : List.of("紙札01", "紙札02", "布札01", "紙箱01")) {
            index.add(label);
        }
        System.out.println(index.find("紙札"));
    }
}

// T18 接頭辞で探す札の索引。この例の値と役割名は全て架空。
// 表示確認: コメント、文字列、型名、演算子の色を個別に見る。
// 表示確認: タブ/空白による階層が保たれ、空行が消えない。
// 表示確認: 長い識別子を含む行がページの右外へ欠けない。
// 境界条件: 空の入力と最小の1件を区別して読む。
// 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。
// レビュー観点: 失敗時に元の値を残す場所を確認する。
// レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。
// 架空パス: /fictional/archive/reading-room/2091/05/revision-02/
// 長い語: internationalization_reconciliation_preservation_boundary
// 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。
// 末尾識別子: T18-END
