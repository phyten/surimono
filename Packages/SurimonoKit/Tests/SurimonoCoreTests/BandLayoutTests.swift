import CoreGraphics
import SurimonoCore
import Testing

struct BandLayoutTests {
    static let addedItems: [BandLayout.Item] = [
        .readingDirection, .scrollDirection, .paperOrientation, .paperSeries, .cover, .selectText, .alwaysShowToolbar,
        .margins, .printSettings, .ignoreSlides, .beforePrinting, .viewOptions, .saveAsFile, .keysAndGestures,
    ]
    static let standardUnused: [BandLayout.Item] =
        [.pageOverview, .transition, .floatOnTop, .showOnAllSpaces] + addedItems
    static let standardSplitUnused: [BandLayout.Item] = [
        .pageOverview, .transition, .floatOnTop, .showOnAllSpaces, .readingDirection, .scrollDirection,
        .paperOrientation,
        .paperSeries, .cover, .alwaysShowToolbar, .margins, .printSettings, .ignoreSlides, .beforePrinting, .saveAsFile,
        .keysAndGestures,
    ]
    // Freeze these independently of the arrangement model so later refactors cannot redefine Standard unnoticed.
    static let standardSplit: [[BandLayout.Item]] = [
        [.formatBadge], [.selectText, .layout, .zoom, .viewOptions, .print],
        [.presentation, .style, .readingSettings, .outline, .thumbnails],
        [.chapter, .pageIndicator, .pageTurn], standardSplitUnused,
    ]
    /// The Split standard before the current one. Saved sets that copied it must keep drawing as they did.
    static var quietSplit: BandArrangement {
        BandArrangement(
            entries: [
                .topLeft: [.part(.formatBadge)], .topRight: [.part(.print)],
                .bottomLeft: [
                    .part(.presentation), .separator, .part(.style), .part(.outline), .separator, .part(.layout),
                    .separator, .part(.zoom), .part(.thumbnails),
                ],
                .bottomRight: [.part(.chapter), .part(.pageIndicator), .part(.pageTurn), .part(.readingSettings)],
            ], unused: standardUnused)
    }
    static let standardTop: [[BandLayout.Item]] = [
        [.formatBadge, .pageIndicator, .chapter],
        [.presentation, .style, .outline, .layout, .zoom, .thumbnails, .readingSettings, .print],
        [], [], [.pageTurn] + standardUnused,
    ]
    static let workedWidths: [BandLayout.Item: BandLayout.Widths] = [
        .formatBadge: .init(full: 30), .pageIndicator: .init(full: 50),
        .presentation: .init(full: 120, compact: 50), .style: .init(full: 90, compact: 40),
        .outline: .init(full: 60, compact: 30), .layout: .init(full: 60),
        .transition: .init(full: 100, compact: 40), .zoom: .init(full: 50),
        .thumbnails: .init(full: 30), .floatOnTop: .init(full: 28), .pageTurn: .init(full: 60),
        .print: .init(full: 70, compact: 34),
    ]

    @Test("準備中の語を先に畳み、幅を詰めても進捗とページ数を残す")
    func preparationWidth() throws {
        let widths: [BandLayout.Item: BandLayout.Widths] = [
            .pageIndicator: .init(full: 90, withoutSuffix: 50), .style: .init(full: 50, compact: 20),
        ]
        func plan(_ width: CGFloat) -> BandRowPlan? {
            BandLayout.resolve(
                arrangement: .init(bottomLeft: [.style], bottomRight: [.pageIndicator]),
                mode: .split, availableItems: Set(widths.keys),
                measurements: .init(items: widths, name: 0, scrubber: 120),
                metrics: .init(topFixed: 0, bottomFixed: 0, separator: 0, titleGap: 0, toolGap: 0, outerGap: 0),
                availableWidth: width
            ).bottom
        }
        #expect(plan(260)?.forms[.pageIndicator] == .full)
        #expect(plan(220)?.showsScrubber == true)
        #expect(plan(220)?.forms == [.style: .full, .pageIndicator: .withoutSuffix])
        #expect(plan(190)?.showsScrubber == true && plan(189)?.showsScrubber == false)
        #expect(plan(100)?.forms == [.style: .compact, .pageIndicator: .withoutSuffix])
        #expect(plan(50)?.forms == [.pageIndicator: .withoutSuffix])
        #expect(plan(30)?.minimumWidth == 50)
    }

    @Test("標準の上下配置は現在の部品順と一致する")
    func frozenSplit() {
        let top = BandLayout.Item.allCases.filter { BandLayout.position(of: $0, in: .split) == .top }
        let bottom = BandLayout.Item.allCases.prefix { $0 != .readingDirection }
            .filter { BandLayout.position(of: $0, in: .split) == .bottom }
        #expect(top == [.formatBadge, .floatOnTop, .showOnAllSpaces, .print])
        #expect(
            bottom.filter { $0.group != nil } == [
                .presentation, .style, .outline, .pageOverview, .layout, .transition, .zoom, .thumbnails,
            ])
        #expect(bottom.filter { $0.group == nil } == [.pageIndicator, .pageTurn])
    }

    @Test("上だけの標準と前の上下配置の標準の三つの幅は従来と同じ表示形と名前幅になる", arguments: [1000, 650, 250])
    func workedStandard(available: Int) {
        let topItems = Self.standardTop[0] + Self.standardTop[1]
        let top = BandLayout.plan(
            widths: Self.workedWidths.filter { topItems.contains($0.key) }, fixed: 150, separator: 10,
            name: 120, available: CGFloat(available))
        let split = Self.quietSplit
        let splitTopItems = (split.topLeft + split.topRight).compactMap(\.item)
        let bottomItems = (split.bottomLeft + split.bottomRight).compactMap(\.item)
        let splitTop = BandLayout.plan(
            widths: Self.workedWidths.filter { splitTopItems.contains($0.key) },
            fixed: 150, separator: 10, name: 120, available: CGFloat(available))
        let bottom = BandLayout.plan(
            widths: Self.workedWidths.filter { bottomItems.contains($0.key) },
            fixed: 30, separator: 10, name: 0, available: CGFloat(available), steps: BandLayout.bottomSteps)
        switch available {
        case 1000:
            #expect(top.forms.count == 9 && top.forms.values.allSatisfy { $0 == .full })
            #expect(top.overflow == [] && top.nameWidth == 120)
            #expect(splitTop.forms == [.formatBadge: .full, .print: .full])
            #expect(splitTop.overflow == [] && splitTop.nameWidth == 120)
            #expect(bottom.forms.count == 8 && bottom.forms.values.allSatisfy { $0 == .full })
            #expect(bottom.overflow == [])
        case 650:
            #expect(
                top.forms == [
                    .pageIndicator: .full, .presentation: .compact, .style: .compact, .outline: .compact,
                    .layout: .full,
                    .zoom: .full, .thumbnails: .full, .print: .full,
                ])
            #expect(top.overflow == [.formatBadge])
            #expect(top.nameWidth == 90)
            #expect(splitTop.forms == [.formatBadge: .full, .print: .full])
            #expect(splitTop.overflow == [] && splitTop.nameWidth == 120)
            #expect(
                bottom.forms == [
                    .presentation: .full, .style: .full, .outline: .full, .layout: .full,
                    .zoom: .full, .thumbnails: .full, .pageIndicator: .full, .pageTurn: .full,
                ])
            #expect(bottom.overflow == [])
        default:
            #expect(top.forms == [.print: .compact] && top.nameWidth == 66)
            #expect(
                top.overflow == [
                    .formatBadge, .pageIndicator, .presentation, .style, .outline,
                    .layout, .zoom, .thumbnails,
                ])
            #expect(splitTop.forms == [.print: .compact] && splitTop.nameWidth == 66)
            #expect(splitTop.overflow == [.formatBadge])
            #expect(bottom.forms == [.presentation: .compact, .zoom: .full, .thumbnails: .full, .pageIndicator: .full])
            #expect(bottom.overflow == [.style, .outline, .layout, .pageTurn])
        }
        #expect(bottom.nameWidth == 0)
    }

    private let widths: [BandLayout.Item: BandLayout.Widths] = [
        .formatBadge: .init(full: 30), .pageIndicator: .init(full: 50),
        .presentation: .init(full: 120, compact: 50), .style: .init(full: 90, compact: 40),
        .layout: .init(full: 60), .transition: .init(full: 100, compact: 40),
        .zoom: .init(full: 50), .thumbnails: .init(full: 30), .print: .init(full: 70, compact: 34),
    ]

    private let bottomWidths: [BandLayout.Item: BandLayout.Widths] = [
        .style: .init(full: 90, compact: 40), .outline: .init(full: 60, compact: 30), .layout: .init(full: 60),
        .transition: .init(full: 100, compact: 40), .pageIndicator: .init(full: 50), .pageTurn: .init(full: 60),
    ]

    private func bottomPlan(_ available: CGFloat) -> BandLayout.Plan {
        BandLayout.plan(
            widths: bottomWidths, fixed: 30, separator: 10, name: 0, available: available,
            steps: BandLayout.bottomSteps)
    }

    private func plan(_ available: CGFloat, name: CGFloat = 120) -> BandLayout.Plan {
        BandLayout.plan(widths: widths, fixed: 150, separator: 10, name: name, available: available)
    }

    @Test("操作スペースの部品は最前面に固定の直後に並ぶ")
    func itemsFollowTheSpecification() {
        #expect(
            BandLayout.Item.allCases == [
                .formatBadge, .pageIndicator, .presentation, .style, .outline, .pageOverview, .layout, .transition,
                .zoom,
                .thumbnails, .floatOnTop, .showOnAllSpaces, .pageTurn, .print,
            ] + Self.addedItems + [.chapter, .readingSettings])
    }

    @Test("名前を先に省き、タイトルと操作を畳み、最前面に固定は最後まで残してから印刷をアイコンにする")
    func stepsFollowTheSpecification() {
        #expect(
            BandLayout.steps == [
                .compact(.formatBadge), .compact(.style), .compact(.transition), .compact(.presentation),
                .compact(.outline), .compact(.thumbnails), .compact(.readingSettings),
                .remove(.chapter), .remove(.readingSettings), .remove(.formatBadge), .remove(.pageIndicator),
                .remove(.style),
                .remove(.transition),
                .remove(.layout), .remove(.outline), .remove(.presentation), .remove(.thumbnails), .remove(.zoom),
                .remove(.floatOnTop), .remove(.showOnAllSpaces), .compact(.print),
            ])
    }

    @Test("形式の印は認識名、形式名の順で帯から外れる")
    func recognitionGivesWayFirst() {
        func form(_ width: CGFloat) -> BandLayout.Form? {
            BandLayout.resolve(
                arrangement: .init(topLeft: [.formatBadge], topRight: [.print]), mode: .top,
                availableItems: [.formatBadge, .print],
                measurements: .init(
                    items: [.formatBadge: .init(full: 140, compact: 28), .print: .init(full: 40)], name: 0),
                metrics: .init(topFixed: 0, bottomFixed: 0, separator: 0, titleGap: 0, toolGap: 0, outerGap: 0),
                availableWidth: width + 40
            ).top.forms[.formatBadge]
        }
        #expect(form(140) == .full)
        #expect(form(139) == .compact)
        #expect(form(28) == .compact)
        #expect(form(27) == nil)
    }

    @Test("最前面に固定は、ほかの道具がすべて外れるまで帯に残る")
    func pinStaysLate() {
        var withPin = widths
        withPin[.floatOnTop] = .init(full: 28)
        let narrow = BandLayout.plan(widths: withPin, fixed: 150, separator: 10, name: 120, available: 400)
        #expect(narrow.forms[.floatOnTop] == .full)
        #expect(narrow.overflow.contains(.style) && narrow.overflow.contains(.layout))
        let narrowest = BandLayout.plan(widths: withPin, fixed: 150, separator: 10, name: 120, available: 300)
        #expect(narrowest.overflow.last == .floatOnTop)
    }

    @Test("下の帯は名前を省いたあと、見方の操作から畳み、ページ表示を最後まで残す")
    func bottomStepsFollowTheSpecification() {
        #expect(
            BandLayout.bottomSteps == [
                .compact(.formatBadge), .compact(.style), .compact(.transition), .compact(.presentation),
                .compact(.outline), .compact(.thumbnails), .compact(.readingSettings),
                .remove(.chapter), .remove(.readingSettings), .remove(.transition), .remove(.layout),
                .remove(.pageTurn), .remove(.style),
                .remove(.outline),
                .remove(.presentation), .remove(.thumbnails), .remove(.zoom), .remove(.pageIndicator),
            ])
    }

    @Test("上下配置では形式の印と窓の切り替えと印刷を上の帯に割り当てる")
    func splitPlacesItems() {
        let top = BandLayout.Item.allCases.filter { BandLayout.position(of: $0, in: .split) == .top }
        #expect(top == [.formatBadge, .floatOnTop, .showOnAllSpaces, .print])
    }

    @Test("上だけなら、すべての部品が上の帯に並ぶ")
    func topKeepsEverything() {
        #expect(BandLayout.Item.allCases.allSatisfy { BandLayout.position(of: $0, in: .top) == .top })
    }

    @Test(
        "下の帯も幅の境界を1pt下回ると次の部品だけが場所を空ける",
        arguments: [
            (460, [], []),
            (459, [], [.style]),
            (409, [], [.style, .transition]),
            (349, [], [.outline, .style, .transition]),
            (319, [.transition], [.outline, .style]),
            (279, [.layout, .transition], [.outline, .style]),
            (209, [.layout, .transition, .pageTurn], [.outline, .style]),
            (149, [.style, .layout, .transition, .pageTurn], [.outline]),
            (109, [.style, .outline, .layout, .transition, .pageTurn], []),
            (79, [.pageIndicator, .style, .outline, .layout, .transition, .pageTurn], []),
        ] as [(CGFloat, [BandLayout.Item], Set<BandLayout.Item>)])
    func bottomBoundaries(available: CGFloat, overflow: [BandLayout.Item], compact: Set<BandLayout.Item>) {
        let result = bottomPlan(available)
        #expect(result.overflow == overflow)
        #expect(Set(result.forms.filter { $0.value == .compact }.keys) == compact)
    }

    @Test("下の帯は名前を持たないので、名前の場所を取らない")
    func bottomBandHasNoName() {
        #expect(bottomPlan(480).nameWidth == 0)
        #expect(!bottomPlan(480).showsName)
    }

    @Test("すべて入る幅では元の形で並びファイル名も元の幅になる")
    func everythingFits() {
        let result = plan(2000)
        #expect(result.forms.count == 9)
        #expect(result.forms.values.allSatisfy { $0 == .full })
        #expect(result.overflow.isEmpty)
        #expect(result.nameWidth == 120)
    }

    @Test("ファイル名は80ptまで縮めてから部品を畳む")
    func nameShrinksFirst() {
        let result = plan(860)
        #expect(result.forms.values.allSatisfy { $0 == .full })
        #expect(result.nameWidth == 80)
    }

    @Test(
        "幅の境界を1pt下回ると次の部品だけが場所を空ける",
        arguments: [
            (860, [], []),
            (859, [], [.style]),
            (809, [], [.style, .transition]),
            (749, [], [.presentation, .style, .transition]),
            (679, [.formatBadge], [.presentation, .style, .transition]),
            (649, [.formatBadge, .pageIndicator], [.presentation, .style, .transition]),
            (599, [.formatBadge, .pageIndicator, .style], [.presentation, .transition]),
            (549, [.formatBadge, .pageIndicator, .style, .transition], [.presentation]),
            (509, [.formatBadge, .pageIndicator, .style, .layout, .transition], [.presentation]),
            (439, [.formatBadge, .pageIndicator, .presentation, .style, .layout, .transition], []),
            (379, [.formatBadge, .pageIndicator, .presentation, .style, .layout, .transition, .thumbnails], []),
            (349, [.formatBadge, .pageIndicator, .presentation, .style, .layout, .transition, .zoom, .thumbnails], []),
            (
                299, [.formatBadge, .pageIndicator, .presentation, .style, .layout, .transition, .zoom, .thumbnails],
                [.print]
            ),
        ] as [(CGFloat, [BandLayout.Item], Set<BandLayout.Item>)])
    func boundaries(available: CGFloat, overflow: [BandLayout.Item], compact: Set<BandLayout.Item>) {
        let result = plan(available)
        #expect(result.overflow == overflow)
        #expect(Set(result.forms.filter { $0.value == .compact }.keys) == compact)
        #expect(result.nameWidth >= 80)
    }

    @Test("文書にない部品は測らず畳む手順も飛ばす")
    func absentItemsAreSkipped() {
        let web: [BandLayout.Item: BandLayout.Widths] = [
            .formatBadge: .init(full: 30), .presentation: .init(full: 120, compact: 50),
            .print: .init(full: 70, compact: 34),
        ]
        let result = BandLayout.plan(widths: web, fixed: 150, separator: 10, name: 120, available: 379)
        #expect(result.forms == [.presentation: .compact, .print: .full])
        #expect(result.overflow == [.formatBadge])
    }

    @Test("翻訳でラベルが長くなっても実測幅に従って畳む")
    func longLocalizedLabels() {
        let widths: [BandLayout.Item: BandLayout.Widths] = [
            .style: .init(full: 260, compact: 40), .transition: .init(full: 240, compact: 40),
            .layout: .init(full: 200), .print: .init(full: 130, compact: 34),
        ]
        let result = BandLayout.plan(widths: widths, fixed: 100, separator: 0, name: 120, available: 360)
        #expect(result.forms == [.print: .full])
        #expect(result.nameWidth == 120)
    }

    @Test("畳み切っても足りなければ名前を縮め印刷と固定部分を残す")
    func nameGivesWayLast() {
        #expect(plan(210).forms == [.print: .compact])
        #expect(plan(210).nameWidth == 26)
        #expect(plan(210).showsName)
        #expect(plan(200).nameWidth == 16)
        #expect(!plan(200).showsName)
    }

    @Test("短いファイル名は80ptより狭い元の幅で場所を取る")
    func shortName() {
        let result = plan(830, name: 50)
        #expect(result.forms.values.allSatisfy { $0 == .full })
        #expect(result.nameWidth == 50)
    }
}
