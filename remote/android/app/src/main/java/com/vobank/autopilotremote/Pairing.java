package com.vobank.autopilotremote;

import java.net.URI;
import java.net.URISyntaxException;
import java.util.Locale;
import java.util.regex.Pattern;

/** Pure helpers for pairing links (no Android types, so they are unit-testable on the JVM). */
final class Pairing {
    private static final Pattern TOKEN = Pattern.compile("[A-Za-z0-9_-]{32,128}");

    private Pairing() {
    }

    /** "scheme://host[:port]" of an http(s) URL without credentials, or null. */
    static String origin(String url) {
        if (url == null) {
            return null;
        }
        try {
            URI u = new URI(url.trim());
            String scheme = u.getScheme() == null ? "" : u.getScheme().toLowerCase(Locale.ROOT);
            String host = u.getHost();
            if (!(scheme.equals("http") || scheme.equals("https")) || host == null || host.isEmpty()
                    || u.getRawUserInfo() != null) {
                return null;
            }
            host = host.toLowerCase(Locale.ROOT);
            int port = u.getPort();
            boolean defaultPort = port == -1 || (scheme.equals("http") && port == 80) || (scheme.equals("https") && port == 443);
            return scheme + "://" + host + (defaultPort ? "" : ":" + port);
        } catch (URISyntaxException e) {
            return null;
        }
    }

    /** "host[:port]" of an origin, for showing to the user. */
    static String hostOf(String origin) {
        int i = origin.indexOf("://");
        return i < 0 ? origin : origin.substring(i + 3);
    }

    /** The relay's own page with the pairing fragment: "<origin>/#pair=<token>", or null if either part is invalid. */
    static String wakePageUrl(String origin, String token) {
        String o = origin(origin);
        return o == null || !validToken(token) ? null : o + "/#pair=" + token;
    }

    static boolean validToken(String token) {
        return token != null && TOKEN.matcher(token).matches();
    }
}
