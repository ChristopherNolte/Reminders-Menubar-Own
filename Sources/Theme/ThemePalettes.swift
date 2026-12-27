/// Color tokens for every scheme.
extension ThemePalette {
    static func clear(isDark: Bool) -> ThemePalette { isDark ? clearDark : clearLight }

    static func palette(for color: ThemeColor, isDark: Bool) -> ThemePalette {
        switch color {
        case .blue: clear(isDark: isDark)
        case .own: own(.defaultOwn, isDark: isDark)
        case .parchment: isDark ? parchmentDark : parchmentLight
        case .porcelain: isDark ? porcelainDark : porcelainLight
        case .sage: isDark ? sageDark : sageLight
        case .rosewood: isDark ? rosewoodDark : rosewoodLight
        case .iris: isDark ? irisDark : irisLight
        case .onyx: isDark ? onyxDark : onyxLight
        }
    }

    // MARK: Clear

    private static let clearLight = ThemePalette(
        canvas: RGBColor(hex: 0xF5F6F8),
        raised: RGBColor(hex: 0xFFFFFF),
        track: RGBColor(hex: 0x3C4452, opacity: 0.11),
        line: RGBColor(hex: 0x3C4452, opacity: 0.2),
        divider: RGBColor(hex: 0x3C4452, opacity: 0.14),
        accent: RGBColor(hex: 0x0A5FC8),
        ink: RGBColor(hex: 0x1C1E22),
        inkMuted: RGBColor(hex: 0x4F5560),
        inkFaint: RGBColor(hex: 0x767C87),
        input: RGBColor(hex: 0xFFFFFF, opacity: 0.72),
        danger: RGBColor(hex: 0xB3261E)
    )

    private static let clearDark = ThemePalette(
        canvas: RGBColor(hex: 0x24262B),
        raised: RGBColor(hex: 0x464A54),
        track: RGBColor(hex: 0xFFFFFF, opacity: 0.09),
        line: RGBColor(hex: 0xFFFFFF, opacity: 0.16),
        divider: RGBColor(hex: 0xFFFFFF, opacity: 0.1),
        accent: RGBColor(hex: 0x7CB8FF),
        ink: RGBColor(hex: 0xF3F4F6),
        inkMuted: RGBColor(hex: 0xB9BEC8),
        inkFaint: RGBColor(hex: 0x9298A3),
        input: RGBColor(hex: 0xFFFFFF, opacity: 0.08),
        danger: RGBColor(hex: 0xFF9A8F)
    )

    // MARK: Parchment

    private static let parchmentLight = ThemePalette(
        canvas: RGBColor(hex: 0xF7F3EA),
        raised: RGBColor(hex: 0xFCF9F3),
        track: RGBColor(hex: 0xEAE4D8),
        line: RGBColor(hex: 0xCBB387),
        divider: RGBColor(hex: 0xE3DAC8),
        accent: RGBColor(hex: 0x9C7F4D),
        ink: RGBColor(hex: 0x434139),
        inkMuted: RGBColor(hex: 0x766F61),
        inkFaint: RGBColor(hex: 0x989082),
        input: RGBColor(hex: 0xFDFBF6),
        danger: RGBColor(hex: 0x9E4B40),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xB89C6A),
            leaf: RGBColor(hex: 0x8F9C77),
            leafEdge: RGBColor(hex: 0x6F7C58),
            petal: RGBColor(hex: 0xE4D1A3),
            petalEdge: RGBColor(hex: 0xA68C5C)
        )
    )

    private static let parchmentDark = ThemePalette(
        canvas: RGBColor(hex: 0x24231E),
        raised: RGBColor(hex: 0x2E2C26),
        track: RGBColor(hex: 0x1A1915),
        line: RGBColor(hex: 0x8E7850),
        divider: RGBColor(hex: 0x38352D),
        accent: RGBColor(hex: 0xD4B982),
        ink: RGBColor(hex: 0xEFE9DC),
        inkMuted: RGBColor(hex: 0xBDB4A2),
        inkFaint: RGBColor(hex: 0x8E8677),
        input: RGBColor(hex: 0x2A2923),
        danger: RGBColor(hex: 0xE29B8A),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xC4A772),
            leaf: RGBColor(hex: 0x7F9468),
            leafEdge: RGBColor(hex: 0x9DB287),
            petal: RGBColor(hex: 0xB89F6B),
            petalEdge: RGBColor(hex: 0xD6BF8F)
        )
    )

    // MARK: Porcelain

    private static let porcelainLight = ThemePalette(
        canvas: RGBColor(hex: 0xF4F6FA),
        raised: RGBColor(hex: 0xFFFFFF),
        track: RGBColor(hex: 0xE5E9F1),
        line: RGBColor(hex: 0xC3CDDF),
        divider: RGBColor(hex: 0xDDE3EC),
        accent: RGBColor(hex: 0x2F5596),
        ink: RGBColor(hex: 0x1F2B40),
        inkMuted: RGBColor(hex: 0x55627A),
        inkFaint: RGBColor(hex: 0x7C879B),
        input: RGBColor(hex: 0xFBFCFE),
        danger: RGBColor(hex: 0xB3261E),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0x8FA5CB),
            leaf: RGBColor(hex: 0x8AA5D0),
            leafEdge: RGBColor(hex: 0x5F7FB3),
            petal: RGBColor(hex: 0xDBE5F5),
            petalEdge: RGBColor(hex: 0x7F97C2)
        )
    )

    private static let porcelainDark = ThemePalette(
        canvas: RGBColor(hex: 0x17202F),
        raised: RGBColor(hex: 0x263348),
        track: RGBColor(hex: 0x101827),
        line: RGBColor(hex: 0x3C4D6A),
        divider: RGBColor(hex: 0x29364B),
        accent: RGBColor(hex: 0xA9C4F2),
        ink: RGBColor(hex: 0xEDF1F8),
        inkMuted: RGBColor(hex: 0xAEB9CC),
        inkFaint: RGBColor(hex: 0x8390A8),
        input: RGBColor(hex: 0x1D283A),
        danger: RGBColor(hex: 0xFF9A8F),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0x7D95BF),
            leaf: RGBColor(hex: 0x5D7CAD),
            leafEdge: RGBColor(hex: 0x93B0DE),
            petal: RGBColor(hex: 0x9DB4D9),
            petalEdge: RGBColor(hex: 0xC3D4EF)
        )
    )

    // MARK: Sage

    private static let sageLight = ThemePalette(
        canvas: RGBColor(hex: 0xF2F5F1),
        raised: RGBColor(hex: 0xFFFFFF),
        track: RGBColor(hex: 0xE2E8E0),
        line: RGBColor(hex: 0xC2CFC0),
        divider: RGBColor(hex: 0xDAE2D8),
        accent: RGBColor(hex: 0x3D6549),
        ink: RGBColor(hex: 0x23322A),
        inkMuted: RGBColor(hex: 0x56675B),
        inkFaint: RGBColor(hex: 0x7A897E),
        input: RGBColor(hex: 0xFAFCF9),
        danger: RGBColor(hex: 0xB3261E),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xA89A63),
            leaf: RGBColor(hex: 0x8FAE90),
            leafEdge: RGBColor(hex: 0x5F8466),
            petal: RGBColor(hex: 0xE6DFB6),
            petalEdge: RGBColor(hex: 0xA3935A)
        )
    )

    private static let sageDark = ThemePalette(
        canvas: RGBColor(hex: 0x17221C),
        raised: RGBColor(hex: 0x28372E),
        track: RGBColor(hex: 0x101914),
        line: RGBColor(hex: 0x3E5446),
        divider: RGBColor(hex: 0x293A30),
        accent: RGBColor(hex: 0xA9D0B2),
        ink: RGBColor(hex: 0xEDF3EE),
        inkMuted: RGBColor(hex: 0xB0C0B4),
        inkFaint: RGBColor(hex: 0x85978A),
        input: RGBColor(hex: 0x1D2A22),
        danger: RGBColor(hex: 0xFF9A8F),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xB3A46C),
            leaf: RGBColor(hex: 0x5F8768),
            leafEdge: RGBColor(hex: 0x93BD9B),
            petal: RGBColor(hex: 0xB9AA70),
            petalEdge: RGBColor(hex: 0xD8CB94)
        )
    )

    // MARK: Rosewood

    private static let rosewoodLight = ThemePalette(
        canvas: RGBColor(hex: 0xF8F3F3),
        raised: RGBColor(hex: 0xFFFFFF),
        track: RGBColor(hex: 0xEEE4E4),
        line: RGBColor(hex: 0xDFC8CA),
        divider: RGBColor(hex: 0xECDFE0),
        accent: RGBColor(hex: 0x8A3A4B),
        ink: RGBColor(hex: 0x3B2429),
        inkMuted: RGBColor(hex: 0x73585D),
        inkFaint: RGBColor(hex: 0x957C80),
        input: RGBColor(hex: 0xFDFAFA),
        danger: RGBColor(hex: 0xB3261E),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xC08F7E),
            leaf: RGBColor(hex: 0xA3AB8C),
            leafEdge: RGBColor(hex: 0x7D8667),
            petal: RGBColor(hex: 0xEEC6C6),
            petalEdge: RGBColor(hex: 0xB57A7C)
        )
    )

    private static let rosewoodDark = ThemePalette(
        canvas: RGBColor(hex: 0x26181C),
        raised: RGBColor(hex: 0x3B272D),
        track: RGBColor(hex: 0x1B1013),
        line: RGBColor(hex: 0x5E424A),
        divider: RGBColor(hex: 0x3C2930),
        accent: RGBColor(hex: 0xEAB1BB),
        ink: RGBColor(hex: 0xF7ECEE),
        inkMuted: RGBColor(hex: 0xCBB3B8),
        inkFaint: RGBColor(hex: 0xA0868C),
        input: RGBColor(hex: 0x2E1E23),
        danger: RGBColor(hex: 0xFF9A8F),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xC79684),
            leaf: RGBColor(hex: 0x7F8A68),
            leafEdge: RGBColor(hex: 0xA9B48D),
            petal: RGBColor(hex: 0xC48A8E),
            petalEdge: RGBColor(hex: 0xE6B9B9)
        )
    )

    // MARK: Iris

    private static let irisLight = ThemePalette(
        canvas: RGBColor(hex: 0xF6F4F9),
        raised: RGBColor(hex: 0xFFFFFF),
        track: RGBColor(hex: 0xE9E5F0),
        line: RGBColor(hex: 0xD0C8E0),
        divider: RGBColor(hex: 0xE4DFED),
        accent: RGBColor(hex: 0x5F4790),
        ink: RGBColor(hex: 0x2C2440),
        inkMuted: RGBColor(hex: 0x645B78),
        inkFaint: RGBColor(hex: 0x888099),
        input: RGBColor(hex: 0xFCFBFD),
        danger: RGBColor(hex: 0xB3261E),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xA391C4),
            leaf: RGBColor(hex: 0xA0AC92),
            leafEdge: RGBColor(hex: 0x77866A),
            petal: RGBColor(hex: 0xD8CBEE),
            petalEdge: RGBColor(hex: 0x8A76B5)
        )
    )

    private static let irisDark = ThemePalette(
        canvas: RGBColor(hex: 0x1E1A2B),
        raised: RGBColor(hex: 0x322C45),
        track: RGBColor(hex: 0x151220),
        line: RGBColor(hex: 0x4B4366),
        divider: RGBColor(hex: 0x322C46),
        accent: RGBColor(hex: 0xC9B8F0),
        ink: RGBColor(hex: 0xF2EFF8),
        inkMuted: RGBColor(hex: 0xB9B1CB),
        inkFaint: RGBColor(hex: 0x9086A6),
        input: RGBColor(hex: 0x262136),
        danger: RGBColor(hex: 0xFF9A8F),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0x9A87C0),
            leaf: RGBColor(hex: 0x71805F),
            leafEdge: RGBColor(hex: 0xA3B18D),
            petal: RGBColor(hex: 0xA592CC),
            petalEdge: RGBColor(hex: 0xCFC0EE)
        )
    )

    // MARK: Onyx

    private static let onyxLight = ThemePalette(
        canvas: RGBColor(hex: 0xF7F7F6),
        raised: RGBColor(hex: 0xFFFFFF),
        track: RGBColor(hex: 0xE8E8E6),
        line: RGBColor(hex: 0xCFCFCB),
        divider: RGBColor(hex: 0xE2E2DF),
        accent: RGBColor(hex: 0x7A6233),
        ink: RGBColor(hex: 0x1D1D1C),
        inkMuted: RGBColor(hex: 0x5C5C59),
        inkFaint: RGBColor(hex: 0x82827E),
        input: RGBColor(hex: 0xFDFDFC),
        danger: RGBColor(hex: 0xB3261E),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xB39A66),
            leaf: RGBColor(hex: 0xB9B8B2),
            leafEdge: RGBColor(hex: 0x85847E),
            petal: RGBColor(hex: 0xEADFC4),
            petalEdge: RGBColor(hex: 0xA58D59)
        )
    )

    private static let onyxDark = ThemePalette(
        canvas: RGBColor(hex: 0x121212),
        raised: RGBColor(hex: 0x2A2A2A),
        track: RGBColor(hex: 0x1B1B1B),
        line: RGBColor(hex: 0x414140),
        divider: RGBColor(hex: 0x2B2B2A),
        accent: RGBColor(hex: 0xE3D3AE),
        ink: RGBColor(hex: 0xF1F0ED),
        inkMuted: RGBColor(hex: 0xB4B3AF),
        inkFaint: RGBColor(hex: 0x868581),
        input: RGBColor(hex: 0x191919),
        danger: RGBColor(hex: 0xFF9A8F),
        botanical: BotanicalPalette(
            metal: RGBColor(hex: 0xC9B480),
            leaf: RGBColor(hex: 0x6B6A65),
            leafEdge: RGBColor(hex: 0xA5A49D),
            petal: RGBColor(hex: 0xC9B98F),
            petalEdge: RGBColor(hex: 0xE9DBB8)
        )
    )
}
