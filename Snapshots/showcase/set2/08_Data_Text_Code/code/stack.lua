local Stack = {}
Stack.__index = Stack

function Stack.new()
    return setmetatable({ values = {} }, Stack)
end

function Stack:push(value)
    self.values[#self.values + 1] = value
end

function Stack:pop()
    if #self.values == 0 then return nil end
    return table.remove(self.values)
end

function Stack:peek()
    return self.values[#self.values]
end

function Stack:size()
    return #self.values
end

local pending = Stack.new()
for _, code in ipairs({"LU-01", "LU-02", "LU-03", "LU-04"}) do
    pending:push({ code = code, note = "架空の受領" })
end
assert(pending:size() == 4)
assert(pending:peek().code == "LU-04")
while pending:size() > 0 do
    local entry = pending:pop()
    print(entry.code .. " : " .. entry.note)
end
assert(pending:pop() == nil)

-- T26 仮受領札の順番を戻す。この例の値と役割名は全て架空。
-- 表示確認: コメント、文字列、型名、演算子の色を個別に見る。
-- 表示確認: タブ/空白による階層が保たれ、空行が消えない。
-- 表示確認: 長い識別子を含む行がページの右外へ欠けない。
-- 境界条件: 空の入力と最小の1件を区別して読む。
-- 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。
-- レビュー観点: 失敗時に元の値を残す場所を確認する。
-- レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。
-- 架空パス: /fictional/archive/reading-room/2091/05/revision-02/
-- 長い語: internationalization_reconciliation_preservation_boundary
-- 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。
-- 末尾識別子: T26-END
