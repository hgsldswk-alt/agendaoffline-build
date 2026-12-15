import XCTest
@testable import Agenda

final class CoreTests: XCTestCase {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!; return c }()
    var day: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 9))! }
    func at(_ h: Int, _ m: Int = 0) -> Date { day.addingTimeInterval(TimeInterval(h * 3600 + m * 60)) }

    func booking(_ start: Date, _ minutes: Int, _ status: AppointmentStatus = .pending, price: Double = 50, client: UUID? = nil) -> Appointment {
        var a = Appointment(clientID: client, clientName: "Ana", start: start, minutes: minutes, price: price)
        a.status = status
        return a
    }

    func testNightlyPlanCoversDaysWithoutOpeningTheApp() {
        var d = AppData()
        let nextDay = at(24 + 10), inFiveDays = at(5 * 24 + 9)
        d.appointments = [booking(nextDay, 60), booking(nextDay.addingTimeInterval(7200), 60, .cancelled), booking(inFiveDays, 60, .confirmed)]
        let plan = Reminders.plan(d, now: at(8), calendar: cal)
        XCTAssertEqual(plan.map { $0.fire.day }, [9, 13], "the evening before each day with clients")
        XCTAssertEqual(plan.map { $0.fire.hour }, [20, 20])
        XCTAssertEqual(plan.map { $0.clients.count }, [1, 1])
        XCTAssertEqual(Reminders.plan(d, now: at(20, 1), calendar: cal).map { $0.fire.day }, [13], "tonight already passed")
        d.settings.nightlyConfirm = false
        XCTAssertTrue(Reminders.plan(d, now: at(8), calendar: cal).isEmpty)
    }

    func testConflictsIgnoreCancelledAndNoShow() {
        var d = AppData()
        d.appointments = [booking(at(10), 60), booking(at(12), 60, .cancelled), booking(at(14), 60, .noShow)]
        XCTAssertEqual(Scheduling.conflicts(in: d, start: at(10, 30), minutes: 30).count, 1)
        XCTAssertTrue(Scheduling.conflicts(in: d, start: at(11), minutes: 60).isEmpty, "touching end is not a clash")
        XCTAssertTrue(Scheduling.conflicts(in: d, start: at(12), minutes: 60).isEmpty)
        XCTAssertTrue(Scheduling.conflicts(in: d, start: at(14), minutes: 60).isEmpty)
        XCTAssertTrue(Scheduling.conflicts(in: d, start: at(10), minutes: 60, ignoring: d.appointments[0].id).isEmpty)
    }

    func testGapsSkipBreakAndBookings() {
        var d = AppData()
        d.appointments = [booking(at(9), 90), booking(at(15), 60)]
        let gaps = Scheduling.gaps(on: day, data: d, minLength: 30, calendar: cal)
        XCTAssertEqual(gaps.map { $0.start }, [at(10, 30), at(13), at(16)])
        XCTAssertEqual(gaps.map { $0.end }, [at(12), at(15), at(18)])
    }

    func testGapsRespectNowAndClosedDay() {
        let d = AppData()
        let gaps = Scheduling.gaps(on: day, data: d, minLength: 30, now: at(16, 7), calendar: cal)
        XCTAssertEqual(gaps.first?.start, at(16, 15))
        let sunday = cal.date(byAdding: .day, value: 4, to: day)!
        XCTAssertTrue(Scheduling.gaps(on: sunday, data: d, calendar: cal).isEmpty)
    }

    func testStartTimesFitService() {
        var d = AppData()
        d.settings.breakStart = nil; d.settings.breakEnd = nil
        d.settings.week = (0..<7).map { _ in WorkDay(open: true, startMinute: 9 * 60, endMinute: 11 * 60) }
        d.appointments = [booking(at(9, 30), 30)]
        let t = Scheduling.startTimes(on: day, minutes: 45, data: d, calendar: cal)
        XCTAssertEqual(t, [at(10), at(10, 15)])
    }

    func testFreeLimits() {
        var d = AppData()
        d.appointments = (0..<30).map { i in booking(at(9).addingTimeInterval(TimeInterval(i * 3600)), 30) }
        XCTAssertFalse(Gate.canAddAppointment(d, on: day, pro: false, calendar: cal))
        XCTAssertTrue(Gate.canAddAppointment(d, on: day, pro: true, calendar: cal))
        let nextMonth = cal.date(byAdding: .month, value: 1, to: day)!
        XCTAssertTrue(Gate.canAddAppointment(d, on: nextMonth, pro: false, calendar: cal))
        d.clients = (0..<50).map { Client(name: "C\($0)") }
        XCTAssertFalse(Gate.canAddClient(d, pro: false))
        XCTAssertTrue(Gate.canUseImageStyle(0, pro: false))
        XCTAssertFalse(Gate.canUseImageStyle(3, pro: false))
    }

    func testMoneySummaryAndFiado() {
        var d = AppData()
        let c = UUID()
        var paid = booking(at(9), 60, .done, price: 70, client: c); paid.payment = .paid
        var owe = booking(at(11), 60, .done, price: 40, client: c); owe.payment = .fiado
        let open = booking(at(14), 60, .pending, price: 100, client: c)
        d.appointments = [paid, owe, open]
        d.expenses = [Expense(date: at(10), amount: 25, note: "esmalte")]
        let s = Money.summary(d, from: day, to: at(24))
        XCTAssertEqual(s.income, 70); XCTAssertEqual(s.owed, 40); XCTAssertEqual(s.expenses, 25); XCTAssertEqual(s.profit, 45); XCTAssertEqual(s.count, 2)
        XCTAssertEqual(Money.owed(by: c, in: d), 40)
    }

    @MainActor func testSettleAndStatusChanges() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let store = Store(url: url, initial: AppData())
        let c = store.save(Client(name: "Júlia"))
        var a = booking(at(9), 60, client: c.id); a.clientName = c.name
        store.save(a)
        store.markFiado(a.id)
        XCTAssertEqual(Money.owed(by: c.id, in: store.data), 50)
        store.settle(client: c.id, method: "Pix")
        XCTAssertEqual(Money.owed(by: c.id, in: store.data), 0)
        XCTAssertEqual(store.data.appointments[0].payment, .paid)
        store.setStatus(a.id, .cancelled)
        XCTAssertEqual(store.data.appointments[0].payment, .open)
    }

    func testTableCodeRoundTripSurvivesWhatsAppNoise() {
        let services = [Service(name: "Pé e mão", price: 70, minutes: 90), Service(name: "Banho de gel", price: 120, minutes: 120)]
        let code = Codes.tableCode(services, header: "Agenda Offline · Tabela")
        let pasted = "[09/12 14:03] Bia: " + code + "\nbeijos 💕"
        let back = Codes.decodeTable(pasted)
        XCTAssertEqual(back?.map(\.name), ["Pé e mão", "Banho de gel"])
        XCTAssertEqual(back?.map(\.minutes), [90, 120])
        XCTAssertNil(Codes.decodeTable("Agenda Offline · Tabela\nnothing here"))
        XCTAssertNil(Codes.decodeTable("AGT1:!!!"))
    }

    @MainActor func testImportTableSkipsDuplicates() {
        let store = Store(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), initial: AppData())
        store.save(Service(name: "pé e mão", price: 60, minutes: 80))
        let code = Codes.tableCode([Service(name: "Pé e mão", price: 70, minutes: 90), Service(name: "Spa dos pés", price: 50, minutes: 40)], header: "x")
        XCTAssertEqual(store.importTable(code), 1)
        XCTAssertEqual(store.data.services.count, 2)
    }

    @MainActor func testBookingRequestBecomesPendingBooking() {
        let store = Store(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), initial: AppData())
        let r = Codes.Request(n: "Carla Mendes", s: [0], t: Int(at(14).timeIntervalSince1970 / 60), sv: ["Mão"], m: 45, p: 35)
        let text = "Oi! Quero esse horário 👉 " + Codes.requestText(r)
        guard let parsed = Codes.decodeRequest(text) else { return XCTFail("not parsed") }
        let a = store.accept(parsed)
        XCTAssertEqual(a.start, at(14)); XCTAssertEqual(a.status, .pending)
        XCTAssertEqual(store.data.clients.map(\.name), ["Carla Mendes"])
        _ = store.accept(parsed)
        XCTAssertEqual(store.data.clients.count, 1, "same client reused")
        let bad = Codes.Request(n: " ", s: [], t: 0, sv: [], m: 0, p: 0)
        XCTAssertNil(Codes.decodeRequest(Codes.requestText(bad)))
    }

    func testBookingLinkCarriesSlots() {
        var d = AppData()
        d.services = [Service(name: "Mão", price: 35, minutes: 45)]
        let link = Codes.bookingLink(data: d, days: 1, now: at(8), calendar: cal)
        XCTAssertTrue(link.hasPrefix(Codes.site + "b.html#"))
        let payload = Codes.unpack(String(link.split(separator: "#")[1]), as: Codes.LinkPayload.self)
        XCTAssertEqual(payload?.s.first?.n, "Mão")
        XCTAssertEqual(payload?.t.first, Int(at(9).timeIntervalSince1970 / 60))
    }

    func testTemplatesFillAllLanguagesPlaceholders() {
        let v: [Templates.Field: String] = [.name: "Ana", .time: "14:00", .service: "Mão", .price: "R$ 35", .day: "qua 9"]
        XCTAssertEqual(Templates.fill("Oi {nome}, {dia} às {hora}: {serviço} {valor}", values: v), "Oi Ana, qua 9 às 14:00: Mão R$ 35")
        XCTAssertEqual(Templates.fill("Hola {nombre} {día} {hora} {servicio} {precio}", values: v), "Hola Ana qua 9 14:00 Mão R$ 35")
        XCTAssertEqual(Templates.fill("Hi {name} {missing}", values: v), "Hi Ana {missing}")
    }

    func testWhatsappCountryCodeFollowsRegion() {
        XCTAssertEqual(Templates.whatsappURL(phone: "(11) 98765-4321", text: "Oi", region: "BR")?.absoluteString, "https://wa.me/5511987654321?text=Oi")
        XCTAssertEqual(Templates.whatsappURL(phone: "+34 612 345 678", text: "Hola", region: "BR")?.absoluteString, "https://wa.me/34612345678?text=Hola")
        XCTAssertTrue(Templates.whatsappURL(phone: "", text: "a & b", region: "BR")!.absoluteString.hasPrefix("https://wa.me/?text=a%20%26%20b"))
        XCTAssertEqual(Phone.normalized("5512345678", region: "MX"), "525512345678")
        XCTAssertEqual(Phone.normalized("612 345 678", region: "ES"), "34612345678")
        XCTAssertEqual(Phone.normalized("(415) 555-0100", region: "US"), "14155550100")
        XCTAssertEqual(Phone.normalized("5511987654321", region: "BR"), "5511987654321", "already has 55")
        XCTAssertEqual(Phone.normalized("0034 612 345 678", region: "MX"), "34612345678")
        XCTAssertEqual(Phone.normalized("612345678", region: "FR"), "612345678", "unknown region: as typed")
        XCTAssertNil(Phone.normalized("  ", region: "BR"))
    }

    func testBookingLinkCarriesOwnerWhatsapp() {
        var d = AppData()
        d.services = [Service(name: "Mão", price: 35, minutes: 45)]
        d.settings.whatsapp = "11 98765-4321"
        let link = Codes.bookingLink(data: d, days: 1, now: at(8), calendar: cal)
        let payload = Codes.unpack(String(link.split(separator: "#")[1]), as: Codes.LinkPayload.self)
        let expected = Phone.normalized("11 98765-4321")
        XCTAssertEqual(payload?.w, expected)
        XCTAssertEqual(Phone.normalized("11 98765-4321", region: "BR"), "5511987654321")
    }

    func testBookingLinkKeepsWholeDaysUnderLimit() {
        var d = AppData()
        d.services = [Service(name: "Mão", price: 35, minutes: 15)]
        d.settings.breakStart = nil; d.settings.breakEnd = nil
        d.settings.week = (0..<7).map { _ in WorkDay(open: true, startMinute: 8 * 60, endMinute: 18 * 60) }
        let link = Codes.bookingLink(data: d, days: 7, now: at(0), calendar: cal)
        let t = Codes.unpack(String(link.split(separator: "#")[1]), as: Codes.LinkPayload.self)!.t
        XCTAssertLessThanOrEqual(t.count, Codes.maxLinkTimes)
        XCTAssertEqual(t.count % 40, 0, "no day cut in half")
        XCTAssertEqual(t.count, 240)
    }

    @MainActor func testCSVRoundTripAndLimit() {
        let store = Store(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), initial: AppData())
        let added = store.importClientsCSV("nome,telefone,aniversario\n\"Souza, Ana\",11 98888-0000,1990-05-04\nJúlia;11 97777-0000\n", pro: false)
        XCTAssertEqual(added, 2)
        XCTAssertEqual(store.data.clients.first?.name, "Souza, Ana")
        XCTAssertNotNil(store.data.clients.first?.birthday)
        XCTAssertTrue(store.clientsCSV().contains("\"Souza, Ana\""))
        XCTAssertEqual(store.importClientsCSV("Júlia,1\n", pro: false), 0, "duplicate skipped")
    }

    @MainActor func testBackupRestore() {
        let store = Store(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), initial: Seed.make())
        let raw = store.backupData()
        let other = Store(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), initial: AppData())
        XCTAssertTrue(other.restore(from: raw))
        XCTAssertEqual(other.data.appointments.count, store.data.appointments.count)
        XCTAssertFalse(other.restore(from: Data("nope".utf8)))
        XCTAssertEqual(other.data.appointments.count, store.data.appointments.count, "bad backup must not touch current data")
    }

    func testComebackAndMilestones() {
        let d = Seed.make()
        XCTAssertEqual(Money.comeback(d).map(\.name), ["Mariana Prado"])
        var m = AppData()
        m.appointments = (0..<100).map { i in booking(at(9).addingTimeInterval(TimeInterval(-i * 86400)), 30, .done) }
        XCTAssertEqual(Milestones.pending(m), 100)
        m.milestonesShown = [100]
        XCTAssertNil(Milestones.pending(m))
    }

    func testPresetsEveryIndustryAndSeedConsistency() {
        for i in Industry.allCases { XCTAssertFalse(Presets.services(for: i).isEmpty, i.rawValue) }
        let d = Seed.make()
        XCTAssertTrue(d.appointments.allSatisfy { $0.clientID != nil })
        XCTAssertLessThanOrEqual(d.clients.count, AppData.freeClients)
    }
}
