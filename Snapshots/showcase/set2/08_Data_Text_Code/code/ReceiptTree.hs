module Main where

data Tree a = Empty | Node (Tree a) a (Tree a)
  deriving (Eq, Show)

insert :: Ord a => a -> Tree a -> Tree a
insert value Empty = Node Empty value Empty
insert value (Node left current right)
  | value < current = Node (insert value left) current right
  | value > current = Node left current (insert value right)
  | otherwise       = Node left current right

member :: Ord a => a -> Tree a -> Bool
member _ Empty = False
member value (Node left current right)
  | value < current = member value left
  | value > current = member value right
  | otherwise       = True

ordered :: Tree a -> [a]
ordered Empty = []
ordered (Node left value right) = ordered left ++ [value] ++ ordered right

height :: Tree a -> Int
height Empty = 0
height (Node left _ right) = 1 + max (height left) (height right)

main :: IO ()
main = do
  let labels = ["HS-04", "HS-02", "HS-06", "HS-01", "HS-03", "HS-05", "HS-07"]
      tree = foldr insert Empty (reverse labels)
  putStrLn "架空札の整列"
  print (ordered tree)
  print (height tree)
  print (member "HS-05" tree)
  print (member "HS-09" tree)

-- T29 架空札の二分探索木。この例の値と役割名は全て架空。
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
-- 末尾識別子: T29-END
