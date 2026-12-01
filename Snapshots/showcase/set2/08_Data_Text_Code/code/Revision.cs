using System;
using System.Collections.Generic;

public record Entry(string Code, int Version, string Note);

public sealed class RevisionBook
{
    private readonly Dictionary<string, Entry> entries = new();

    public Entry Add(string code, string note)
    {
        var entry = new Entry(code, 1, note);
        entries.Add(code, entry);
        return entry;
    }

    public bool TryRevise(string code, int expected, string note, out Entry? result)
    {
        result = null;
        if (!entries.TryGetValue(code, out var current)) return false;
        if (current.Version != expected) return false;
        result = current with { Version = expected + 1, Note = note };
        entries[code] = result;
        return true;
    }
}

public static class Program
{
    public static void Main()
    {
        var book = new RevisionBook();
        var first = book.Add("CS-01", "仮受領");
        Console.WriteLine(book.TryRevise(first.Code, 1, "照合済", out var revised));
        Console.WriteLine(revised);
        Console.WriteLine(book.TryRevise(first.Code, 1, "古い版", out _));
    }
}

// T22 版を前提にした架空目録の更新。この例の値と役割名は全て架空。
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
// 末尾識別子: T22-END
