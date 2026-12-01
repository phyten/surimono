struct Transfer
    source::Int
    destination::Int
    amount::Int
end

function apply_transfers(initial::Vector{Int}, transfers::Vector{Transfer})
    balance = copy(initial)
    for transfer in transfers
        transfer.amount >= 0 || throw(ArgumentError("負の移動量"))
        1 <= transfer.source <= length(balance) || throw(BoundsError())
        1 <= transfer.destination <= length(balance) || throw(BoundsError())
        balance[transfer.source] >= transfer.amount || throw(ArgumentError("不足"))
        balance[transfer.source] -= transfer.amount
        balance[transfer.destination] += transfer.amount
    end
    return balance
end

initial = [12, 8, 4, 6]
transfers = [
    Transfer(1, 2, 3),
    Transfer(2, 3, 2),
    Transfer(4, 1, 1),
    Transfer(3, 4, 2),
]
final = apply_transfers(initial, transfers)
@assert final == [10, 9, 4, 7]
@assert sum(final) == sum(initial)
@assert initial == [12, 8, 4, 6]
for (index, amount) in enumerate(final)
    println("架空区画 ", index, " : ", amount)
end

# T28 区画間の架空の移動量。この例の値と役割名は全て架空。
# 表示確認: コメント、文字列、型名、演算子の色を個別に見る。
# 表示確認: タブ/空白による階層が保たれ、空行が消えない。
# 表示確認: 長い識別子を含む行がページの右外へ欠けない。
# 境界条件: 空の入力と最小の1件を区別して読む。
# 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。
# レビュー観点: 失敗時に元の値を残す場所を確認する。
# レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。
# 架空パス: /fictional/archive/reading-room/2091/05/revision-02/
# 長い語: internationalization_reconciliation_preservation_boundary
# 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。
# 末尾識別子: T28-END
