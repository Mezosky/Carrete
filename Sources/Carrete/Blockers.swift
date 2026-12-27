import Foundation
import WebKit

/// Reglas de bloqueo de contenido de WebKit (las mismas que usa un bloqueador de Safari).
///
/// - `player`: lista blanca para el player de Dailymotion. Se bloquea todo lo que no sea
///   dailymotion.com / dmcdn.net / dm-event.net, o sea el SDK de anuncios (Google IMA),
///   las subastas y los píxeles de terceros. El manifiesto y los segmentos de video pasan.
/// - `web`: lista negra de redes de anuncios para páginas de otros sitios.
///
/// Nota: el motor de expresiones de WebKit no acepta "|", por eso hay una regla por dominio.
struct Blockers {
    var player: WKContentRuleList?
    var web: WKContentRuleList?

    @MainActor
    static func compile() async -> Blockers {
        let player = await compile(identifier: "carrete.player.v1", rules: playerRules)
        let web = await compile(identifier: "carrete.web.v1", rules: webRules)
        return Blockers(player: player, web: web)
    }

    // MARK: Reglas

    private static let contentHosts = ["dailymotion.com", "dmcdn.net", "dm-event.net"]

    /// Hosts de anuncios que viven dentro de dailymotion.com.
    private static let firstPartyAdFilters = [
        "^https?://dmads\\.dailymotion\\.com[/:]",
        "^https?://dmxleo\\.dailymotion\\.com/cookiesync"
    ]

    private static let adDomains = [
        // Google
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "imasdk.googleapis.com", "adtrafficquality.google", "googletagservices.com",
        // Dailymotion ad exchange (ojo: dmxleo.dailymotion.com sirve el manifiesto y NO va aquí)
        "dmxleo.com",
        // Subastas y SSPs vistos en dailymotion.com
        "adnxs.com", "pubmatic.com", "rubiconproject.com", "criteo.com", "criteo.net",
        "3lift.com", "openx.net", "smartadserver.com", "adform.net", "4dex.io",
        "pbstck.com", "privacymanager.io", "media.net", "adsrvr.org", "bidswitch.net",
        "lijit.com", "360yield.com", "smaato.net", "inmobi.com", "tribalfusion.com",
        "bidr.io", "stackadapt.com", "a-mo.net", "bids.ws", "iionads.com",
        "servenobid.com", "trustx.org", "receptivity.io", "creativecdn.com",
        "admanmedia.com", "admatic.de", "ingage.tech", "kueezrtb.com", "nexx360.io",
        "nextmillmedia.com", "eskimi.com", "presage.io", "onetag-sys.com",
        "loopmertb.com", "marphezis.com", "vrtcal.com", "seedtag.com", "cpmstar.com",
        "33across.com", "smilewanted.com", "everesttech.net", "1rx.io", "hubvisor.io",
        // Comunes en otros sitios
        "amazon-adsystem.com", "taboola.com", "outbrain.com", "teads.tv", "moatads.com",
        "adsafeprotected.com", "casalemedia.com", "sharethrough.com", "yieldmo.com",
        "gumgum.com", "indexww.com", "spotxchange.com", "springserve.com", "fwmrm.net",
        "scorecardresearch.com", "quantserve.com"
    ]

    private static func hostFilter(_ domain: String) -> String {
        "^https?://([^/?#]*\\.)?" + NSRegularExpression.escapedPattern(for: domain) + "[/:]"
    }

    private static func rule(_ filter: String, _ action: String) -> [String: Any] {
        ["trigger": ["url-filter": filter], "action": ["type": action]]
    }

    private static var playerRules: [[String: Any]] {
        var rules: [[String: Any]] = [
            rule("^https?://", "block"),
            rule("^wss?://", "block")
        ]
        rules += contentHosts.map { rule(hostFilter($0), "ignore-previous-rules") }
        rules += firstPartyAdFilters.map { rule($0, "block") }
        return rules
    }

    private static var webRules: [[String: Any]] {
        adDomains.map { rule(hostFilter($0), "block") } + firstPartyAdFilters.map { rule($0, "block") }
    }

    // MARK: Compilación

    @MainActor
    private static func compile(identifier: String, rules: [[String: Any]]) async -> WKContentRuleList? {
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8),
              let store = WKContentRuleListStore.default() else { return nil }

        return await withCheckedContinuation { (continuation: CheckedContinuation<WKContentRuleList?, Never>) in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
                if let error {
                    NSLog("Carrete: no se pudieron compilar las reglas %@: %@", identifier, String(describing: error))
                }
                continuation.resume(returning: list)
            }
        }
    }
}
