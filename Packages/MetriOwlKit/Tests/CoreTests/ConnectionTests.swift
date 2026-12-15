@testable import Core
import Foundation
import Testing

@Suite struct InstanceAddressTests {
    @Test func addsHTTPS() throws {
        #expect(try InstanceAddress.normalize("metriowl.example.com").get().absoluteString == "https://metriowl.example.com")
        #expect(try InstanceAddress.normalize("  https://Metriowl.Example.com/ ").get().absoluteString == "https://metriowl.example.com")
        #expect(try InstanceAddress.normalize("https://example.com/metriowl/").get().absoluteString == "https://example.com/metriowl")
        #expect(try InstanceAddress.normalize("example.com:8443").get().absoluteString == "https://example.com:8443")
    }

    @Test func refusesHTTPAndJunk() {
        #expect(InstanceAddress.normalize("http://metriowl.example.com") == .failure(.insecure))
        #expect(InstanceAddress.normalize("") == .failure(.empty))
        #expect(InstanceAddress.normalize("ftp://x.example.com") == .failure(.invalid))
        #expect(InstanceAddress.normalize("https://user:pw@x.example.com") == .failure(.invalid))
        #expect(InstanceAddress.normalize("https://x.example.com/?a=1") == .failure(.invalid))
        #expect(InstanceAddress.normalize("intranet") == .failure(.invalid))
    }

    @Test func readsConnectLinks() {
        let plain = URL(string: "https://metriowl.com/connect#https://app.example.com")!
        #expect(InstanceAddress.fromConnectLink(plain)?.absoluteString == "https://app.example.com")
        let encoded = URL(string: "https://metriowl.com/connect/#https%3A%2F%2Fapp.example.com%2Fteam")!
        #expect(InstanceAddress.fromConnectLink(encoded)?.absoluteString == "https://app.example.com/team")
        #expect(InstanceAddress.fromConnectLink(URL(string: "https://metriowl.com/connect#http://app.example.com")!) == nil)
        #expect(InstanceAddress.fromConnectLink(URL(string: "https://evil.example/connect#https://app.example.com")!) == nil)
        #expect(InstanceAddress.fromConnectLink(URL(string: "https://metriowl.com/connect")!) == nil)
    }
}

@Suite struct MetaTests {
    @Test func decodesDeployedAnswerAndKeepsUnknownCapabilities() throws {
        let json = #"{"data":{"version":"1.0.0","service":"metriowl","push":{"relay":"https://push.metriowl.com"},"demo":true,"capabilities":["device-sign-in","home-summary","teleport"],"apiLevel":7}}"#
        let meta = try JSONCoding.decoder.decode(DataEnvelope<Meta>.self, from: Data(json.utf8)).data
        #expect(meta.has(.deviceSignIn))
        #expect(meta.has(.homeSummary))
        #expect(!meta.has(.supportReplyImages))
        #expect(meta.capabilities.contains("teleport"))
        #expect(meta.apiLevel == 7)
        #expect(meta.imageLimits == nil)
    }

    @Test func imageLimitsFromInstance() throws {
        let json = #"{"version":"1.1.0","apiLevel":2,"capabilities":["support-reply-images"],"supportImages":{"formats":["image/jpeg","image/png"],"maxBytes":8000000,"maxImagesPerReply":5}}"#
        let meta = try JSONCoding.decoder.decode(Meta.self, from: Data(json.utf8))
        #expect(meta.imageLimits?.maxImagesPerReply == 5)
    }
}

@Suite struct AuthorizationTests {
    let device = DeviceInfo(name: "iPhone", model: "iPhone17,1", appVersion: "1.0", osVersion: "26.1", locale: "de")

    @Test func pkceIsSHA256OfTheVerifier() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mJ92K9JZqTypb4mUY6JrO86_MGfR3s")
        #expect(pkce.challenge == "ztgTIm3ZvEz4cdhDBGrNFY3n-dcfzMfG0OnC2mK9un4")
    }

    @Test func authorizeURLCarriesEverything() throws {
        let request = AuthorizationRequest(instance: URL(string: "https://app.example.com")!, device: device, pkce: PKCE(verifier: "v"), state: "s")
        let items = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems)
        let value = { (name: String) in items.first { $0.name == name }?.value }
        #expect(request.url.path == "/oauth/authorize")
        #expect(value("client_id") == "metriowl-ios")
        #expect(value("code_challenge_method") == "S256")
        #expect(value("redirect_uri") == "com.metriowl.app:/oauth/callback")
        #expect(value("resource") == "https://app.example.com/api/v1")
        #expect(value("device_platform") == "ios")
        #expect(value("locale") == "de")
        #expect(value("state") == "s")
    }

    @Test func callback() {
        let request = AuthorizationRequest(instance: URL(string: "https://app.example.com")!, device: device, state: "s")
        #expect(request.parse(callback: URL(string: "com.metriowl.app:/oauth/callback?code=mo_app_ac_1&state=s")!) == .code("mo_app_ac_1"))
        #expect(request.parse(callback: URL(string: "com.metriowl.app:/oauth/callback?error=access_denied&state=s")!) == .cancelled)
        #expect(request.parse(callback: URL(string: "com.metriowl.app:/oauth/callback?code=x&state=other")!) == .invalid)
    }

    @Test func tokenExchangeIsFormEncoded() async throws {
        let transport = ScriptedTransport { _, _ in
            (200, [:], ScriptedTransport.json(#"{"access_token":"mo_app_at_1","refresh_token":"mo_app_rt_1","expires_in":3600,"token_type":"Bearer"}"#))
        }
        let now = Date(timeIntervalSince1970: 1_000)
        let tokens = try await TokenEndpoint(instance: URL(string: "https://app.example.com")!, transport: transport)
            .exchange(code: "c", verifier: "v", now: now)
        #expect(tokens.accessExpiresAt == now.addingTimeInterval(3600))
        let request = try #require(transport.sent.first)
        #expect(request.url?.path == "/api/oauth/token")
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("grant_type=authorization_code"))
        #expect(body.contains("redirect_uri=com.metriowl.app%3A%2Foauth%2Fcallback"))
    }

    @Test func refusedRefreshEndsSession() async {
        let transport = ScriptedTransport { _, _ in (400, [:], ScriptedTransport.json(#"{"error":"invalid_grant"}"#)) }
        await #expect(throws: APIError.sessionEnded) {
            try await TokenEndpoint(instance: URL(string: "https://app.example.com")!, transport: transport).refresh("rt")
        }
    }
}
