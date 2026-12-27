import Foundation
import XCTest
@testable import DayFlow

final class AIParsingTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private let definitions = TagCatalog.all(custom: [])

    // MARK: - Groq request helpers

    func testGroqMultipartBodyContainsModelJsonFormatAndRawAudio() {
        let audio = Data([0x00, 0x01, 0x02, 0xFF, 0x10, 0x20])
        let body = GroqClient.makeMultipartBody(
            audioData: audio,
            filename: "voice-note.m4a",
            boundary: "BOUNDARY-X"
        )
        let text = String(decoding: body, as: UTF8.self)
        let crlf = "\r\n"

        XCTAssertTrue(text.contains("--BOUNDARY-X\(crlf)"))
        XCTAssertTrue(text.contains("Content-Disposition: form-data; name=\"model\"\(crlf)\(crlf)whisper-large-v3\(crlf)"))
        XCTAssertTrue(text.contains("Content-Disposition: form-data; name=\"response_format\"\(crlf)\(crlf)json\(crlf)"))
        XCTAssertTrue(text.contains("Content-Disposition: form-data; name=\"file\"; filename=\"voice-note.m4a\"\(crlf)Content-Type: audio/mp4\(crlf)\(crlf)"))
        XCTAssertTrue(text.hasSuffix("--BOUNDARY-X--\(crlf)"))
        XCTAssertNotNil(body.range(of: audio), "The raw m4a bytes must be embedded verbatim")
        XCTAssertFalse(text.contains("gsk_"))
    }

    func testGroqFilenameSanitizingAndResponseParsing() {
        XCTAssertEqual(
            GroqClient.multipartFilename(for: URL(fileURLWithPath: "/tmp/dictation.M4A")),
            "dictation.M4A"
        )
        XCTAssertEqual(
            GroqClient.multipartFilename(for: URL(fileURLWithPath: "/tmp/voice-1.wav")),
            "voice-1.wav.m4a"
        )
        XCTAssertEqual(
            GroqClient.multipartFilename(for: URL(fileURLWithPath: "/tmp/a\"b\n.m4a")),
            "ab.m4a"
        )

        XCTAssertEqual(
            try GroqClient.parseTranscriptionResponse(Data("{\"text\":\"  明天开会  \"}".utf8)),
            "明天开会"
        )
        XCTAssertThrowsError(try GroqClient.parseTranscriptionResponse(Data("{\"text\":\"   \"}".utf8))) { error in
            XCTAssertEqual(error as? GroqClientError, .emptyTranscript)
        }
        XCTAssertThrowsError(try GroqClient.parseTranscriptionResponse(Data("not-json".utf8))) { error in
            XCTAssertEqual(error as? GroqClientError, .decodingFailed)
        }
    }

    func testGroqHTTPMessagesAndSecretScrubbing() {
        let response = Data("{\"error\":{\"message\":\"Invalid API Key\"}}".utf8)
        let message = GroqClient.readableMessage(forStatusCode: 401, responseData: response)
        XCTAssertTrue(message.contains("Groq API Key 无效"))
        XCTAssertTrue(message.contains("Invalid API Key"))
        XCTAssertTrue(GroqClient.readableMessage(forStatusCode: 429, responseData: Data()).contains("额度"))
        XCTAssertTrue(GroqClient.readableMessage(forStatusCode: 503, responseData: Data()).contains("暂时不可用"))
        XCTAssertEqual(
            GroqClient.sanitize("failed with key gsk_verySecret", removingSecret: "gsk_verySecret"),
            "failed with key ***"
        )
        XCTAssertEqual(GroqClient.sanitize("no secret", removingSecret: "abc"), "no secret")
    }

    // MARK: - DeepSeek prompts and envelopes

    func testDeepSeekRequestBodyUsesOfficialModelAndJSONResponseFormat() throws {
        let body = try DeepSeekClient.makeChatRequestBody(
            systemPrompt: "system",
            userPrompt: "user"
        )
        let object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(object["model"] as? String, "deepseek-chat")
        XCTAssertEqual(object["stream"] as? Bool, false)
        let responseFormat = object["response_format"] as? [String: Any]
        XCTAssertEqual(responseFormat?["type"] as? String, "json_object")
        let messages = object["messages"] as? [[String: Any]]
        XCTAssertEqual(messages?.count, 2)
        XCTAssertEqual(messages?.first?["role"] as? String, "system")

        let system = DeepSeekClient.buildSystemPrompt(
            tagNames: ["工作", "学习"],
            defaultReminderLeadMinutes: 5
        )
        XCTAssertTrue(system.contains("json"))
        XCTAssertTrue(system.contains("recurrenceIntervalDays"))
        XCTAssertTrue(system.contains("工作"))
        XCTAssertTrue(system.contains("deepseek") == false, "The prompt is model-agnostic")
    }

    func testDeepSeekMessageEnvelopeExtraction() throws {
        let envelope = """
        {"choices":[{"message":{"role":"assistant","content":"{\\"tasks\\":[]}"}}]}
        """
        XCTAssertEqual(
            try DeepSeekClient.extractMessageContent(from: Data(envelope.utf8)),
            "{\"tasks\":[]}"
        )
        XCTAssertThrowsError(try DeepSeekClient.extractMessageContent(from: Data("{}".utf8))) { error in
            XCTAssertEqual(error as? DeepSeekClientError, .unreadableModelOutput)
        }

        let envelope2 = """
        {"choices":[{"message":{"content":"hello"}}]}
        """
        XCTAssertEqual(try DeepSeekClient.extractMessageContent(from: Data(envelope2.utf8)), "hello")
    }

    // MARK: - DeepSeek JSON extraction and drafts

    func testExtractJSONHandlesFencesProseAndBracesInsideStrings() {
        let fenced = "好的：\n```json\n{\"tasks\":[{\"title\":\"写周报\"}]}\n```\n完成"
        XCTAssertEqual(
            DeepSeekClient.extractJSON(from: fenced),
            "{\"tasks\":[{\"title\":\"写周报\"}]}"
        )
        let prose = "结果 {\"tasks\":[{\"title\":\"含 } 和 \\\"引号\\\"\"}]} 请确认"
        let extracted = DeepSeekClient.extractJSON(from: prose)
        XCTAssertEqual(extracted, "{\"tasks\":[{\"title\":\"含 } 和 \\\"引号\\\"\"}]}")
        XCTAssertNil(DeepSeekClient.extractJSON(from: "这里没有 JSON"))
        XCTAssertNil(DeepSeekClient.extractJSON(from: ""))
    }

    func testDeepSeekParseFencedTaskClampsAndMapsTags() throws {
        let calendar = makeCalendar()
        let reference = day(2026, 12, 24, calendar: calendar)
        let workID = TagCatalog.builtIns.first { $0.name == "工作" }!.id
        let content = """
        下面是结果：
        ```json
        {"tasks":[{
          "kind":"scheduled",
          "title":"  写周报  ",
          "details":"  汇总本周进展  ",
          "date":"2026-12-25",
          "startHour":15,
          "endHour":15,
          "priority":9,
          "tags":["工作","不存在的标签"],
          "recurrenceIntervalDays":7,
          "recurrenceEndDate":null,
          "reminderEnabled":true,
          "reminderLeadMinutes":-10
        }]}
        ```
        """
        let drafts = try DeepSeekClient.parseDrafts(
            fromContent: content,
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 5,
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 1)
        let draft = drafts[0]
        XCTAssertEqual(draft.kind, .scheduled)
        XCTAssertEqual(draft.title, "写周报")
        XCTAssertEqual(draft.details, "汇总本周进展")
        XCTAssertEqual(draft.date, day(2026, 12, 25, calendar: calendar))
        XCTAssertEqual(draft.startHour, 15)
        XCTAssertEqual(draft.endHour, 16)
        XCTAssertEqual(draft.priority, 5)
        XCTAssertEqual(draft.tagIDs, [workID])
        XCTAssertTrue(draft.isRecurring)
        XCTAssertEqual(draft.recurrenceIntervalDays, 7)
        XCTAssertEqual(draft.recurrenceEndDate, calendar.date(byAdding: .day, value: 30, to: day(2026, 12, 25, calendar: calendar)).map { calendar.startOfDay(for: $0) })
        XCTAssertEqual(draft.reminderLeadMinutes, 0)
        XCTAssertTrue(draft.reminderEnabled)
        XCTAssertTrue(draft.isValid)
    }

    func testDeepSeekParseDefaultsReferenceDateHoursPriorityAndReminder() throws {
        let calendar = makeCalendar()
        let reference = day(2026, 12, 24, calendar: calendar)
        let content = """
        {"tasks":[
          {"title":"晨会","startHour":9},
          {"title":"随口一提","recurrenceIntervalDays":3}
        ]}
        """
        let drafts = try DeepSeekClient.parseDrafts(
            fromContent: content,
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 12,
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 2)
        let first = drafts[0]
        XCTAssertEqual(first.date, reference)
        XCTAssertEqual(first.startHour, 9)
        XCTAssertEqual(first.endHour, 10)
        XCTAssertEqual(first.priority, 3)
        XCTAssertTrue(first.tagIDs.isEmpty)
        XCTAssertEqual(first.reminderEnabled, true)
        XCTAssertEqual(first.reminderLeadMinutes, 12)
        XCTAssertFalse(first.isRecurring)
        XCTAssertNil(first.recurrenceEndDate)

        let second = drafts[1]
        XCTAssertTrue(second.isRecurring)
        XCTAssertEqual(second.recurrenceIntervalDays, 1, "Nearest allowed interval for 3 is daily")
        XCTAssertEqual(second.recurrenceEndDate, calendar.day(after: reference, by: 30))
    }

    func testDeepSeekParsePermanentTimelessRemovesRecurrenceAndReminder() throws {
        let calendar = makeCalendar()
        let reference = day(2026, 12, 24, calendar: calendar)
        let content = """
        {"tasks":[{
          "kind":"permanent",
          "title":"每天喝水",
          "hasTime":false,
          "recurrenceIntervalDays":1,
          "recurrenceEndDate":"2027-01-24",
          "reminderEnabled":true,
          "reminderLeadMinutes":30,
          "priority":2
        }]}
        """
        let drafts = try DeepSeekClient.parseDrafts(
            fromContent: content,
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 5,
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 1)
        let draft = drafts[0]
        XCTAssertEqual(draft.kind, .permanent)
        XCTAssertFalse(draft.hasTime)
        XCTAssertFalse(draft.isRecurring)
        XCTAssertNil(draft.recurrenceEndDate)
        XCTAssertFalse(draft.reminderEnabled)
        XCTAssertEqual(draft.priority, 2)
    }

    func testDeepSeekParsePermanentWithTimeKeepsTimedReminder() throws {
        let calendar = makeCalendar()
        let reference = day(2026, 12, 24, calendar: calendar)
        let content = """
        {"tasks":[{
          "kind":"permanent",
          "title":"晨跑",
          "hasTime":true,
          "startHour":6,
          "endHour":7,
          "reminderEnabled":true,
          "reminderLeadMinutes":15
        }]}
        """
        let drafts = try DeepSeekClient.parseDrafts(
            fromContent: content,
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 5,
            calendar: calendar
        )
        let draft = try XCTUnwrap(drafts.first)
        XCTAssertTrue(draft.hasTime)
        XCTAssertEqual(draft.startHour, 6)
        XCTAssertEqual(draft.endHour, 7)
        XCTAssertTrue(draft.reminderEnabled)
        XCTAssertEqual(draft.reminderLeadMinutes, 15)
    }

    func testDeepSeekParseDropsEmptyTitlesAndAcceptsArrayOrSingleObject() throws {
        let calendar = makeCalendar()
        let reference = day(2026, 12, 31, calendar: calendar)
        let arrayContent = """
        [
          {"title":"   "},
          {"title":"有效任务","priority":4},
          {"details":"no title"}
        ]
        """
        let arrayDrafts = try DeepSeekClient.parseDrafts(
            fromContent: arrayContent,
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 5,
            calendar: calendar
        )
        XCTAssertEqual(arrayDrafts.map(\.title), ["有效任务"])
        XCTAssertEqual(arrayDrafts.first?.priority, 4)

        let single = "{\"title\":\"单项任务\",\"date\":\"2027-01-02\"}"
        let singleDrafts = try DeepSeekClient.parseDrafts(
            fromContent: single,
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 5,
            calendar: calendar
        )
        XCTAssertEqual(singleDrafts.map(\.title), ["单项任务"])
        XCTAssertEqual(singleDrafts.first?.date, calendar.dayStart(for: day(2027, 1, 2, calendar: calendar)))

        let empty = try DeepSeekClient.parseDrafts(
            fromContent: "{}",
            referenceDate: reference,
            tagDefinitions: definitions,
            defaultReminderLeadMinutes: 5,
            calendar: calendar
        )
        XCTAssertTrue(empty.isEmpty)
    }

    func testDeepSeekParseThrowsOnUnstructuredOutput() {
        let calendar = makeCalendar()
        XCTAssertThrowsError(
            try DeepSeekClient.parseDrafts(
                fromContent: "抱歉，我不明白。",
                referenceDate: day(2026, 12, 24, calendar: calendar),
                tagDefinitions: definitions,
                defaultReminderLeadMinutes: 5,
                calendar: calendar
            )
        ) { error in
            XCTAssertEqual(error as? DeepSeekClientError, .unreadableModelOutput)
        }
    }

    func testDeepSeekTreatsPastRecurrenceEndAsDefaultAndMaps402Message() throws {
        let calendar = makeCalendar()
        let reference = day(2026, 12, 24, calendar: calendar)
        let content = """
        {"title":"练字","recurrenceIntervalDays":15,"recurrenceEndDate":"2026-12-01"}
        """
        let draft = try XCTUnwrap(
            try DeepSeekClient.parseDrafts(
                fromContent: content,
                referenceDate: reference,
                tagDefinitions: definitions,
                defaultReminderLeadMinutes: 5,
                calendar: calendar
            ).first
        )
        XCTAssertEqual(draft.recurrenceIntervalDays, 15)
        XCTAssertEqual(draft.recurrenceEndDate, calendar.day(after: reference, by: 30))

        let message = DeepSeekClient.readableMessage(forStatusCode: 402, responseData: Data())
        XCTAssertTrue(message.contains("余额不足"))
        XCTAssertEqual(
            DeepSeekClient.sanitize("echo sk-deep-secret", removingSecret: "sk-deep-secret"),
            "echo ***"
        )
    }
}
