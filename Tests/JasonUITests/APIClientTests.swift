import Foundation
import Testing
@testable import JasonUI

@Suite(.serialized)
struct APIClientTests {
    @Test func ledgerRoundTripUsesDoubleAmountAndDescription() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/ledger/expenses")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["amount"] as? Double == 12.34)
            #expect(json["description"] as? String == "Coffee")
            return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, Data(#"{"id":"10-27-2026:12","amount":12.34,"description":"Coffee"}"#.utf8))
        }
        let record = try await client().createExpense(amount: Decimal(string: "12.34")!, description: "Coffee")
        #expect(record.id == "10-27-2026:12")
        #expect(record.amountInCents == 1234)
        #expect(InvoiceImageRenderer.dateText(for: record.createdAt) == "2026-10-27")
    }

    @Test func ledgerEditSendsAndDecodesAllFields() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "PUT")
            #expect(request.url?.path == "/v1/ledger/expenses/10-27-2026:12")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["amount"] as? Double == 12.34)
            #expect(json["description"] as? String == "Lunch")
            #expect(json["expense_date"] as? String == "2026-10-28")
            let response = #"{"id":"10-27-2026:12","amount":12.34,"description":"Lunch","expense_date":"2026-10-28"}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(response.utf8))
        }
        let date = try Date.ISO8601FormatStyle().year().month().day().parse("2026-10-28")
        let record = try await client().updateExpense(
            id: "10-27-2026:12", amount: Decimal(string: "12.34")!, description: "Lunch", expenseDate: date
        )
        #expect(record == ExpenseRecord(id: "10-27-2026:12", purpose: "Lunch", amountInCents: 1234, createdAt: date))
    }

    @Test func ledgerDeleteAcceptsEmpty204Response() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "DELETE")
            #expect(request.url?.path == "/v1/ledger/expenses/10-27-2026:12")
            return (HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!, Data())
        }
        try await client().deleteExpense(id: "10-27-2026:12")
    }

    @Test func decodesHealthResponse() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.url?.path == "/health")
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"status":"OK","redis":"connected"}"#.utf8))
        }
        let response = try await client().health()
        #expect(response == HealthResponse(status: "OK", redis: "connected"))
    }

    @Test func startsFileTransferAndDecodesStatus() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/file-transfer/start")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Bool])
            #expect(json == ["allow_uploads": true, "require_code": true])
            let responseBody = #"{"running":true,"folder":"/Users/me/JasonApp/FileTransfer","port":80,"host_name":"jason.local","url":"http://jason.local","ip_url":"http://192.168.1.23","allow_uploads":true,"require_code":true,"access_code":"0427","folders":["Photos"],"files":[{"name":"report.pdf","size":48213}]}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(responseBody.utf8))
        }
        let status = try await client().startFileTransfer(allowUploads: true, requireCode: true)
        #expect(status.allowUploads)
        #expect(status.requireCode)
        #expect(status.accessCode == "0427")
        #expect(status.folders == ["Photos"])
        #expect(status.running)
        #expect(status.hostName == "jason.local")
        #expect(status.url == "http://jason.local")
        #expect(status.ipURL == "http://192.168.1.23")
        #expect(status.files == [SharedFile(name: "report.pdf", size: 48213)])
    }

    @Test func decodesStoppedFileTransferStatus() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/v1/file-transfer")
            let body = #"{"running":false,"folder":"/tmp/FileTransfer","port":null,"host_name":null,"url":null,"ip_url":null,"files":[]}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let status = try await client().fileTransferStatus()
        #expect(!status.running)
        #expect(status.port == nil)
        #expect(status.files.isEmpty)
        // A backend from before uploads omits the field; treat it as off.
        #expect(!status.allowUploads)
        #expect(!status.requireCode)
        #expect(status.folders.isEmpty)
    }

    @Test func sendsShortenRequest() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/shorten")
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"shortUrl":"go/3FzaP09x"}"#.utf8))
        }
        let response = try await client().shorten(url: "https://example.com/path")
        #expect(response.shortUrl == "go/3FzaP09x")
        #expect(client().shortURL(for: response.shortUrl)?.absoluteString == "http://127.0.0.1:8000/go/3FzaP09x")
    }

    @Test func buildsTemporalWorkflowURL() {
        let url = client().temporalWorkflowURL(workflowID: "hello-123", namespace: "default")
        #expect(url?.absoluteString == "http://127.0.0.1:8233/namespaces/default/workflows/hello-123")

        let orderURL = client().temporalWorkflowURL(workflowID: "order-123", namespace: "order")
        #expect(orderURL?.absoluteString == "http://127.0.0.1:8233/namespaces/order/workflows/order-123")
    }

    @Test func buildsTemporalUIURL() {
        #expect(client().temporalUIURL()?.absoluteString == "http://127.0.0.1:8233/")
    }

    @Test func buildsFirestoreURL() {
        #expect(
            client().firestoreURL()?.absoluteString ==
                "https://console.firebase.google.com/project/jasonapp-xm0830/firestore/databases/-default-/data"
        )
    }

    @Test func buildsFirestoreOrderURL() {
        let url = client().firestoreOrderURL(orderID: "order-123")
        #expect(
            url?.absoluteString ==
                "https://console.firebase.google.com/project/jasonapp-xm0830/firestore/databases/workflows/data/~2Forders~2Forder-123"
        )
    }

    @Test func sendsOrderUserIDAndDecodesResponse() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/order")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
            #expect(json == ["user_id": "user-123"])
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 201,
                httpVersion: nil,
                headerFields: nil
            )!
            let data = Data(
                #"{"id":"order-123","user_id":"user-123","created":"2026-09-07T12:00:00Z","workflow_id":"order-123"}"#.utf8
            )
            return (response, data)
        }

        let response = try await client().order(userID: "user-123")

        #expect(response.id == "order-123")
        #expect(response.userID == "user-123")
        #expect(response.workflowID == "order-123")
    }

    @Test func sendsOrderSuccessAndDecodesPubSubMessageID() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/messages")
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["EventType"] as? String == "ORDER")
            let payload = try #require(json["detailed_payload"] as? [String: String])
            #expect(payload == ["id": "order-123", "status": "SUCCESS"])
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            let data = Data(
                #"{"EventType":"ORDER","detailed_payload":{"id":"order-123","status":"SUCCESS"},"topic":"projects/jasonapp-xm0830/topics/order_success","message_id":"1234"}"#.utf8
            )
            return (response, data)
        }

        let response = try await client().sendOrderSuccess(orderID: "order-123")

        #expect(response.id == "order-123")
        #expect(response.status == "SUCCESS")
        #expect(response.eventType == "ORDER")
        #expect(response.topic == "projects/jasonapp-xm0830/topics/order_success")
        #expect(response.messageID == "1234")
    }

    @Test func startsLocalScheduling() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/messages")
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["EventType"] as? String == "SCHEDULING")
            let payload = try #require(json["detailed_payload"] as? [String: String])
            #expect(payload == ["action": "START"])
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            let data = Data(
                #"{"EventType":"SCHEDULING","detailed_payload":{"action":"START"}}"#.utf8
            )
            return (response, data)
        }

        let response = try await client().startScheduling()

        #expect(response.eventType == "SCHEDULING")
        #expect(response.action == "START")
    }

    @Test func sendsAsphaltTaskAndDecodesPublishDetails() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/asphalt-tasks")
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["type"] as? String == "REFILL_ADS")
            #expect(json["repeat"] as? Int == 8)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            let data = Data(
                #"{"type":"REFILL_ADS","topic":"projects/jasonapp-xm0830/topics/asphalt_task_requests","message_id":"message-123"}"#.utf8
            )
            return (response, data)
        }

        let response = try await client().sendAsphaltTask(.refillAds, repeatCount: 8)

        #expect(response.type == .refillAds)
        #expect(response.topic == "projects/jasonapp-xm0830/topics/asphalt_task_requests")
        #expect(response.messageID == "message-123")
    }

    @Test func sendsResetWithoutARepeatField() async throws {
        MockURLProtocol.handler = { request in
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["type"] as? String == "RESET")
            #expect(json["repeat"] == nil)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            return (
                response,
                Data(
                    #"{"type":"RESET","topic":"projects/jasonapp-xm0830/topics/asphalt_task_requests","message_id":"message-124"}"#.utf8
                )
            )
        }

        _ = try await client().sendAsphaltTask(.reset)
    }

    @Test func sendsStartGameWithoutARepeatField() async throws {
        MockURLProtocol.handler = { request in
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["type"] as? String == "START_GAME")
            #expect(json["repeat"] == nil)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            return (
                response,
                Data(
                    #"{"type":"START_GAME","topic":"projects/jasonapp-xm0830/topics/asphalt_task_requests","message_id":"message-125"}"#.utf8
                )
            )
        }

        _ = try await client().sendAsphaltTask(.startGame)
    }

    @Test func sendsCloseGameWithoutARepeatField() async throws {
        MockURLProtocol.handler = { request in
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["type"] as? String == "CLOSE_GAME")
            #expect(json["repeat"] == nil)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            return (
                response,
                Data(
                    #"{"type":"CLOSE_GAME","topic":"projects/jasonapp-xm0830/topics/asphalt_task_requests","message_id":"message-126"}"#.utf8
                )
            )
        }

        _ = try await client().sendAsphaltTask(.closeGame)
    }

    @Test func sendsWindowWithoutARepeatField() async throws {
        MockURLProtocol.handler = { request in
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["type"] as? String == "WINDOW")
            #expect(json["repeat"] == nil)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            return (
                response,
                Data(
                    #"{"type":"WINDOW","topic":"projects/jasonapp-xm0830/topics/asphalt_task_requests","message_id":"message-127"}"#.utf8
                )
            )
        }

        _ = try await client().sendAsphaltTask(.window)
    }

    @Test func sendsGameModeWithoutARepeatField() async throws {
        MockURLProtocol.handler = { request in
            let body = try #require(requestBodyData(request))
            let json = try #require(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            #expect(json["type"] as? String == "GAME_MODE")
            #expect(json["repeat"] == nil)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 202,
                httpVersion: nil,
                headerFields: nil
            )!
            return (
                response,
                Data(
                    #"{"type":"GAME_MODE","topic":"projects/jasonapp-xm0830/topics/windows_operations","message_id":"message-128"}"#.utf8
                )
            )
        }

        _ = try await client().sendAsphaltTask(.gameMode)
    }

    @Test func exposesTheAsphaltTaskActions() {
        #expect(
            AsphaltTaskType.allCases
                == [.reset, .refillAds, .packs, .startGame, .closeGame, .window, .event, .gameMode, .route, .stop]
        )
        #expect(AsphaltTaskType.reset.title == "Reset")
        #expect(AsphaltTaskType.refillAds.title == "Refill")
        #expect(AsphaltTaskType.packs.title == "Packs")
        #expect(AsphaltTaskType.startGame.title == "Start")
        #expect(AsphaltTaskType.closeGame.title == "Close")
        #expect(AsphaltTaskType.window.title == "Window")
        #expect(AsphaltTaskType.gameMode.title == "Game Mode")
    }

    @Test func buildsFirestoreMapURL() {
        let url = client().firestoreMapURL(mapID: "new-york")
        #expect(
            url?.absoluteString ==
                "https://console.firebase.google.com/project/jasonapp-xm0830/firestore/databases/-default-/data/~2Fmaps~2Fnew-york"
        )
    }

    @Test func decodesMapListForTheSelector() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/v1/gauntlet/maps")
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"maps":[{"id":"san-francisco","name":"San Francisco","chinese_name":"旧金山"},{"id":"tokyo","name":"Tokyo"}]}"#.utf8)
            )
        }

        let maps = try await client().maps()

        // Release order comes from the API; the client must not re-sort.
        #expect(maps.map(\.id) == ["san-francisco", "tokyo"])
        #expect(maps.first?.displayName == "San Francisco (旧金山)")
        // A map with no translation yet shows just its name.
        #expect(maps.last?.displayName == "Tokyo")
    }

    @Test func loadsGalaxyLeaderboards() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/v1/leaderboard")
            let data = Data(
                #"{"source":"https://al.galaxylens.de/leaderboards","leaderboards":[{"id":249,"name":"啤酒节","total_participants":192865,"status":"active","updated_at":"2026-09-25T04:00:05Z","tiers":[{"label":"1%","rank":1928,"time":"1:01.715","score":null},{"label":"100%","rank":192865,"time":"1:53.604","score":null}],"event":{"id":"event-1","name":"OKTOBER FAST TLE","end_date":"2026-09-30","type":"LIMITED_TIME_EVENT","subtype":null},"season":{"id":"season-1","name":"SUNSET SPEEDWAY","end_date":"2026-10-14","type":null,"subtype":null}}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let response = try await client().leaderboards()

        #expect(response.leaderboards.count == 1)
        #expect(response.leaderboards[0].name == "啤酒节")
        #expect(response.leaderboards[0].tiers[0].rank == 1928)
        #expect(response.leaderboards[0].tiers[0].time == "1:01.715")
        #expect(response.leaderboards[0].tiers[0].score == nil)
        #expect(response.leaderboards[0].totalParticipants == 192865)
        #expect(response.leaderboards[0].event?.name == "OKTOBER FAST TLE")
        #expect(response.leaderboards[0].event?.type == "LIMITED_TIME_EVENT")
        #expect(response.leaderboards[0].isTierOne == false)
        #expect(response.leaderboards[0].season?.name == "SUNSET SPEEDWAY")
    }

    @Test func galaxyLensCountdownUsesChinaEventDeadline() throws {
        let deadline = try #require(GalaxyLensCountdown.deadline(endDate: "2026-09-30"))
        let expected = try #require(
            ISO8601DateFormatter().date(from: "2026-09-30T09:00:00Z")
        )

        #expect(deadline == expected)
    }

    @Test func galaxyLensCountdownShowsMinutesAtAllDurations() throws {
        let parser = ISO8601DateFormatter()
        let moreThanOneDay = try #require(parser.date(from: "2026-09-29T07:45:00Z"))
        let lessThanOneDay = try #require(parser.date(from: "2026-09-30T05:45:00Z"))
        let lessThanOneHour = try #require(parser.date(from: "2026-09-30T08:45:00Z"))
        let afterEvent = try #require(parser.date(from: "2026-09-30T09:01:00Z"))

        #expect(
            GalaxyLensCountdown.remainingText(
                endDate: "2026-09-30",
                now: moreThanOneDay
            ) == "剩1天 1时 15分"
        )
        #expect(
            GalaxyLensCountdown.remainingText(
                endDate: "2026-09-30",
                now: lessThanOneDay
            ) == "剩3时15分"
        )
        #expect(
            GalaxyLensCountdown.remainingText(
                endDate: "2026-09-30",
                now: lessThanOneHour
            ) == "剩15分"
        )
        #expect(
            GalaxyLensCountdown.remainingText(endDate: "bad-date", now: moreThanOneDay) == nil
        )
        #expect(
            GalaxyLensCountdown.remainingText(endDate: "2026-09-30", now: afterEvent) == nil
        )
    }

    @Test func loadsScoreBasedGalaxyLeaderboardTiers() async throws {
        MockURLProtocol.handler = { request in
            let data = Data(
                #"{"source":"https://al.galaxylens.de/leaderboards","leaderboards":[{"id":256,"name":"IMS∧聚光灯","total_participants":39198,"status":"active","updated_at":"2026-09-26T03:00:00Z","tiers":[{"label":"1%","rank":391,"time":null,"score":14519},{"label":"100%","rank":39198,"time":null,"score":880}],"event":{"id":"spotlight-1","name":"IMS Spotlight","end_date":"2026-10-14","type":"LIMITED_TIME_EVENT","subtype":"spotlight"},"season":null}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let leaderboard = try #require(await client().leaderboards().leaderboards.first)

        #expect(leaderboard.tiers[0].rank == 391)
        #expect(leaderboard.tiers[0].score == 14519)
        #expect(leaderboard.tiers[0].time == nil)
        #expect(leaderboard.isTierOne)
    }

    @Test func classifiesBurstOfSpeedAsTierTwo() async throws {
        MockURLProtocol.handler = { request in
            let data = Data(
                #"{"source":"https://al.galaxylens.de/leaderboards","leaderboards":[{"id":253,"name":"速度爆发Ⅲ","total_participants":106223,"status":"active","updated_at":"2026-09-27T03:00:09Z","tiers":[],"event":{"id":"bos-1","name":"BURST OF SPEED TLEs","end_date":"2026-10-09","type":"SPECIAL_EVENT","subtype":"Bos"},"season":null}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let leaderboard = try #require(await client().leaderboards().leaderboards.first)

        #expect(!leaderboard.isTierOne)
    }

    @Test func classifiesMoslerSpecialEventFromPreviousSeasonAsTierOne() async throws {
        MockURLProtocol.handler = { request in
            let data = Data(
                #"{"source":"https://al.galaxylens.de/leaderboards","leaderboards":[{"id":264,"name":"Mosler特赛","total_participants":33989,"status":"active","updated_at":"2026-10-16T05:00:05Z","tiers":[],"event":{"id":"mosler-se","name":"MOSLER SUPER GT BURST OF SPEED SE","end_date":"2026-10-16","type":"SPECIAL_EVENT","subtype":"速度爆发联动特赛"},"season":{"id":"previous-season","name":"SUNSET SPEEDWAY","end_date":"2026-10-14","type":null,"subtype":null}}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let leaderboard = try #require(await client().leaderboards().leaderboards.first)

        #expect(leaderboard.isTierOne)
    }

    @Test func sendsMapWithItsTwoTracks() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/gauntlet/maps")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["name"] as? String == "New York")
            #expect(json["tracks"] as? [String] == ["A park In A run", "Harbor Sprint"])
            let data = Data(
                #"{"id":"new-york","name":"New York","tracks":[{"id":"a-park-in-a-run","name":"A park In A run","times":[]},{"id":"harbor-sprint","name":"Harbor Sprint","times":[]}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let created = try await client().createMap(
            name: "New York",
            tracks: ["A park In A run", "Harbor Sprint"]
        )

        #expect(created.id == "new-york")
        #expect(created.tracks.count == 2)
        let tracksWithoutTimes = created.tracks.filter(\.times.isEmpty).count
        #expect(tracksWithoutTimes == 2)
    }

    @Test func decodesRankedLapTimesForAMap() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.url?.path == "/v1/gauntlet/maps/new-york")
            let data = Data(
                #"{"id":"new-york","name":"New York","tracks":[{"id":"a-park-in-a-run","name":"A park In A run","times":[{"rank":1,"car":"C2","seconds":19.62},{"rank":2,"car":"C3","seconds":20.1}]},{"id":"harbor-sprint","name":"Harbor Sprint","times":[]}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let leaderboard = try await client().mapLeaderboard(mapID: "new-york")

        let fastest = try #require(leaderboard.tracks.first?.times.first)
        #expect(fastest.rank == 1)
        #expect(fastest.car == "C2")
        #expect(fastest.displayTime == "19.620")
        let slower = try #require(leaderboard.tracks.first?.times.last)
        #expect(slower.displayTime == "20.100")
        #expect(leaderboard.tracks.last?.times.isEmpty == true)
    }

    @Test func recordsALapTimeOnATrack() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "PUT")
            #expect(request.url?.path == "/v1/gauntlet/maps/new-york/tracks/a-park-in-a-run/times")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["car"] as? String == "C2")
            #expect(json["seconds"] as? Double == 19.62)
            let data = Data(
                #"{"id":"a-park-in-a-run","name":"A park In A run","times":[{"rank":1,"car":"C2","seconds":19.62}]}"#.utf8
            )
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let track = try await client().recordLapTime(
            mapID: "new-york",
            trackID: "a-park-in-a-run",
            car: "C2",
            seconds: 19.62
        )

        let cars = track.times.map(\.car)
        #expect(cars == ["C2"])
    }

    @Test func deletesACarFromATrack() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "DELETE")
            #expect(request.url?.path == "/v1/gauntlet/maps/new-york/tracks/a-park-in-a-run/times/C 2")
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"id":"a-park-in-a-run","name":"A park In A run","times":[]}"#.utf8)
            )
        }

        let track = try await client().deleteLapTime(
            mapID: "new-york",
            trackID: "a-park-in-a-run",
            car: "C 2"
        )

        #expect(track.times.isEmpty)
    }

    @Test func decodesCarRosterForTheSelector() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/v1/gauntlet/cars")
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"cars":[{"id":"c2","name":"c2"},{"id":"杰弟","name":"杰弟"}]}"#.utf8)
            )
        }

        let cars = try await client().cars()

        #expect(cars == [CarSummary(id: "c2", name: "c2"), CarSummary(id: "杰弟", name: "杰弟")])
    }

    @Test func postsAnImageAsTheBodyAndDecodesLines() async throws {
        let pixels = Data([0x89, 0x50, 0x4E, 0x47])
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/text-recognition")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "image/png")
            #expect(requestBodyData(request) == pixels)
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"text":"WATERSLIDE WHIRL\nNOTRE DAME","lines":[{"text":"WATERSLIDE WHIRL","confidence":0.98},{"text":"NOTRE DAME","confidence":0.95}]}"#.utf8)
            )
        }

        let recognized = try await client().readText(image: pixels)

        let texts = recognized.lines.map(\.text)
        #expect(texts == ["WATERSLIDE WHIRL", "NOTRE DAME"])
        #expect(recognized.lines.first?.confidence == 0.98)
    }

    @Test func surfacesTextRecognitionErrors() async throws {
        MockURLProtocol.handler = { request in
            return (
                HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!,
                Data(#"{"detail":"Cloud Vision API has not been used in project"}"#.utf8)
            )
        }

        await #expect(throws: APIError.server(
            statusCode: 503,
            message: "Cloud Vision API has not been used in project"
        )) {
            try await client().readText(image: Data([0x1]))
        }
    }

    @Test func decodesTheTrackRosterForTheSelectors() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/v1/gauntlet/tracks")
            let data = Data(#"""
            {"tracks":[
              {"id":"railroad-bustle","name":"Railroad Bustle","chinese_name":"喧闹铁路",
               "map_id":"san-francisco","map_name":"San Francisco","map_chinese_name":"旧金山"},
              {"id":"the-tunnel","name":"The Tunnel","map_id":"san-francisco","map_name":"San Francisco"}
            ]}
            """#.utf8)
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let tracks = try await client().tracks()

        #expect(tracks.count == 2)
        #expect(tracks[0].menuLabel == "Railroad Bustle (喧闹铁路) — San Francisco")
        #expect(tracks[0].slotKey == "san-francisco/railroad-bustle")
        // A track with no translation shows just its name.
        #expect(tracks[1].menuLabel == "The Tunnel — San Francisco")
    }

    @Test func looksUpTracksByNameAcrossMaps() async throws {
        MockURLProtocol.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/gauntlet/tracks/lookup")
            let body = try #require(requestBodyData(request))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["names"] as? [String] == ["WATERSLIDE WHIRL", "NOT A TRACK"])
            let data = Data(#"""
            {"tracks":[{"id":"waterslide-whirl","name":"Waterslide Whirl","chinese_name":"滑水道旋流",
              "map_id":"singapore","map_name":"Singapore","map_chinese_name":"新加坡",
              "requested_name":"WATERSLIDE WHIRL",
              "times":[{"rank":1,"car":"狼","seconds":21.057}]}],
             "unmatched":["NOT A TRACK"]}
            """#.utf8)
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }

        let lookup = try await client().lookupTracks(names: ["WATERSLIDE WHIRL", "NOT A TRACK"])

        let track = try #require(lookup.tracks.first)
        #expect(track.displayName == "Waterslide Whirl (滑水道旋流)")
        #expect(track.mapDisplayName == "Singapore (新加坡)")
        #expect(track.slotKey == "singapore/waterslide-whirl")
        #expect(track.requestedName == "WATERSLIDE WHIRL")
        #expect(lookup.unmatched == ["NOT A TRACK"])
    }

    @Test func replacingTimesKeepsTheTracksIdentity() {
        let track = MapTrackLeaderboard(
            id: "la-boca",
            name: "La Boca",
            chineseName: "拉博卡区",
            times: [],
            mapID: "buenos-aires",
            mapName: "Buenos Aires",
            mapChineseName: "布宜诺斯艾利斯",
            requestedName: "LA BOCA"
        )

        let updated = track.replacingTimes([
            LapTimeEntry(rank: 1, car: "狼", seconds: 24.001)
        ])

        #expect(updated.slotKey == track.slotKey)
        #expect(updated.displayName == track.displayName)
        #expect(updated.times.map(\.car) == ["狼"])
    }

    @Test func parsesTypedLapTimes() {
        #expect(LeaderboardTime.seconds(from: " 19.62 ") == 19.62)
        #expect(LeaderboardTime.seconds(from: "19,62") == 19.62)
        #expect(LeaderboardTime.seconds(from: "19.62s") == 19.62)
        #expect(LeaderboardTime.seconds(from: "") == nil)
        #expect(LeaderboardTime.seconds(from: "fast") == nil)
        #expect(LeaderboardTime.seconds(from: "0") == nil)
        #expect(LeaderboardTime.seconds(from: "-3") == nil)
    }

    @Test func requiresAndSanitizesCompactLeaderboardTimes() {
        #expect(LeaderboardTime.fixedSeconds(from: "19.620") == 19.620)
        #expect(LeaderboardTime.fixedSeconds(from: "9.620") == nil)
        #expect(LeaderboardTime.fixedSeconds(from: "19.62") == nil)
        #expect(LeaderboardTime.fixedSeconds(from: "119.620") == nil)
        #expect(LeaderboardTime.fixedSeconds(from: "19,620") == nil)
        #expect(LeaderboardTime.sanitizedFixedInput("19a.6209s") == "19.620")
        #expect(LeaderboardTime.sanitizedFixedInput("123456") == "12")
        #expect(LeaderboardTime.sanitizedFixedInput("19..62") == "19.62")
    }

    private func client() -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return APIClient(baseURL: URL(string: "http://127.0.0.1:8000")!, session: URLSession(configuration: configuration))
    }
}

private func requestBodyData(_ request: URLRequest) -> Data? {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else {
        return nil
    }

    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 1024)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        guard count >= 0 else { return nil }
        if count == 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (response, data) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
