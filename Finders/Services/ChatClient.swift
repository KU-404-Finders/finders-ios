import Foundation
import Combine

/// Native STOMP 1.2 over WebSocket, matching /ws/chat on the existing Spring server.
@MainActor
final class ChatClient: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isConnected = false
    @Published private(set) var isLoading = false
    @Published private(set) var isSending = false
    @Published private(set) var hasOlderMessages = true
    @Published var errorMessage: String?
    private let api: APIClient
    private var roomID: Int64?
    private var localUserID: Int64?
    private var socket: URLSessionWebSocketTask?
    private var receiver: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var sendTimeout: Task<Void, Never>?
    private var connectionTimeout: Task<Void, Never>?
    private var sessionID = UUID()
    private var parser = STOMPParser()
    private var reconnectAttempt = 0
    private var activeToken = ""
    private var pendingSend: (content: String, afterID: Int64, continuation: CheckedContinuation<Void, Error>)?
    // Read tracking (Android ChatViewModel): the partner's last-read cursor marks my messages read,
    // my confirmed cursor stops repeated PATCH /read calls, and one request runs at a time.
    private var lastReadByUser: [Int64: Int64] = [:]
    private var confirmedReadMessageID: Int64 = 0
    private var markingMessageID: Int64?
    private var readTask: Task<Void, Never>?

    init(api: APIClient) { self.api = api }

    func connect(roomID: Int64) async {
        disconnect()
        self.roomID = roomID
        messages = []; hasOlderMessages = true; errorMessage = nil; isLoading = true
        let current = sessionID
        do {
            async let history = api.messages(roomId: roomID)
            let user = try await api.me()
            guard current == sessionID else { return }
            localUserID = user.id
            let initial = try await history
            guard current == sessionID else { return }
            merge(initial)
            hasOlderMessages = initial.count == 50
            try await openSocket(generation: current)
        } catch is CancellationError {}
          catch { if current == sessionID { errorMessage = error.localizedDescription } }
        if current == sessionID { isLoading = false }
    }

    func loadOlder() async {
        guard let roomID, !isLoading, hasOlderMessages, let beforeID = messages.first?.id else { return }
        let current = sessionID
        isLoading = true
        defer { if current == sessionID { isLoading = false } }
        do {
            let older = try await api.messages(roomId: roomID, beforeID: beforeID)
            guard current == sessionID else { return }
            merge(older); hasOlderMessages = older.count == 50
        } catch is CancellationError {}
          catch { if current == sessionID { errorMessage = error.localizedDescription } }
    }

    /// Success means the server broadcast the persisted message back. Unacknowledged sends are never replayed.
    func send(_ content: String) async throws {
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, content.count <= 2000 else { throw APIError.validation("메시지 전송 요청에 실패했습니다.") }
        guard let roomID, let socket, isConnected else { throw APIError.connection("채팅 서버 연결을 확인해주세요.") }
        guard !isSending else { throw APIError.validation("메시지 전송 요청에 실패했습니다.") }
        let body = try JSONEncoder().encode(["content": content])
        let frame = STOMPFrame.encode(command: "SEND", headers: [
            "destination": "/app/chat/rooms/\(roomID)/messages", "content-type": "application/json"], body: body)
        let current = sessionID
        isSending = true
        defer { if current == sessionID { isSending = false } }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingSend = (content, messages.last?.id ?? 0, continuation)
            sendTimeout = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 12_000_000_000) } catch { return }
                guard let self, self.sessionID == current else { return }
                self.finishSend(.failure(APIError.connection("메시지 전송 요청에 실패했습니다.")))
            }
            Task { [weak self] in
                do { try await socket.send(.string(frame)) }
                catch {
                    guard let self, self.sessionID == current else { return }
                    self.finishSend(.failure(APIError.connection("메시지 전송 요청에 실패했습니다.")))
                }
            }
        }
    }

    func disconnect() {
        sessionID = UUID()
        receiver?.cancel(); receiver = nil
        heartbeat?.cancel(); heartbeat = nil
        reconnectTask?.cancel(); reconnectTask = nil
        connectionTimeout?.cancel(); connectionTimeout = nil
        socket?.cancel(with: .normalClosure, reason: nil); socket = nil
        finishSend(.failure(CancellationError()))
        readTask?.cancel(); readTask = nil; markingMessageID = nil
        lastReadByUser = [:]; confirmedReadMessageID = 0
        roomID = nil; localUserID = nil; activeToken = ""
        parser = STOMPParser(); isConnected = false; isLoading = false; isSending = false; reconnectAttempt = 0
    }

    private func openSocket(generation: UUID) async throws {
        let token = try await api.freshAccessToken()
        guard generation == sessionID else { throw CancellationError() }
        guard var url = URLComponents(string: api.baseURLString + "/ws/chat") else { throw APIError.invalidURL }
        url.scheme = url.scheme == "https" ? "wss" : "ws"
        guard let address = url.url else { throw APIError.invalidURL }
        let socket = URLSession.shared.webSocketTask(with: address)
        self.socket = socket; activeToken = token; parser = STOMPParser()
        socket.maximumMessageSize = 512 * 1024
        socket.resume()
        receiver = Task { [weak self, weak socket] in
            guard let socket else { return }
            do {
                while !Task.isCancelled {
                    let message = try await socket.receive()
                    guard let self, self.sessionID == generation, self.socket === socket else { return }
                    let bytes: Data
                    switch message {
                    case .data(let data): bytes = data
                    case .string(let text): bytes = Data(text.utf8)
                    @unknown default: continue
                    }
                    for frame in try self.parser.append(bytes) { try await self.handle(frame, generation: generation) }
                }
            } catch {
                guard let self, self.sessionID == generation, self.socket === socket, !Task.isCancelled else { return }
                self.connectionLost(generation: generation)
            }
        }
        try await socket.send(.string(STOMPFrame.encode(command: "CONNECT", headers: [
            "accept-version": "1.2", "host": url.host ?? "localhost", "Authorization": "Bearer \(token)", "heart-beat": "0,0"])))
        connectionTimeout?.cancel()
        connectionTimeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 12_000_000_000) } catch { return }
            guard let self, self.sessionID == generation, !self.isConnected else { return }
            self.connectionLost(generation: generation)
        }
    }

    private func handle(_ frame: STOMPFrame, generation: UUID) async throws {
        guard let roomID, let socket else { return }
        switch frame.command {
        case "CONNECTED":
            connectionTimeout?.cancel(); connectionTimeout = nil
            for (id, destination) in [
                ("messages", "/topic/chat/rooms/\(roomID)"),
                ("read", "/topic/chat/rooms/\(roomID)/read"),
                ("errors", "/user/queue/chat-errors")
            ] {
                try await socket.send(.string(STOMPFrame.encode(command: "SUBSCRIBE", headers: [
                    "id": "\(generation.uuidString)-\(id)", "destination": destination, "ack": "auto"])))
            }
            isConnected = true; errorMessage = nil; reconnectAttempt = 0
            startHeartbeat(generation: generation)
            // Fetch after subscribing to close the history/subscription race, also after reconnection.
            Task { [weak self] in
                guard let self else { return }
                do {
                    async let state = self.api.readState(roomId: roomID)
                    let latest = try await self.api.messages(roomId: roomID)
                    guard self.sessionID == generation else { return }
                    self.merge(latest)
                    if let state = try? await state, self.sessionID == generation {
                        // Android refreshReadState: cursors missed while disconnected.
                        if let cursor = state.creatorLastReadMessageId { self.applyReadCursor(readerID: state.creatorId, lastReadMessageID: cursor) }
                        if let cursor = state.recipientLastReadMessageId { self.applyReadCursor(readerID: state.recipientId, lastReadMessageID: cursor) }
                    }
                    self.markVisibleRead(roomID: roomID, generation: generation)
                } catch { if self.sessionID == generation { self.errorMessage = error.localizedDescription } }
            }
        case "MESSAGE":
            let destination = frame.headers["destination"] ?? ""
            if destination == "/topic/chat/rooms/\(roomID)" {
                let message = try JSONDecoder().decode(ChatMessage.self, from: frame.body)
                guard message.roomId == roomID else { return }
                merge([message])
                if let pending = pendingSend, message.senderId == localUserID, message.id > pending.afterID, message.content == pending.content {
                    finishSend(.success(()))
                }
                markVisibleRead(roomID: roomID, generation: generation)
            } else if destination == "/topic/chat/rooms/\(roomID)/read" {
                let receipt = try JSONDecoder().decode(ChatReadReceipt.self, from: frame.body)
                applyReadCursor(readerID: receipt.readerId, lastReadMessageID: receipt.lastReadMessageId)
            } else if destination.contains("chat-errors") {
                let envelope = try? JSONDecoder().decode(APIEnvelope<String>.self, from: frame.body)
                let message = envelope?.message ?? "메시지 전송 요청에 실패했습니다."
                errorMessage = message; finishSend(.failure(APIError.validation(message)))
            }
        case "ERROR":
            errorMessage = "채팅 서버 연결을 확인해주세요."
            connectionLost(generation: generation)
        default: break
        }
    }

    /// Android mergeMessages: a message once shown as read never flips back to unread, and a
    /// cursor received before the message itself still applies.
    private func merge(_ incoming: [ChatMessage]) {
        var byID = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
        for var message in incoming {
            let readByOther = lastReadByUser.contains { readerID, lastRead in readerID != message.senderId && message.id <= lastRead }
            if readByOther || byID[message.id]?.unreadCount == 0 { message.unreadCount = 0 }
            byID[message.id] = message
        }
        messages = byID.values.sorted { $0.id < $1.id }
    }

    private func applyReadCursor(readerID: Int64, lastReadMessageID: Int64) {
        lastReadByUser[readerID] = max(lastReadByUser[readerID] ?? 0, lastReadMessageID)
        if readerID == localUserID {
            confirmedReadMessageID = max(confirmedReadMessageID, lastReadMessageID)
            return
        }
        for index in messages.indices where messages[index].senderId != readerID && messages[index].id <= lastReadMessageID {
            messages[index].unreadCount = 0
        }
    }

    /// Android markVisibleMessagesRead: only messages from the partner count, nothing at or below the
    /// confirmed cursor is re-sent, one request at a time, three attempts with 1 s / 2 s backoff.
    /// The view disconnects when it leaves the screen, so a running request stops with the session.
    private func markVisibleRead(roomID: Int64, generation: UUID) {
        guard sessionID == generation, let userID = localUserID,
              let latestID = messages.last(where: { $0.senderId != userID })?.id,
              latestID > confirmedReadMessageID else { return }
        if markingMessageID == latestID, let readTask, !readTask.isCancelled { return }
        readTask?.cancel()
        markingMessageID = latestID
        readTask = Task { [weak self] in
            defer { if let self, self.markingMessageID == latestID { self.markingMessageID = nil } }
            for attempt in 0..<3 {
                guard let self, self.sessionID == generation, !Task.isCancelled else { return }
                do {
                    let receipt = try await self.api.markRead(roomId: roomID, lastReadMessageID: latestID)
                    guard self.sessionID == generation else { return }
                    self.applyReadCursor(readerID: receipt.readerId, lastReadMessageID: receipt.lastReadMessageId)
                    return
                } catch is CancellationError { return }
                catch { /* A read-receipt failure must never discard a received message. */ }
                if attempt < 2 { try? await Task.sleep(nanoseconds: UInt64(1_000_000_000) << UInt64(attempt)) }
            }
        }
    }

    private func startHeartbeat(generation: UUID) {
        heartbeat?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 25_000_000_000) } catch { return }
                guard let self, self.sessionID == generation, let socket = self.socket else { return }
                do {
                    let token = try await self.api.freshAccessToken()
                    if token != self.activeToken { self.connectionLost(generation: generation); return }
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        socket.sendPing { error in
                            if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                        }
                    }
                } catch {
                    self.connectionLost(generation: generation)
                    return
                }
            }
        }
    }

    private func connectionLost(generation: UUID) {
        guard generation == sessionID, reconnectTask == nil else { return }
        isConnected = false
        receiver?.cancel(); heartbeat?.cancel(); connectionTimeout?.cancel()
        socket?.cancel(with: .goingAway, reason: nil); socket = nil
        finishSend(.failure(APIError.connection("실시간 채팅 연결이 끊어졌습니다.")))
        guard reconnectAttempt < 5, api.hasCredentials else {
            errorMessage = "실시간 채팅 연결이 끊어졌습니다."
            return
        }
        reconnectAttempt += 1
        errorMessage = "채팅 서버 연결을 확인해주세요."
        let delay = UInt64(min(15, 1 << (reconnectAttempt - 1))) * 1_000_000_000
        reconnectTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            guard let self, self.sessionID == generation else { return }
            self.reconnectTask = nil
            do { try await self.openSocket(generation: generation) }
            catch { self.connectionLost(generation: generation) }
        }
    }

    private func finishSend(_ result: Result<Void, Error>) {
        sendTimeout?.cancel(); sendTimeout = nil
        let pending = pendingSend; pendingSend = nil
        pending?.continuation.resume(with: result)
    }
}

struct STOMPFrame {
    let command: String
    let headers: [String: String]
    let body: Data

    static func encode(command: String, headers: [String: String], body: Data = Data()) -> String {
        func escape(_ value: String) -> String {
            value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: ":", with: "\\c")
        }
        var values = headers
        if !body.isEmpty { values["content-length"] = String(body.count) }
        let lines = values.sorted { $0.key < $1.key }.map { key, value in
            command == "CONNECT" ? "\(key):\(value)" : "\(escape(key)):\(escape(value))"
        }
        return command + "\n" + lines.joined(separator: "\n") + "\n\n" + (String(data: body, encoding: .utf8) ?? "") + "\0"
    }
}

/// Handles fragmented/coalesced frames, CRLF, heartbeat bytes and byte-counted UTF-8 content-length.
struct STOMPParser {
    private var buffer = Data()
    mutating func append(_ data: Data) throws -> [STOMPFrame] {
        buffer.append(data)
        guard buffer.count <= 1_048_576 else { throw APIError.invalidResponse }
        var result: [STOMPFrame] = []
        while !buffer.isEmpty {
            while buffer.first == 10 || buffer.first == 13 { buffer.removeFirst() }
            guard !buffer.isEmpty else { break }
            let lf = buffer.range(of: Data([10, 10]))
            let crlf = buffer.range(of: Data([13, 10, 13, 10]))
            guard let separator = [lf, crlf].compactMap({ $0 }).min(by: { $0.lowerBound < $1.lowerBound }),
                  let header = String(data: buffer[..<separator.lowerBound], encoding: .utf8) else { break }
            let lines = header.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            guard let command = lines.first else { throw APIError.invalidResponse }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { throw APIError.invalidResponse }
                let key = unescape(String(line[..<colon]))
                if headers[key] == nil { headers[key] = unescape(String(line[line.index(after: colon)...])) }
            }
            let start = separator.upperBound
            let end: Data.Index
            if let length = headers["content-length"] {
                guard let size = Int(length), size >= 0, size <= 1_048_576 else { throw APIError.invalidResponse }
                guard buffer.distance(from: start, to: buffer.endIndex) > size else { break }
                end = buffer.index(start, offsetBy: size)
                guard buffer[end] == 0 else { throw APIError.invalidResponse }
            } else {
                guard let null = buffer[start...].firstIndex(of: 0) else { break }
                end = null
            }
            result.append(STOMPFrame(command: command, headers: headers, body: Data(buffer[start..<end])))
            buffer.removeSubrange(buffer.startIndex...end)
        }
        return result
    }
    private func unescape(_ value: String) -> String {
        var result = "", escaped = false
        for character in value {
            if escaped {
                switch character { case "n": result.append("\n"); case "r": result.append("\r"); case "c": result.append(":"); default: result.append(character) }
                escaped = false
            } else if character == "\\" { escaped = true } else { result.append(character) }
        }
        if escaped { result.append("\\") }
        return result
    }
}
