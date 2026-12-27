import Foundation

/// Errors surfaced while turning a recording into text. Every description is a
/// ready-to-show Chinese message and never contains the API key or raw audio.
enum GroqClientError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case unreadableAudioFile
    case emptyTranscript
    case network(String)
    case server(statusCode: Int, message: String)
    case invalidResponse
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "尚未配置 Groq API Key，请先到设置中填写。"
        case .unreadableAudioFile:
            return "录音文件不可用或已过期，请重新录音。"
        case .emptyTranscript:
            return "没有识别到语音内容，请靠近麦克风再说一次。"
        case .network(let message):
            return message
        case .server(_, let message):
            return message
        case .invalidResponse:
            return "Groq 返回了无法识别的响应，请稍后重试。"
        case .decodingFailed:
            return "Groq 返回的内容无法解析，请稍后重试。"
        }
    }
}

/// Groq Whisper transcription client. The only network call is the official
/// `POST https://api.groq.com/openai/v1/audio/transcriptions` endpoint with
/// `model=whisper-large-v3` and `response_format=json`.
///
/// The API key is always supplied by the caller (read from KeychainStore); it
/// is never hard-coded, logged, or included in an error message. Request
/// building and response parsing are pure static helpers so they can be unit
/// tested without hitting the network.
enum GroqClient {
    static let requestTimeout: TimeInterval = 90

    /// Dedicated ephemeral session so the 90 s timeout and no-cache policy are
    /// not at the mercy of `URLSession.shared`'s defaults or disk cache.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 90
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private struct TranscriptionResponse: Decodable {
        let text: String?
    }

    // MARK: - Network

    /// Uploads the m4a recording to Groq Whisper and returns the trimmed text.
    /// - Parameters:
    ///   - audioFileURL: Local `.m4a` file produced by `AudioRecorder`.
    ///   - apiKey: Groq API key read from Keychain; must not be empty.
    static func transcribe(audioFileURL: URL, apiKey: String) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GroqClientError.missingAPIKey }

        let audioData: Data
        do {
            audioData = try Data(contentsOf: audioFileURL)
        } catch {
            throw GroqClientError.unreadableAudioFile
        }
        guard !audioData.isEmpty else { throw GroqClientError.unreadableAudioFile }

        guard let url = URL(string: SettingsKeys.groqEndpoint) else {
            throw GroqClientError.invalidResponse
        }
        let boundary = makeBoundary()
        let filename = multipartFilename(for: audioFileURL)
        let body = makeMultipartBody(
            audioData: audioData,
            filename: filename,
            boundary: boundary
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.httpBody = body
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw GroqClientError.invalidResponse
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                let mapped = readableMessage(forStatusCode: httpResponse.statusCode, responseData: data)
                throw GroqClientError.server(
                    statusCode: httpResponse.statusCode,
                    message: sanitize(mapped, removingSecret: key)
                )
            }
            return try parseTranscriptionResponse(data)
        } catch let error as GroqClientError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw GroqClientError.network(readableNetworkMessage(for: error))
        } catch {
            throw GroqClientError.network("语音转写失败，请检查网络后重试。")
        }
    }

    // MARK: - Pure request helpers

    /// A fresh, collision-resistant multipart boundary.
    static func makeBoundary() -> String {
        "DayFlowBoundary-\(UUID().uuidString)"
    }

    /// Builds a safe `filename` value for the multipart `file` part from the
    /// temporary recording URL. Always ends with `.m4a`.
    static func multipartFilename(for audioFileURL: URL) -> String {
        let raw = audioFileURL.lastPathComponent
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let base = raw.isEmpty ? "recording.m4a" : raw
        return base.lowercased().hasSuffix(".m4a") ? base : "\(base).m4a"
    }

    /// Builds the complete `multipart/form-data` body for Groq's transcription
    /// endpoint: `model`, `response_format`, and the binary `file` part with
    /// `Content-Type: audio/mp4`.
    ///
    /// Pure and deterministic for a given `boundary` — no UUID, clock, or
    /// network access — so unit tests can assert the exact wire bytes.
    ///
    /// - Parameters:
    ///   - audioData: Raw m4a bytes.
    ///   - filename: Value for the `filename=` parameter; should end in `.m4a`.
    ///   - boundary: Multipart boundary used for every delimiter line.
    ///   - model: Groq model id; defaults to `SettingsKeys.groqModel`.
    ///   - responseFormat: `json` (the only format this client parses).
    static func makeMultipartBody(
        audioData: Data,
        filename: String,
        boundary: String,
        model: String = SettingsKeys.groqModel,
        responseFormat: String = "json"
    ) -> Data {
        var body = Data()
        let crlf = "\r\n"

        appendText("--\(boundary)\(crlf)", to: &body)
        appendText("Content-Disposition: form-data; name=\"model\"\(crlf)\(crlf)", to: &body)
        appendText("\(model)\(crlf)", to: &body)

        appendText("--\(boundary)\(crlf)", to: &body)
        appendText("Content-Disposition: form-data; name=\"response_format\"\(crlf)\(crlf)", to: &body)
        appendText("\(responseFormat)\(crlf)", to: &body)

        appendText("--\(boundary)\(crlf)", to: &body)
        appendText("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\(crlf)", to: &body)
        appendText("Content-Type: audio/mp4\(crlf)\(crlf)", to: &body)
        body.append(audioData)
        appendText(crlf, to: &body)

        appendText("--\(boundary)--\(crlf)", to: &body)
        return body
    }

    private static func appendText(_ text: String, to data: inout Data) {
        if let encoded = text.data(using: .utf8) {
            data.append(encoded)
        }
    }

    // MARK: - Pure response helpers

    /// Parses `{"text": "..."}` and trims surrounding whitespace. Throws
    /// `.decodingFailed` for malformed JSON and `.emptyTranscript` for an empty
    /// or missing `text`.
    static func parseTranscriptionResponse(_ data: Data) throws -> String {
        let payload: TranscriptionResponse
        do {
            payload = try JSONDecoder().decode(TranscriptionResponse.self, from: data)
        } catch {
            throw GroqClientError.decodingFailed
        }
        let text = (payload.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw GroqClientError.emptyTranscript }
        return text
    }

    /// Extracts `error.message` (or a plain `message` / string `error`) from a
    /// Groq error response. Returns `""` when nothing usable is present.
    static func errorDetail(from data: Data) -> String {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any]
        else { return "" }

        var raw: String?
        if let errorDictionary = dictionary["error"] as? [String: Any] {
            raw = errorDictionary["message"] as? String
        } else if let message = dictionary["error"] as? String {
            raw = message
        } else if let message = dictionary["message"] as? String {
            raw = message
        }
        guard let raw else { return "" }

        let cleaned = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        return String(cleaned.prefix(160))
    }

    /// Maps Groq HTTP status codes to readable Chinese while preserving the
    /// server's `error.message` as a short parenthetical detail when available.
    static func readableMessage(forStatusCode statusCode: Int, responseData: Data) -> String {
        let detail = errorDetail(from: responseData)
        let base: String
        switch statusCode {
        case 400:
            base = "转写请求未被接受（400）。请重新录音后再试。"
        case 401:
            base = "Groq API Key 无效或已失效，请到设置中检查。"
        case 403:
            base = "当前 Groq API Key 没有使用语音转写的权限。"
        case 404:
            base = "Groq 转写服务暂时不可用，请稍后再试。"
        case 413:
            base = "录音文件过大，请缩短录音后重试。"
        case 429:
            base = "Groq 转写请求过于频繁或额度不足，请稍等片刻再试。"
        case 500...599:
            base = "Groq 转写服务暂时不可用，请稍后重试。"
        default:
            base = "语音转写失败（HTTP \(statusCode)），请稍后重试。"
        }
        if detail.isEmpty { return base }
        return "\(base)（服务返回：\(detail)）"
    }

    /// Maps transport failures to readable Chinese. Timeout gets a dedicated
    /// message because long recordings may legitimately hit the 90 s budget.
    static func readableNetworkMessage(for error: URLError) -> String {
        switch error.code {
        case .timedOut:
            return "语音转写超时了。请检查网络后重试；如果录音较长，可以重新录短一些。"
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return "网络连接不可用，请检查网络后重试。"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "无法连接到 Groq 转写服务，请检查网络后重试。"
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            return "安全连接失败，请检查网络或系统时间后重试。"
        case .cancelled:
            return "语音转写已取消。"
        default:
            return "网络请求失败，请检查网络后重试。"
        }
    }

    /// Defensive scrub so an error message can never echo the API key even if a
    /// proxy or server reflected it back.
    static func sanitize(_ message: String, removingSecret secret: String) -> String {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return message }
        return message.replacingOccurrences(of: trimmed, with: "***")
    }
}
