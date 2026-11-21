package com.vobank.autopilotremote;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * A thin shell around the autopilot-remote web app served by the user's own computer.
 *
 * Pairing: the QR code on the computer encodes {@code autopilotremote://pair?url=<origin>&token=<token>}.
 * The app remembers the origin and opens {@code <origin>/#pair=<token>}; the web app keeps the token.
 * The WebView only ever shows that origin and the bundled local pages; any other link opens in the browser.
 * There is no JavaScript bridge into the app.
 */
public class MainActivity extends Activity {
    private static final String PREFS = "autopilot-remote";
    private static final String KEY_ORIGIN = "origin";
    private static final String LOCAL = "file:///android_asset/local.html";

    private WebView web;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        web = new WebView(this);
        setContentView(web);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);           // the web app keeps its token in localStorage
        s.setAllowFileAccess(false);            // bundled pages come from android_asset, which this does not affect
        s.setAllowContentAccess(false);
        s.setGeolocationEnabled(false);
        s.setSupportMultipleWindows(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.setWebViewClient(new Client());
        if (savedInstanceState != null) {
            web.restoreState(savedInstanceState);
        } else if (!handlePairing(getIntent().getData())) {
            loadHome();
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handlePairing(intent.getData());
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        web.saveState(outState);
    }

    @Override
    public void onBackPressed() {
        if (web.canGoBack()) {
            web.goBack();
        } else {
            super.onBackPressed();
        }
    }

    private SharedPreferences prefs() {
        return getSharedPreferences(PREFS, MODE_PRIVATE);
    }

    private String savedOrigin() {
        return prefs().getString(KEY_ORIGIN, null);
    }

    private void loadHome() {
        String origin = savedOrigin();
        if (origin == null) {
            web.loadUrl(LOCAL + "#welcome");
        } else {
            web.loadUrl(origin + "/");
        }
    }

    /** Handles autopilotremote://pair?url=...&token=... ; returns false if the URI is not a pairing link. */
    private boolean handlePairing(Uri uri) {
        if (uri == null || !"autopilotremote".equals(uri.getScheme()) || !"pair".equals(uri.getHost())) {
            return false;
        }
        String origin = Pairing.origin(uri.getQueryParameter("url"));
        String token = uri.getQueryParameter("token");
        if (origin == null || !Pairing.validToken(token)) {
            web.loadUrl(LOCAL + "#bad");
            return true;
        }
        String current = savedOrigin();
        if (current == null || current.equals(origin)) {
            pairWith(origin, token);
        } else {
            // Any web page or app can fire autopilotremote://pair: never switch computers silently.
            new AlertDialog.Builder(this)
                    .setTitle(R.string.switch_title)
                    .setMessage(getString(R.string.switch_message, Pairing.hostOf(origin), Pairing.hostOf(current)))
                    .setPositiveButton(R.string.switch_yes, (d, w) -> pairWith(origin, token))
                    .setNegativeButton(R.string.switch_no, (d, w) -> loadHome())
                    .setCancelable(false)
                    .show();
        }
        return true;
    }

    private void pairWith(String origin, String token) {
        prefs().edit().putString(KEY_ORIGIN, origin).apply();
        web.clearHistory();
        web.loadUrl(origin + "/#pair=" + token);
    }

    private void openOutside(Uri uri) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, uri));
        } catch (ActivityNotFoundException ignored) {
            // nothing can open it: stay where we are
        }
    }

    private final class Client extends WebViewClient {
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri uri = request.getUrl();
            String scheme = uri.getScheme();
            if ("autopilotremote".equals(scheme)) {
                String action = uri.getHost();
                if ("pair".equals(action)) {
                    handlePairing(uri);
                } else if ("retry".equals(action)) {
                    loadHome();
                } else if ("forget".equals(action)) {
                    prefs().edit().remove(KEY_ORIGIN).apply();
                    web.clearHistory();
                    web.loadUrl(LOCAL + "#welcome");
                }
                return true;
            }
            String origin = savedOrigin();
            if (origin != null && origin.equals(Pairing.origin(uri.toString()))) {
                return false;   // the paired server: stay in the app
            }
            if (uri.toString().startsWith(LOCAL)) {
                return false;
            }
            openOutside(uri);
            return true;
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (request.isForMainFrame() && !request.getUrl().toString().startsWith(LOCAL)) {
                view.loadUrl(LOCAL + "#offline");
            }
        }
    }
}
