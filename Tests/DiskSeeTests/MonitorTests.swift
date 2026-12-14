import Foundation
import Testing
import DiskCore
@testable import DiskSee

@MainActor
private func testStore(_ test: (UserDefaults) throws -> Void) throws {
    let name = "app.diskseesee.DiskSee.tests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    try test(store)
}

private func tick(time: Double, active: [Finding] = [], incident: Incident? = nil) -> Update {
    Update(sample: Sample(time: time, duration: 2, disk: Rates(read: 20 * MB, write: 70 * MB)),
           detection: Detection(active: active), incidents: incident.map { [$0] } ?? [])
}

@Test @MainActor func readsVersionOneDataAndPersistsNewSettings() throws {
    try testStore { defaults in
        let preferences = #"{"compact":true,"notifications":false,"range":300,"ranking":"读取","rules":{"sensitivity":"灵敏","enabled":["读取","写入"]}}"#
        defaults.set(Data(preferences.utf8), forKey: "preferences.v1")
        let previous = #"[{"id":"FA7D0558-5C06-4501-93E4-0E29A9A478D2","date":123,"pressure":"正常","finding":{"metric":"写入","value":100000000,"reason":"sustained"}}]"#
        defaults.set(Data(previous.utf8), forKey: "incidents.v1")
        let monitor = Monitor(defaults: defaults)
        #expect(monitor.preferences.compact)
        #expect(monitor.preferences.ranking == .read)
        #expect(monitor.preferences.rules.enabled == [.read, .write])
        #expect(monitor.range == .fiveMinutes)
        #expect(monitor.preferences.summary == nil)
        #expect(monitor.incidents.first?.finding.metric == .write)
        monitor.preferences.summary = .range
        let next = Monitor(defaults: defaults)
        #expect(next.preferences.summary == .range)
        #expect(next.incidents.count == 1)
    }
}

@Test @MainActor func tracksWithoutWritingOnEachSample() throws {
    try testStore { defaults in
        let monitor = Monitor(defaults: defaults)
        let write = Finding(.write, .sustained, 70 * MB)
        let event = Incident(finding: write, pressure: .normal)
        monitor.apply(tick(time: 2, active: [write], incident: event))
        let initial = try #require(defaults.data(forKey: "incidents.v1"))
        for i in 2...31 { monitor.apply(tick(time: Double(i * 2), active: [write])) }
        #expect(monitor.chart.latest == nil)
        #expect(defaults.data(forKey: "incidents.v1") == initial)
        #expect(monitor.progress(for: event)?.amount == 4200 * MB)
        monitor.visible = true
        #expect(monitor.chart.totals?.write == 4200 * MB)
        #expect(monitor.markers.first?.id == event.id)
        monitor.showIncident(event.id)
        #expect(monitor.selectedIncident == event.id)
        #expect(!monitor.unread)
        monitor.apply(tick(time: 64))
        #expect(Monitor(defaults: defaults).incidents.first?.progress?.seconds == 60)
    }
}

@Test @MainActor func filteredClearingPreservesOtherEventsAndEndsTracking() throws {
    try testStore { defaults in
        let monitor = Monitor(defaults: defaults)
        let write = Finding(.write, .sustained, 70 * MB)
        let read = Finding(.read, .amount, 12 * GB)
        let first = Incident(finding: write, pressure: .unknown)
        let second = Incident(finding: read, pressure: .unknown)
        monitor.visible = true
        monitor.apply(tick(time: 2, active: [write], incident: first))
        monitor.page = .history
        monitor.historyFilter = .write
        monitor.apply(tick(time: 4, active: [write, read], incident: second))
        #expect(monitor.unread)
        monitor.clearHistory()
        monitor.apply(tick(time: 6, active: [write, read]))
        monitor.finishTracking()
        let restored = Monitor(defaults: defaults)
        #expect(restored.incidents.map(\.id) == [second.id])
        #expect(restored.incidents.first?.progress?.amount == 40 * MB)
    }
}
