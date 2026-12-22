import Foundation
import Testing
@testable import Mencal

@Suite struct MeetingLinkTests {
    @Test(arguments: [
        "https://zoom.us/j/81234567890",
        "https://us02web.zoom.us/j/81234567890?pwd=abc",
        "https://company.zoom.com/my/standup",
        "https://acme.zoomgov.com/j/99887766",
        "zoommtg://zoom.us/join?confno=81234567890",
        "https://meet.google.com/abc-defg-hij",
        "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc@thread.v2/0?context=%7b%22Tid%22%3a%22123%22%7d",
        "https://teams.live.com/meet/938123456",
        "https://teams.microsoft.us/l/meetup-join/123",
        "https://gov.teams.microsoft.us/l/meetup-join/456",
        "https://zoom.us:443/j/81234567890",
        "zoommtg://zoom.us?confno=81234567890",
        "https://acme.webex.com/meet/alice",
        "https://acme.webex.com/acme/j.php?MTID=m12345",
        "https://facetime.apple.com/join#v=1&p=abc",
        "https://facetime.apple.com/join/abc",
        "facetime://alice@example.com",
        "facetime://+15551234567",
        "facetime-audio://+15551234567",
        "facetime://alice.bob+tag@mail.example.co.uk",
        "facetime://+1-555-123-4567",
        "facetime-audio://alice@example.com",
        "facetime://+15551234567/",
        "https://call.whatsapp.com/video/AbCdEf123456",
        "https://call.whatsapp.com/voice/AbCdEf123456",
        "https://call.whatsapp.com/AbCdEf123456",
        "https://discord.com/events/123456789012345678/987654321098765432",
        "https://discord.com/events/123456789012345678/987654321098765432/111222333444555666",
        "https://discord.com/channels/123456789012345678/222333444555666777",
        "https://discord.com/invite/swift-community",
        "https://discord.gg/AbCdEf123",
    ])
    func allowsSupportedMeetingURLs(raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(MeetingLink.validated(url) == url)
        #expect(MeetingLink.extract(from: "Join here: \(raw).") == url)
    }

    @Test(arguments: [
        "http://zoom.us/j/123456789",
        "http://meet.google.com/abc-defg-hij",
        "javascript:alert(1)",
        "javascript:https://zoom.us/j/123456789",
        "file:///Applications/Calculator.app",
        "data:text/html,<script>alert(1)</script>",
        "https://zoom.us@evil.com/j/123456789",
        "https://meet.google.com:secret@evil.com/abc-defg-hij",
        "https://@zoom.us/j/123456789",
        "https://attacker@zoom.us/j/123456789",
        "https://zoom.us%40evil.com/j/123456789",
        "zoommtg://evil.com@zoom.us/join?confno=123",
        "https://evilzoom.us/j/123456789",
        "https://zoom.us.evil.com/j/123456789",
        "https://meet.google.com.evil.com/abc-defg-hij",
        "https://support.zoom.us/hc/en-us/articles/123",
        "https://help.webex.com/en-us/article/123",
        "https://zoom.us/",
        "https://teams.microsoft.us/",
        "https://zoom.us:8443/j/123456789",
        "https://zoom.us:80/j/123456789",
        "https://meet.google.com:8080/abc-defg-hij",
        "https://facetime.apple.com/",
        "https://facetime.apple.com/other",
        "https://facetime.apple.com/join-fake",
        "https://facetime.apple.com/join/../settings",
        "https://facetime.apple.com/join/%2e%2e/settings",
        "zoommtg://zoom.us/settings?foo=bar",
        "zoommtg://zoom.us/join/../start?confno=1",
        "https://zoom.us\\@evil.com/j/123456789",
        "https://evil.com\\zoom.us/j/123456789",
        "https://zoom.us\u{0007}.evil.com/j/123456789",
        "https://zoom.us\u{202E}.evil.com/j/123456789",
        "https://zoom.us\u{200F}.evil.com/j/123456789",
        "https://zoom.us\u{2066}.evil.com/j/123456789",
        "zoommtg://zoom.us",
        "zoommtg://zoom.us/",
        "zoommtg://zoom.us?",
        "zoommtg://zoom.us:443/join?confno=123",
        "zoommtg://zoom.us:8443/join?confno=123",
        "https://example.com/meeting",
        "facetime://",
        "facetime-audio:///",
        "facetime://alice:secret@example.com",
        "facetime://alice:%70w@example.com",
        "facetime-audio://alice:secret@example.com",
        "facetime://alice@example.com:443",
        "https://evil.com%2F.zoom.us/j/123456789",
        "https://evil.com%23.zoom.us/j/123456789",
        "https://evil.com%3F.zoom.us/j/123456789",
        "https://evil.com%3A80.zoom.us/j/123456789",
        "https://evil.com%00.zoom.us/j/123456789",
        "zoommtg://evil.com%2F.zoom.us/join?confno=123",
        "https://zo%6Fm.us/j/123456789",
        "https://us02web%2Ezoom.us/j/123456789",
        "https://a..zoom.us/j/123456789",
        "https://.zoom.us/j/123456789",
        "https://zoom.us./j/123456789",
        "https://a_b.zoom.us/j/123456789",
        "facetime://evil.com",
        "facetime://evil.com/path",
        "facetime://alice@example.com/extra",
        "facetime://+15551234567?x=1",
        "facetime://+15551234567#x",
        "facetime://1900;tel",
        "facetime://+1%20555%20123",
        "facetime://%2B15551234567",
        "facetime://alice%40example.com",
        "facetime://a@b@c.com",
        "facetime://*%2367",
        "facetime://%23%2331%23",
        "facetime://911",
        "facetime-audio://112",
        "facetime://+1--5551234567",
        "facetime://1234567890123456",
        "facetime://alice@localhost",
        "facetime://alice@ex_ample.com",
        "https://call.whatsapp.com/",
        "https://call.whatsapp.com/video/../settings",
        "https://call.whatsapp.com/%2e%2e/settings",
        "https://sub.call.whatsapp.com/video/abc",
        "https://wa.me/15551234567",
        "https://whatsapp.com/video/abc",
        "https://discord.com/",
        "https://discord.com/blog/announcement",
        "https://discord.com/events/123456789012345678",
        "https://discord.com/events/123456789012345678//987654321098765432",
        "https://discord.com/events/abc/def",
        "https://discord.com/events/123456789012345678/../settings",
        "https://discord.com/channels/@me/123456789012345678",
        "https://discord.com/channels/123456789012345678/222333444555666777/999888777666555444",
        "https://discord.com/invite/",
        "https://discord.com/invite/a/b",
        "https://discord.com/invite/abc%2Fdef",
        "https://discord.gg/",
        "https://discord.gg/abc/def",
        "https://discord.gg/..",
        "https://sub.discord.com/events/123456789012345678/987654321098765432",
        "https://sub.discord.gg/AbCdEf123",
    ])
    func rejectsUnsafeOrUntrustedURLs(raw: String) {
        if let url = URL(string: raw) {
            #expect(MeetingLink.validated(url) == nil)
        }
        #expect(MeetingLink.extract(from: raw) == nil)
    }

    @Test func internationalizedSubdomainsAreComparedInTheirASCIIForm() throws {
        for raw in ["https://münchen.zoom.us/j/123456789", "https://xn--mnchen-3ya.zoom.us/j/123456789"] {
            let url = try #require(URL(string: raw))
            #expect(MeetingLink.validated(url) == url, "Expected \(raw) to be allowed")
            #expect(MeetingLink.venueLabel(for: url) == "Zoom")
        }
        // Cyrillic "о" look-alikes encode to a different punycode host.
        let lookalike = try #require(URL(string: "https://z\u{043E}\u{043E}m.us/j/123456789"))
        #expect(MeetingLink.validated(lookalike) == nil)
    }

    @Test func uppercaseSchemesAndHostsStillMatch() throws {
        for raw in ["HTTPS://ZOOM.US/j/81234567890", "https://US02WEB.Zoom.us/j/81234567890"] {
            let url = try #require(URL(string: raw))
            #expect(MeetingLink.validated(url) == url, "Expected \(raw) to be allowed")
        }
    }

    @Test func opaqueFaceTimeURLsFromTheEventURLAreValidated() throws {
        let phone = try #require(URL(string: "facetime:+15551234567"))
        #expect(MeetingLink.validated(phone) == phone)
        for raw in ["facetime:alice@evil.com/x", "facetime:%2B15551234567"] {
            let url = try #require(URL(string: raw))
            #expect(MeetingLink.validated(url) == nil, "Expected \(raw) to be rejected")
        }
    }

    @Test func zoomClientLinksPassTheirQueryToZoom() throws {
        for raw in ["zoommtg://zoom.us/join?action=join&confno=123&pwd=abc", "zoommtg://zoom.us?action=join&confno=123"] {
            let url = try #require(URL(string: raw))
            #expect(MeetingLink.validated(url) == url)
        }
    }

    @Test func rejectsEmbeddedAllowedURLInsideUntrustedToken() {
        #expect(MeetingLink.extract(from: "http://evil.com/?next=https://zoom.us/j/123") == nil)
        #expect(MeetingLink.extract(from: "https://evil.com/?next=https://meet.google.com/abc-defg-hij") == nil)
        #expect(MeetingLink.extract(from: "javascript:https://zoom.us/j/123") == nil)
    }

    @Test func extractsFromDelimitersInNotesAndLocation() {
        let zoom = URL(string: "https://us02web.zoom.us/j/123456789?pwd=xyz")!
        #expect(MeetingLink.extract(from: "<https://us02web.zoom.us/j/123456789?pwd=xyz>") == zoom)
        #expect(MeetingLink.extract(from: "Join (https://us02web.zoom.us/j/123456789?pwd=xyz).") == zoom)
        #expect(MeetingLink.extract(from: "<a href=\"https://us02web.zoom.us/j/123456789?pwd=xyz\">Join</a>") == zoom)
    }

    @Test func prefersURLThenLocationThenNotes() {
        let urlLink = URL(string: "https://zoom.us/j/111")!
        let locationLink = URL(string: "https://meet.google.com/aaa-bbbb-ccc")!
        let notesLink = URL(string: "https://teams.microsoft.com/l/meetup-join/123")!

        #expect(MeetingLink.extract(url: urlLink, location: locationLink.absoluteString, notes: notesLink.absoluteString) == urlLink)
        #expect(MeetingLink.extract(url: URL(string: "https://example.com/agenda"), location: locationLink.absoluteString, notes: notesLink.absoluteString) == locationLink)
        #expect(MeetingLink.extract(url: nil, location: "Room 4B", notes: "Join: \(notesLink.absoluteString)") == notesLink)
        #expect(MeetingLink.extract(url: nil, location: nil, notes: nil) == nil)
    }

    @Test func boundsTextScanningToSixteenThousandThreeHundredEightyFourScalars() {
        let padding = String(repeating: "a", count: MeetingLink.maxScanScalars)
        let buried = padding + " https://zoom.us/j/123456789"
        #expect(MeetingLink.extract(from: buried) == nil)

        let withinLimit = String(repeating: "a", count: 1_000) + " https://zoom.us/j/123456789"
        #expect(MeetingLink.extract(from: withinLimit) == URL(string: "https://zoom.us/j/123456789"))
    }

    @Test func rejectsControlAndBiDiCharactersInAuthorityViaURLComponents() {
        for unsafe in ["\u{0007}", "\u{202E}", "\u{200F}", "\u{2066}"] {
            var components = URLComponents()
            components.scheme = "https"
            components.host = "zoom.us\(unsafe)"
            components.path = "/j/123456789"
            if let url = components.url {
                #expect(MeetingLink.validated(url) == nil)
            }
        }
    }

    @MainActor
    @Test func meetingLinkOpenerValidatesBeforeOpeningAndHandlesErrors() throws {
        var opened: [URL] = []
        let untrusted = try #require(URL(string: "https://example.com/evil"))
        let rejected = MeetingLinkOpener.open(untrusted) { url, _ in
            opened.append(url)
        }
        #expect(!rejected)
        #expect(opened.isEmpty)

        let trusted = try #require(URL(string: "https://zoom.us/j/81234567890"))
        let accepted = MeetingLinkOpener.open(trusted) { url, done in
            opened.append(url)
            done(nil)
        }
        #expect(accepted)
        #expect(opened == [trusted])

        let failedOpen = MeetingLinkOpener.open(trusted) { url, done in
            opened.append(url)
            done(NSError(domain: "TestDomain", code: 42))
        }
        #expect(failedOpen)
        #expect(opened == [trusted, trusted])
    }

    @Test func venueLabelMapsAllSupportedProvidersAndRejectsExcludedSubdomains() throws {
        let supported: [(String, String)] = [
            ("zoommtg://zoom.us/join?confno=81234567890", "Zoom"),
            ("https://zoom.us/j/81234567890", "Zoom"),
            ("https://us02web.zoom.us/j/81234567890", "Zoom"),
            ("https://company.zoom.com/my/standup", "Zoom"),
            ("https://acme.zoomgov.com/j/99887766", "Zoom"),
            ("https://meet.google.com/abc-defg-hij", "Google Meet"),
            ("https://teams.microsoft.com/l/meetup-join/123", "Teams"),
            ("https://teams.live.com/meet/938123456", "Teams"),
            ("https://gov.teams.microsoft.us/l/meetup-join/456", "Teams"),
            ("https://acme.webex.com/meet/alice", "Webex"),
            ("https://webex.com/meet/bob", "Webex"),
            ("https://facetime.apple.com/join/abc", "FaceTime"),
            ("facetime://alice@example.com", "FaceTime"),
            ("facetime-audio://+15551234567", "FaceTime"),
            ("https://call.whatsapp.com/video/AbCdEf123456", "WhatsApp"),
            ("https://call.whatsapp.com/voice/AbCdEf123456", "WhatsApp"),
            ("https://call.whatsapp.com/AbCdEf123456", "WhatsApp"),
            ("https://discord.com/events/123456789012345678/987654321098765432", "Discord"),
            ("https://discord.com/channels/123456789012345678/222333444555666777", "Discord"),
            ("https://discord.com/invite/swift-community", "Discord"),
            ("https://discord.gg/AbCdEf123", "Discord"),
        ]
        for (raw, expected) in supported {
            let url = try #require(URL(string: raw))
            #expect(MeetingLink.venueLabel(for: url) == expected, "Expected \(expected) for \(raw)")
        }

        let excludedSubdomains = [
            "support", "help", "docs", "blog", "developer", "status", "explore", "marketplace", "community",
        ]
        for sub in excludedSubdomains {
            for root in ["zoom.us", "zoom.com", "zoomgov.com", "webex.com"] {
                let url = try #require(URL(string: "https://\(sub).\(root)/articles/123"))
                #expect(MeetingLink.venueLabel(for: url) == nil, "Expected nil for excluded subdomain \(url)")
            }
        }

        let unsupported = [
            "http://zoom.us/j/123",
            "https://evilzoom.us/j/123",
            "https://zoom.us.evil.com/j/123",
            "https://evil.com%2F.zoom.us/j/123",
            "https://sub.meet.google.com/abc-defg-hij",
            "https://fake.facetime.apple.com/join/abc",
            "https://example.com/meeting",
            "mailto:alice@example.com",
            "https://discord.com/blog/test",
            "https://call.whatsapp.com/",
            "https://wa.me/123",
            "https://discord.gg/",
        ]
        for raw in unsupported {
            let url = try #require(URL(string: raw))
            #expect(MeetingLink.venueLabel(for: url) == nil, "Expected nil for unsupported URL \(raw)")
        }
    }
}
