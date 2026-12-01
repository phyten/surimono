/**
 * 架空の資料目録を検索するための読み物。
 *
 * 外部通信、ファイル操作、永続化は行わない。
 * 文字の正規化、検索条件、順位、ページ分割を別の関数にする。
 * 完全な全文検索エンジンを実装する例ではない。
 *
 * 検索の規則:
 * - 空白で区切った語はすべて含む必要がある。
 * - 二重引用符の中は一つの句として扱う。
 * - 先頭が - の語は除外条件になる。
 * - 題名、タグ、説明の順に重みを付ける。
 * - 同点では識別子順に並べ、結果を安定させる。
 */

export type RecordId = string;

export type CatalogueRecord = Readonly<{
  id: RecordId;
  title: string;
  description: string;
  tags: readonly string[];
  year: number | null;
  status: "public" | "internal" | "pending";
}>;

export type SearchTerm = Readonly<{
  value: string;
  excluded: boolean;
}>;

export type SearchQuery = Readonly<{
  terms: readonly SearchTerm[];
  status?: CatalogueRecord["status"];
  fromYear?: number;
  toYear?: number;
}>;

export type SearchHit = Readonly<{
  record: CatalogueRecord;
  score: number;
  matchedFields: readonly ("title" | "tags" | "description")[];
}>;

export type Page<T> = Readonly<{
  items: readonly T[];
  offset: number;
  limit: number;
  total: number;
  hasNext: boolean;
}>;

/** 大文字小文字とUnicodeの合成表現だけをそろえる。 */
export function normalize(value: string): string {
  return value.normalize("NFC").toLocaleLowerCase("ja-JP");
}

/**
 * 小さな字句解析器。
 * 引用符が閉じられていなければ曖昧に補わず例外にする。
 * バックスラッシュによるエスケープはこの教材の対象外。
 */
export function parseTerms(source: string): readonly SearchTerm[] {
  const terms: SearchTerm[] = [];
  let index = 0;

  while (index < source.length) {
    while (index < source.length && /\s/u.test(source[index])) index += 1;
    if (index >= source.length) break;

    const excluded = source[index] === "-";
    if (excluded) index += 1;

    let value = "";
    if (source[index] === '"') {
      index += 1;
      while (index < source.length && source[index] !== '"') {
        value += source[index++];
      }
      if (source[index] !== '"') throw new Error("引用符が閉じていません");
      index += 1;
      if (index < source.length && !/\s/u.test(source[index])) {
        throw new Error("引用した句の後には空白が必要です");
      }
    } else {
      while (index < source.length && !/\s/u.test(source[index])) {
        value += source[index++];
      }
    }

    if (value.length === 0) throw new Error("空の検索語は使えません");
    terms.push({ value: normalize(value), excluded });
  }

  return terms;
}

function validateYears(query: SearchQuery): void {
  for (const value of [query.fromYear, query.toYear]) {
    if (value !== undefined && !Number.isInteger(value)) {
      throw new Error("年は整数で指定してください");
    }
  }
  if (
    query.fromYear !== undefined &&
    query.toYear !== undefined &&
    query.fromYear > query.toYear
  ) {
    throw new Error("開始年は終了年以前にしてください");
  }
}

function withinYears(record: CatalogueRecord, query: SearchQuery): boolean {
  const hasRange = query.fromYear !== undefined || query.toYear !== undefined;
  if (record.year === null) return !hasRange;
  if (query.fromYear !== undefined && record.year < query.fromYear) return false;
  if (query.toYear !== undefined && record.year > query.toYear) return false;
  return true;
}

function scoreRecord(record: CatalogueRecord, terms: readonly SearchTerm[]): SearchHit | null {
  const title = normalize(record.title);
  const tags = record.tags.map(normalize);
  const description = normalize(record.description);
  const fields = new Set<"title" | "tags" | "description">();
  let score = 0;

  for (const term of terms) {
    const inTitle = title.includes(term.value);
    const inTags = tags.some(tag => tag.includes(term.value));
    const inDescription = description.includes(term.value);
    const found = inTitle || inTags || inDescription;

    if (term.excluded) {
      if (found) return null;
      continue;
    }
    if (!found) return null;

    if (inTitle) { score += 5; fields.add("title"); }
    if (inTags) { score += 3; fields.add("tags"); }
    if (inDescription) { score += 1; fields.add("description"); }
  }

  return { record, score, matchedFields: [...fields] };
}

/** 入力配列を変更せず、条件に合う項目を新しい配列で返す。 */
export function search(
  records: readonly CatalogueRecord[],
  query: SearchQuery,
): readonly SearchHit[] {
  validateYears(query);
  const ids = new Set<RecordId>();
  const hits: SearchHit[] = [];

  for (const record of records) {
    if (ids.has(record.id)) throw new Error(`識別子が重複しています: ${record.id}`);
    ids.add(record.id);
    if (query.status !== undefined && record.status !== query.status) continue;
    if (!withinYears(record, query)) continue;
    const hit = scoreRecord(record, query.terms);
    if (hit !== null) hits.push(hit);
  }

  return hits.sort((left, right) => {
    if (left.score !== right.score) return right.score - left.score;
    return left.record.id < right.record.id ? -1 : left.record.id > right.record.id ? 1 : 0;
  });
}

/**
 * total は絞込み後の全件数。
 * offset が末尾を越える場合も空のページを返し、入力は切り捨てない。
 */
export function paginate<T>(items: readonly T[], offset: number, limit: number): Page<T> {
  if (!Number.isInteger(offset) || offset < 0) throw new Error("offset が不正です");
  if (!Number.isInteger(limit) || limit <= 0) throw new Error("limit が不正です");
  return {
    items: items.slice(offset, offset + limit),
    offset,
    limit,
    total: items.length,
    hasNext: offset + limit < items.length,
  };
}

export const demoRecords: readonly CatalogueRecord[] = [
  { id: "A001", title: "海岸の地図", description: "折り目と手書きの注を残した架空の地図。", tags: ["地図", "海岸"], year: 1964, status: "public" },
  { id: "A002", title: "港の仕事ノート", description: "道具の名前を記した架空の聞き書き。", tags: ["港", "聞き書き"], year: 1972, status: "public" },
  { id: "A003", title: "商店街の冊子", description: "店先の風景を集めた教材用の記録。", tags: ["商店街", "冊子"], year: 1981, status: "public" },
  { id: "A004", title: "海岸の下書き", description: "公開範囲の確認を待っている架空資料。", tags: ["海岸", "下書き"], year: null, status: "pending" },
  { id: "A005", title: "Paper and Coast", description: "A fictional bilingual exhibition guide.", tags: ["海岸", "展示"], year: 2026, status: "public" },
  { id: "A006", title: "棚卸しの控え", description: "教材のための内部確認表。", tags: ["管理", "内部"], year: 2026, status: "internal" },
];

/** 文字列の出力だけを返すデモ。実行は呼出し側が選べる。 */
export function demo(): string {
  const query: SearchQuery = {
    terms: parseTerms("海岸 -下書き"),
    status: "public",
  };
  const result = paginate(search(demoRecords, query), 0, 10);
  return result.items.map(hit => `${hit.record.id}\t${hit.score}\t${hit.record.title}`).join("\n");
}
