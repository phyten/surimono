Receipt = Data.define(:code, :revision, :note)

class Register
  def initialize
    @rows = {}
    @history = []
  end

  def create(code, note)
    raise ArgumentError, "番号が空です" if code.strip.empty?
    raise ArgumentError, "同じ番号です" if @rows.key?(code)
    receipt = Receipt.new(code:, revision: 1, note:)
    @rows[code] = receipt
    @history << [:create, receipt]
    receipt
  end

  def revise(code, expected:, note:)
    current = @rows.fetch(code)
    raise "古い版です" unless current.revision == expected
    updated = current.with(revision: expected + 1, note:)
    @rows[code] = updated
    @history << [:revise, updated]
    updated
  end

  def each_receipt
    return enum_for(__method__) unless block_given?
    @rows.keys.sort.each { |key| yield @rows.fetch(key) }
  end

  def history_for(code)
    @history.select { |_, receipt| receipt.code == code }.freeze
  end
end

register = Register.new
register.create("RB-01", "仮受領")
register.revise("RB-01", expected: 1, note: "照合済")
register.create("RB-02", "次の箱")
register.each_receipt do |receipt|
  puts "#{receipt.code}: 第#{receipt.revision}版 #{receipt.note}"
end
raise "履歴不足" unless register.history_for("RB-01").length == 2

# T12 凍結した貸出札の訂正履歴。この例の値と役割名は全て架空。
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
# 末尾識別子: T12-END
