#import <Foundation/Foundation.h>

@interface BoxRecord : NSObject
@property(nonatomic, copy) NSString *code;
@property(nonatomic) NSInteger sheets;
@end
@implementation BoxRecord
@end

static NSDictionary<NSString *, NSNumber *> *totals(NSArray<BoxRecord *> *rows) {
    NSMutableDictionary<NSString *, NSNumber *> *result = [NSMutableDictionary dictionary];
    for (BoxRecord *row in rows) {
        NSString *group = [row.code substringToIndex:1];
        NSInteger before = [result[group] integerValue];
        result[group] = @(before + row.sheets);
    }
    return [result copy];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSMutableArray<BoxRecord *> *rows = [NSMutableArray array];
        NSArray<NSString *> *codes = @[@"A01", @"A02", @"B01", @"B02"];
        NSArray<NSNumber *> *counts = @[@12, @8, @4, @6];
        for (NSUInteger i = 0; i < codes.count; i++) {
            BoxRecord *row = [BoxRecord new];
            row.code = codes[i];
            row.sheets = counts[i].integerValue;
            [rows addObject:row];
        }
        NSDictionary *summary = totals(rows);
        NSCAssert([summary[@"A"] integerValue] == 20, @"架空区画A");
        NSCAssert([summary[@"B"] integerValue] == 10, @"架空区画B");
        NSLog(@"%@", summary);
    }
    return 0;
}

// T23 資料数をまとめる小さな収蔵表。この例の値と役割名は全て架空。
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
// 末尾識別子: T23-END
