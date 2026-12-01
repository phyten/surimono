#!/usr/bin/env python3
"""中綴じの論理ページ順を読むための教材。

このファイルはページの対応だけを計算する。
ファイルの変更、外部通信、実際の印刷は行わない。
用紙の表裏の反転方法はプリンター側の設定なので扱わない。

例:
    論理 8 ページを左とじにすると、外側の紙は
    表面 [8, 1]、裏面 [2, 7] になる。
    紙を重ねて折った時に、論理ページが順に読める。

Python 3.10 以降の標準ライブラリだけを使用する。
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum
from typing import Iterable


class Binding(str, Enum):
    """折った冊子をどちら側で綴じるか。"""

    LEFT = "left"
    RIGHT = "right"


@dataclass(frozen=True)
class Page:
    """number=None は面付けのために追加した白紙。"""

    number: int | None

    @property
    def label(self) -> str:
        return "blank" if self.number is None else str(self.number)


@dataclass(frozen=True)
class Side:
    left: Page
    right: Page

    def reversed(self) -> Side:
        return Side(left=self.right, right=self.left)

    def pages(self) -> tuple[Page, Page]:
        return self.left, self.right


@dataclass(frozen=True)
class Sheet:
    """index は折丁内の外側から数えた用紙番号。"""

    signature: int
    index: int
    front: Side
    back: Side

    def pages(self) -> tuple[Page, ...]:
        return self.front.pages() + self.back.pages()


@dataclass(frozen=True)
class Booklet:
    logical_count: int
    binding: Binding
    sheets: tuple[Sheet, ...]

    @property
    def padded_count(self) -> int:
        return len(self.sheets) * 4

    @property
    def blank_count(self) -> int:
        return sum(page.number is None for page in self.all_pages())

    def all_pages(self) -> Iterable[Page]:
        for sheet in self.sheets:
            yield from sheet.pages()


def require_nonnegative_integer(value: int, name: str) -> None:
    # bool は int の派生型なので、明示的に除外する。
    if type(value) is not int or value < 0:
        raise ValueError(f"{name} must be a nonnegative integer")


def padded_pages(logical_count: int) -> int:
    """中綴じは一枚の紙に表裏合わせて四つのページを置く。"""
    require_nonnegative_integer(logical_count, "logical_count")
    return ((logical_count + 3) // 4) * 4


def page_or_blank(local_number: int, count: int, offset: int) -> Page:
    if 1 <= local_number <= count:
        return Page(offset + local_number)
    return Page(None)


def make_signature(
    count: int,
    *,
    offset: int = 0,
    signature: int = 1,
    binding: Binding = Binding.LEFT,
) -> tuple[Sheet, ...]:
    """一つの折丁を、外側の紙から内側の紙へ並べる。

    offset は前の折丁までに存在する論理ページ数。
    白紙には番号を付けないので、後続の番号も増えない。
    """
    require_nonnegative_integer(count, "count")
    require_nonnegative_integer(offset, "offset")
    if signature < 1:
        raise ValueError("signature must be positive")
    if not isinstance(binding, Binding):
        raise ValueError("binding must be a Binding value")

    total = padded_pages(count)
    sheets: list[Sheet] = []
    for index in range(total // 4):
        outer = total - 2 * index
        inner = 1 + 2 * index
        front = Side(
            page_or_blank(outer, count, offset),
            page_or_blank(inner, count, offset),
        )
        back = Side(
            page_or_blank(inner + 1, count, offset),
            page_or_blank(outer - 1, count, offset),
        )
        if binding is Binding.RIGHT:
            front = front.reversed()
            back = back.reversed()
        sheets.append(Sheet(signature, index + 1, front, back))
    return tuple(sheets)


def plan_booklet(
    count: int,
    *,
    binding: Binding = Binding.LEFT,
    signature_pages: int | None = None,
) -> Booklet:
    """必要なら複数の折丁へ分ける。

    signature_pages は四の倍数で指定する。
    最後の折丁だけが短いとき、その折丁の末尾へ白紙を加える。
    0 ページの入力は 0 枚の計画として扱う。
    """
    require_nonnegative_integer(count, "count")
    if not isinstance(binding, Binding):
        raise ValueError("binding must be a Binding value")
    if signature_pages is not None:
        if type(signature_pages) is not int:
            raise ValueError("signature_pages must be an integer")
        if signature_pages <= 0 or signature_pages % 4:
            raise ValueError("signature_pages must be a positive multiple of 4")

    limit = signature_pages or max(4, padded_pages(count))
    sheets: list[Sheet] = []
    offset = 0
    signature = 1
    while offset < count:
        local_count = min(limit, count - offset)
        sheets.extend(
            make_signature(
                local_count,
                offset=offset,
                signature=signature,
                binding=binding,
            )
        )
        offset += local_count
        signature += 1

    result = Booklet(count, binding, tuple(sheets))
    validate_plan(result)
    return result


def validate_plan(booklet: Booklet) -> None:
    """全論理ページが一度ずつ現れ、余りだけが白紙であることを確認。"""
    numbers = [page.number for page in booklet.all_pages() if page.number is not None]
    expected = list(range(1, booklet.logical_count + 1))
    if sorted(numbers) != expected:
        raise ValueError("logical pages are missing or duplicated")
    if booklet.padded_count != booklet.logical_count + booklet.blank_count:
        raise ValueError("the number of physical slots does not match")


def describe(booklet: Booklet) -> str:
    """人が読み取れる一覧へ変換する。ファイルは作らない。"""
    lines = [
        f"logical pages: {booklet.logical_count}",
        f"sheets: {len(booklet.sheets)}",
        f"blank slots: {booklet.blank_count}",
        f"binding: {booklet.binding.value}",
    ]
    for sheet in booklet.sheets:
        front = ", ".join(page.label for page in sheet.front.pages())
        back = ", ".join(page.label for page in sheet.back.pages())
        lines.append(
            f"signature {sheet.signature}, sheet {sheet.index}: "
            f"front [{front}], back [{back}]"
        )
    return "\n".join(lines)


def examples() -> tuple[Booklet, ...]:
    return (
        plan_booklet(8),
        plan_booklet(11),
        plan_booklet(12, binding=Binding.RIGHT),
        plan_booklet(22, signature_pages=16),
    )


if __name__ == "__main__":
    for number, example in enumerate(examples(), start=1):
        print(f"Example {number}")
        print(describe(example))
        print()
