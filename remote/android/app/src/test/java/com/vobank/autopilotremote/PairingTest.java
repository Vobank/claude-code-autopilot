package com.vobank.autopilotremote;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class PairingTest {
    @Test
    public void originKeepsSchemeHostAndPort() {
        assertEquals("http://192.168.1.20:8787", Pairing.origin("http://192.168.1.20:8787"));
        assertEquals("http://192.168.1.20:8787", Pairing.origin("http://192.168.1.20:8787/#pair=abc"));
        assertEquals("https://pc.tailnet.ts.net", Pairing.origin("HTTPS://PC.tailnet.ts.net:443/x"));
        assertEquals("http://h", Pairing.origin("http://h:80/"));
    }

    @Test
    public void originRejectsOtherSchemesAndCredentials() {
        assertNull(Pairing.origin(null));
        assertNull(Pairing.origin(""));
        assertNull(Pairing.origin("javascript:alert(1)"));
        assertNull(Pairing.origin("file:///sdcard/x.html"));
        assertNull(Pairing.origin("ftp://h/"));
        assertNull(Pairing.origin("http://user:pw@h:8787/"));
        assertNull(Pairing.origin("http:///nohost"));
    }

    @Test
    public void hostOfOrigin() {
        assertEquals("192.168.1.20:8787", Pairing.hostOf("http://192.168.1.20:8787"));
        assertEquals("pc.tailnet.ts.net", Pairing.hostOf("https://pc.tailnet.ts.net"));
    }

    @Test
    public void tokenFormat() {
        assertTrue(Pairing.validToken("lwWHN26h3NKAWPEXY7IAwolYaICgnmYELKz1SyWcjV0"));
        assertFalse(Pairing.validToken(null));
        assertFalse(Pairing.validToken("short"));
        assertFalse(Pairing.validToken("x".repeat(32) + "\"><script>"));
    }

    @Test
    public void wakePageUrlCarriesTheTokenInTheFragmentOnly() {
        String token = "lwWHN26h3NKAWPEXY7IAwolYaICgnmYELKz1SyWcjV0";
        assertEquals("http://relay.local:8080/#pair=" + token, Pairing.wakePageUrl("http://relay.local:8080/x?y=1", token));
        assertNull(Pairing.wakePageUrl(null, token));
        assertNull(Pairing.wakePageUrl("javascript:alert(1)", token));
        assertNull(Pairing.wakePageUrl("http://relay.local", "short"));
        assertNull(Pairing.wakePageUrl("http://relay.local", null));
    }
}
