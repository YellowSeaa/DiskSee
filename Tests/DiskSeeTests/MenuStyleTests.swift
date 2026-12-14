import AppKit
import DiskCore
import Testing
@testable import DiskSee

@Test func menuValuesUseTheRightCounter() {
    let rates = Rates(read: 8.3 * MB, write: 126_000)
    func display(_ mode: MenuLayout) -> MenuDisplay.Value {
        MenuDisplay(style: MenuStyle(layout: mode), rates: rates, capacity: Capacity(total: 1000, available: 140)).value
    }
    #expect(display(.stacked) == .pair("8.3M", "126K"))
    #expect(display(.inline) == .pair("8.3M", "126K"))
    #expect(display(.combined) == .single("8.4M"))
    #expect(display(.read) == .single("8.3M"))
    #expect(display(.write) == .single("126K"))
    #expect(display(.capacity) == .used(86))
    #expect(display(.icon) == .icon)
    #expect(MenuDisplay(style: MenuStyle(), rates: nil, capacity: nil).value == .pair("—", "—"))
    #expect(MenuDisplay(style: MenuStyle(layout: .capacity), rates: rates, capacity: nil).value == .used(nil))
}

@Test func ratesStayCompactAtUnitBoundaries() {
    #expect(Quantity.menu(nil) == "—")
    #expect(Quantity.menu(.infinity) == "—")
    #expect(Quantity.menu(.nan) == "—")
    #expect(Quantity.menu(0) == "0K")
    #expect(Quantity.menu(999) == "999B")
    #expect(Quantity.menu(1_000) == "1.0K")
    #expect(Quantity.menu(999_499) == "999K")
    #expect(Quantity.menu(999_500) == "1.0M")
    #expect(Quantity.menu(1.5 * GB) == "1.5G")
    for unit in [1.0, 1000, MB, GB] {
        for value in [0, 1, 9.94, 9.95, 99.8, 999, 999.5] {
            #expect(Quantity.menu(value * unit).count <= 4)
        }
    }
}

@Test func unchangedLayoutsAvoidRedrawingHiddenValues() {
    let a = Rates(read: MB, write: MB)
    let b = Rates(read: GB, write: MB)
    for layout in [MenuLayout.write, .icon, .capacity] {
        let style = MenuStyle(layout: layout)
        let first = MenuDisplay(style: style, rates: a, capacity: nil)
        let next = MenuDisplay(style: style, rates: b, capacity: nil)
        #expect(first == next)
        let alert = MenuDisplay(style: style, rates: b, capacity: nil, badge: true)
        #expect(alert != next)
        #expect(alert.size == first.size)
    }
}

@Test func activityUsesThirtySecondsAndOneSharedScale() throws {
    let readings = [
        Sample(time: 10, duration: 2, disk: Rates(read: 999 * MB, write: 0)),
        Sample(time: 12, duration: 2, disk: Rates(read: 0, write: 4 * MB)),
        Sample(time: 38, duration: 2, disk: Rates(read: 8 * MB, write: 2 * MB)),
        Sample(time: 39, duration: 1, disk: Rates(read: MB, write: 2 * MB)),
        Sample(time: 40, duration: 1, disk: Rates(read: 5 * MB, write: 2 * MB))
    ]
    let image = MenuDisplay(style: MenuStyle(layout: .activity), rates: readings.last?.disk,
                            capacity: nil, samples: readings[...])
    guard case .history(let bars) = image.value else {
        Issue.record("Activity layout must show both traces")
        return
    }
    #expect(bars.count == 15)
    #expect(bars.first == .init(read: 0, write: 4))
    #expect(bars[13] == .init(read: 8, write: 2))
    #expect(bars.last == .init(read: 3, write: 2))
    let empty = MenuDisplay(style: MenuStyle(layout: .activity), rates: nil, capacity: nil)
    #expect(empty.value == .history([]))
}

@Test @MainActor func menuStyleIsImmediateAndSurvivesRelaunch() throws {
    let name = "app.diskseesee.DiskSee.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let old = #"{"compact":true,"notifications":false,"range":300,"ranking":"内存","rules":{"sensitivity":"灵敏","enabled":["读取","写入"]}}"#
    defaults.set(Data(old.utf8), forKey: "preferences.v1")
    let model = Monitor(defaults: defaults)
    #expect(model.menuDisplay.style.layout == .icon)
    var changes = 0
    model.statusChanged = { changes += 1 }
    let choice = MenuStyle(layout: .inline, symbol: .stack, labels: .latin, colored: true)
    model.preferences.menu = choice
    #expect(changes == 1)
    #expect(model.menuDisplay.style == choice)
    #expect(!model.preferences.compact)
    let restored = Monitor(defaults: defaults)
    #expect(restored.menuDisplay.style == choice)
    #expect(restored.preferences.rules.sensitivity == .sensitive)
    #expect(restored.preferences.ranking == .memory)
    #expect(restored.range == .fiveMinutes)
    restored.preferences.menu.layout = .icon
    #expect(restored.preferences.compact)
    #expect(restored.menuDisplay.style.symbol == .stack)
    restored.preferences.menu = MenuStyle()
    #expect(restored.menuDisplay.style == MenuStyle())
    #expect(restored.preferences.rules.enabled == [.read, .write])
}

@Test @MainActor func everyStyleFitsTheStatusBar() throws {
    // 999M is the widest ordinary speed. Verify actual font rasterization,
    // including the last character, at both backing scales.
    let busy = Rates(read: 999 * MB, write: 999 * MB)
    for layout in MenuLayout.allCases {
        for symbol in DiskSymbol.allCases {
            for labels in RateLabels.allCases {
                let style = MenuStyle(layout: layout, symbol: symbol, labels: labels, colored: true)
                let rates = layout == .combined ? Rates(read: 998 * MB, write: MB) : busy
                let display = MenuDisplay(style: style, rates: rates,
                                          capacity: Capacity(total: GB, available: 0), badge: true)
                #expect(display.size == MenuDisplay.example(style).size)
                #expect(display.size.height == 22)
                for scale in [1, 2] {
                    for dark in [true, false] {
                        let cgImage = try #require(display.image(scale: CGFloat(scale), dark: dark))
                        #expect(cgImage.width == Int(display.size.width) * scale)
                        #expect(cgImage.height == 22 * scale)
                        let bitmap = NSBitmapImageRep(cgImage: cgImage)
                        let edge = (0..<cgImage.height).map { bitmap.colorAt(x: cgImage.width - 1, y: $0)?.alphaComponent ?? 0 }
                        #expect(edge.max() ?? 0 < 0.2, "Clipped \(layout.rawValue) at \(scale)×")
                        // The integrated alert dot must remain visible, even in icon-only mode.
                        let dot = try #require(bitmap.colorAt(x: 16 * scale, y: 5 * scale))
                        #expect(dot.alphaComponent > 0.9)
                    }
                }
            }
        }
    }
}

@Test func newerStyleNamesOnlyResetUnsupportedOptions() throws {
    let json = #"{"layout":"future","symbol":"stack","labels":"latin","colored":true}"#
    let style = try JSONDecoder().decode(MenuStyle.self, from: Data(json.utf8))
    #expect(style.layout == .stacked)
    #expect(style.symbol == .stack)
    #expect(style.labels == .latin)
    #expect(style.colored)
}

@Test @MainActor func legacySpeedDisplayDefaultsToDiskAndChineseLabels() throws {
    let json = #"{"compact":false,"notifications":false,"range":60,"ranking":"写入","rules":{"sensitivity":"标准","enabled":["写入"]}}"#
    let prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
    #expect(prefs.menu == MenuStyle(layout: .stacked, symbol: .drive, labels: .chinese))
    #expect(prefs.rules.enabled == [.write])
}
