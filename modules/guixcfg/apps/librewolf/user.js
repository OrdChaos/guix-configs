// LibreWolf Japan spoofing profile (declarative; applied on every launch by
// the librewolf-jp wrapper, which copies this file into the fixed profile).
//
// Target: the geolocation of IP 64.83.51.235 (Tokyo, JP —
// 35.6170, 139.7486, Asia/Tokyo).

// Accept-Language header: Japanese first (what websites see).
user_pref("intl.accept_languages", "ja-JP,ja,en-US,en");

// Timezone: report Asia/Tokyo.  RFP's JSDateTimeUTC spoof hardcodes UTC, so
// switch to the granular fingerprinting protection instead and exclude only
// the date/time target; the wrapper exports TZ=Asia/Tokyo so the browser
// reports JST.
user_pref("privacy.resistFingerprinting", false);
user_pref("privacy.fingerprintingProtection", true);
user_pref("privacy.fingerprintingProtection.overrides", "+AllTargets,-JSDateTimeUTC");

// Geolocation: Tokyo, via a static data-URL provider (GeoClue disabled so the
// answer does not depend on the host's location services).
user_pref("geo.enabled", true);
user_pref("geo.provider.use_geoclue", false);
user_pref("geo.provider.network.url", 'data:application/json,{"location":{"lat":35.617,"lng":139.7486},"accuracy":1000}');
user_pref("permissions.default.geo", 1);

// No IPv6: switch off AAAA name lookups so connections stay IPv4-only.
user_pref("network.dns.disableIPv6", true);

// No WebRTC: it enumerates the host's network interfaces (including the
// global IPv6 address) and reports the public address via STUN, bypassing
// both DNS and the proxy.  network.dns.disableIPv6 does not cover it, so
// disable RTCPeerConnection entirely.  Trade-off: WebRTC video calls and
// screen sharing will not work.
user_pref("media.peerconnection.enabled", false);
