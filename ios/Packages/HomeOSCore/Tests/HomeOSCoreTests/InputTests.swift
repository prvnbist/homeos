import Testing
@testable import HomeOSCore

/// Typed input and the setup form's schedules.
@Suite struct DecimalInputTests {
    @Test func parsesQuantitiesInTheSmallestUnit() {
        #expect(DecimalInput.parse("1.5", scale: 1000) == 1500)
        #expect(DecimalInput.parse("2", scale: 1000) == 2000)
        #expect(DecimalInput.parse(".25", scale: 1000) == 250)
        #expect(DecimalInput.parse("0.125", scale: 1000) == 125)
        #expect(DecimalInput.parse(" 12 ", scale: 1) == 12)
        #expect(DecimalInput.parse("0", scale: 1) == 0)
    }

    @Test func refusesWhatCannotBeStored() {
        #expect(DecimalInput.parse("1.2345", scale: 1000) == nil)
        #expect(DecimalInput.parse("1.5", scale: 1) == nil)
        #expect(DecimalInput.parse("-1", scale: 1) == nil)
        #expect(DecimalInput.parse("", scale: 100) == nil)
        #expect(DecimalInput.parse(".", scale: 100) == nil)
        #expect(DecimalInput.parse("1.2.3", scale: 100) == nil)
        #expect(DecimalInput.parse("1e3", scale: 100) == nil)
        #expect(DecimalInput.parse("12", scale: 7) == nil)
        #expect(DecimalInput.parse("9999999999999999", scale: 100) == nil)
    }

    @Test func parsesRupees() {
        #expect(DecimalInput.paise("68.50") == 6850)
        #expect(DecimalInput.paise("68.5") == 6850)
        #expect(DecimalInput.paise("₹4,500") == 450000)
        #expect(DecimalInput.paise("0.05") == 5)
        #expect(DecimalInput.paise("1.005") == nil)
    }

    @Test func formatsWithOnlyTheDecimalsNeeded() {
        #expect(DecimalInput.format(1500, scale: 1000) == "1.5")
        #expect(DecimalInput.format(2000, scale: 1000) == "2")
        #expect(DecimalInput.format(125, scale: 1000) == "0.125")
        #expect(DecimalInput.format(12, scale: 1) == "12")
        #expect(DecimalInput.rupees(6850) == "68.50")
        #expect(DecimalInput.rupees(450000) == "4500")
        #expect(DecimalInput.rupees(5) == "0.05")
    }

    @Test func formatAndParseRoundTrip() {
        for value: Int64 in [0, 1, 10, 999, 1000, 1500, 123_456] {
            #expect(DecimalInput.parse(DecimalInput.format(value, scale: 1000), scale: 1000) == value)
            #expect(DecimalInput.paise(DecimalInput.rupees(value)) == value)
        }
    }
}

@Suite struct ScheduleTemplateTests {
    private let start = LocalDate("2026-12-07")!

    @Test func buildsRulesThatParse() throws {
        let cases: [(ScheduleTemplate, String)] = [
            (.daily, "DTSTART:20261207\nRRULE:FREQ=DAILY"),
            (.weekdays(ScheduleTemplate.mondayToSaturday), "DTSTART:20261207\nRRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR,SA"),
            (.monthly, "DTSTART:20261207\nRRULE:FREQ=MONTHLY"),
            (.everyMonths(3), "DTSTART:20261207\nRRULE:FREQ=MONTHLY;INTERVAL=3"),
            (.yearly, "DTSTART:20261207\nRRULE:FREQ=YEARLY"),
        ]
        for (template, text) in cases {
            #expect(template.rruleText(start: start) == text)
            #expect(RRule.isValid(text))
            #expect(ScheduleTemplate(rrule: text) == template)
        }
        #expect(ScheduleTemplate.none.rruleText(start: start) == nil)
        #expect(ScheduleTemplate.weekdays([]).rruleText(start: start) == nil)
    }

    @Test func mondayToSaturdaySkipsSunday() throws {
        let text = try #require(ScheduleTemplate.weekdays(ScheduleTemplate.mondayToSaturday).rruleText(start: start))
        let rule = try RRule(parsing: text)
        #expect(rule.occurs(on: LocalDate("2026-12-12")!)) // Saturday
        #expect(!rule.occurs(on: LocalDate("2026-12-13")!)) // Sunday
    }

    @Test func readsOtherFormsOfTheSameRule() {
        #expect(ScheduleTemplate(rrule: "DTSTART:20261207\nRRULE:FREQ=DAILY;BYDAY=MO,FR") == .weekdays([.monday, .friday]))
        #expect(ScheduleTemplate(rrule: "DTSTART:20261207\nRRULE:FREQ=WEEKLY") == .weekdays([.monday]))
        let custom = "DTSTART:20261207\nRRULE:FREQ=MONTHLY;BYMONTHDAY=-1"
        #expect(ScheduleTemplate(rrule: custom) == .custom(custom))
        #expect(ScheduleTemplate.custom(custom).rruleText(start: start) == custom)
    }

    @Test func summaries() {
        #expect(ScheduleTemplate.weekdays(ScheduleTemplate.mondayToSaturday).summary == "Mon–Sat")
        #expect(ScheduleTemplate.weekdays([.monday, .thursday]).summary == "Mon, Thu")
        #expect(ScheduleTemplate.everyMonths(3).summary == "Quarterly")
    }
}
