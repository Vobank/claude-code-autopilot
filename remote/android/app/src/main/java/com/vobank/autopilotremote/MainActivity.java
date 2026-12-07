package com.vobank.autopilotremote;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebStorage;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * Autopilot Remote for Android.
 *
 * The web app (remote/web) is bundled in the APK and runs from {@code file:///android_asset/app/}; it calls the
 * paired computer's signed API across origins. So the code that holds the pairing token never comes from the
 * network: a different machine answering at the same address (another Wi-Fi, a spoofed LAN host) can neither
 * read the token nor change the app. The token lives in this app's private WebView storage.
 *
 * Pairing: the QR code on the computer encodes {@code autopilotremote://pair?url=<origin>&token=<token>}.
 * Any web page or app can fire that link, so every pairing is confirmed by the user, showing the address.
 * Optional extra: a wake relay (vobank-wake) is paired the same way with {@code vobank-wake://pair?url=&token=},
 * confirmed by the user, stored in the same private preferences. The "Turn on PC" button only opens the relay's own
 * page (which does the signed wake itself) in the browser; nothing is signed here.
 * The WebView shows only the bundled pages; a link tapped on them opens in the browser. No JavaScript bridge.
 */
public class MainActivity extends Activity {
    private static final String PREFS = "autopilot-remote";
    private static final String KEY_ORIGIN = "origin";
    private static final String KEY_WAKE_URL = "wake_url";
    private static final String KEY_WAKE_TOKEN = "wake_token";
    private static final String ASSETS = "file:///android_asset/";
    private static final String LOCAL = ASSETS + "local.html";
    private static final String APP = ASSETS + "app/index.html";

    private WebView web;
    private boolean clearHistoryAfterLoad;   // set when switching computers: no way "back" to the old one
    // A pairing or wake link whose confirmation is on screen. A light/dark switch recreates the activity: the link is
    // kept in the saved state and its question asked again, instead of the dialog silently disappearing.
    private Uri pendingLink;
    private AlertDialog question;
    private static final String STATE_PENDING = "pendingLink";
    private static final String STATE_CLEAR_HISTORY = "clearHistoryAfterLoad";

    /**
     * Android 15 draws every app edge to edge, under the status and navigation bars and the keyboard: keep the page
     * clear of them. The window background (the app's own colour, light or dark) shows behind the bars. Older
     * versions already lay the window out between the bars, so nothing changes there.
     */
    private View fitSystemBars(WebView page) {
        FrameLayout box = new FrameLayout(this);
        box.addView(page, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT));
        if (Build.VERSION.SDK_INT >= 35) padForBars(box);
        return box;
    }

    @android.annotation.TargetApi(35)
    private static void padForBars(View box) {
        box.setOnApplyWindowInsetsListener((v, insets) -> {
            android.graphics.Insets b = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            v.setPadding(b.left, b.top, b.right, b.bottom);
            return insets;
        });
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        web = new WebView(this);
        setContentView(fitSystemBars(web));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);           // the web app keeps its token in (app-private) localStorage
        s.setAllowFileAccess(false);            // android_asset pages are not affected by this
        s.setAllowContentAccess(false);
        s.setAllowFileAccessFromFileURLs(false);
        s.setAllowUniversalAccessFromFileURLs(false);   // API calls stay subject to CORS
        s.setGeolocationEnabled(false);
        s.setSupportMultipleWindows(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.setWebViewClient(new Client());
        if (savedInstanceState == null) {
            loadHome();
            handleIntent(getIntent());
        } else {
            // Recreated (a light/dark switch): never handle the launch intent again (getIntent() is the original
            // link once more); only a question that was still on screen is asked again.
            if (web.restoreState(savedInstanceState) == null) {
                loadHome();
            }
            clearHistoryAfterLoad = savedInstanceState.getBoolean(STATE_CLEAR_HISTORY, false);
            String pending = savedInstanceState.getString(STATE_PENDING);
            if (pending != null) {
                Uri link = Uri.parse(pending);
                if (!handlePairing(link)) {
                    handleWakePairing(link);
                }
            }
        }
    }

    /** Shows one confirmation at a time and remembers its link until a button answers it. */
    private void ask(Uri link, AlertDialog.Builder dialog) {
        if (question != null) {
            question.dismiss();   // a newer link replaces an unanswered question
        }
        pendingLink = link;
        question = dialog.setCancelable(false).show();
    }

    /** Called by a dialog button: the question for this link is answered. */
    private void answered(Uri link) {
        if (pendingLink == link) {
            pendingLink = null;
        }
    }

    @Override
    protected void onDestroy() {
        if (question != null) {
            question.dismiss();   // no leaked window when the activity is recreated (light/dark switch)
        }
        if (web.getParent() instanceof android.view.ViewGroup) {
            ((android.view.ViewGroup) web.getParent()).removeView(web);
        }
        web.destroy();
        super.onDestroy();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        handleIntent(intent);
    }

    /** A pairing link is handled once: reopening the app from Recents re-delivers the old intent, ignore it. */
    private void handleIntent(Intent intent) {
        if (intent != null && (intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0) {
            if (!handlePairing(intent.getData())) {
                handleWakePairing(intent.getData());
            }
        }
        setIntent(new Intent(Intent.ACTION_MAIN));
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        web.saveState(outState);
        outState.putBoolean(STATE_CLEAR_HISTORY, clearHistoryAfterLoad);
        if (pendingLink != null) {
            outState.putString(STATE_PENDING, pendingLink.toString());
        }
    }

    @Override
    public void onBackPressed() {
        String url = web.getUrl();
        if (url != null && url.startsWith(APP)) {
            // Back first closes an open dialog on the page (the log, a confirmation); otherwise it leaves the app —
            // never stepping back into a page of a previously paired computer.
            web.evaluateJavascript(
                    "(function(){var d=document.querySelector('dialog[open]');if(d){d.close('no');return 1}return 0})()",
                    result -> {
                        if (!"1".equals(result)) {
                            finish();
                        }
                    });
        } else if (web.canGoBack()) {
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

    private String appUrl(String origin) {
        return APP + "?api=" + Uri.encode(origin) + (savedWakeUrl() != null ? "&wake=1" : "");
    }

    private String savedWakeUrl() {
        return Pairing.origin(prefs().getString(KEY_WAKE_URL, null));
    }

    /** Handles vobank-wake://pair?url=...&token=... ; returns false if the URI is not a wake relay link. */
    private boolean handleWakePairing(Uri uri) {
        if (uri == null || !"vobank-wake".equals(uri.getScheme()) || !"pair".equals(uri.getHost())) {
            return false;
        }
        String origin = Pairing.origin(uri.getQueryParameter("url"));
        String token = uri.getQueryParameter("token");
        if (origin == null || !Pairing.validToken(token)) {
            web.loadUrl(LOCAL + "#bad");
            return true;
        }
        String current = savedWakeUrl();
        String message = current == null || current.equals(origin)
                ? getString(R.string.wake_message, origin)   // the full origin: the user sees http or https
                : getString(R.string.wake_replace_message, current, origin);
        ask(uri, new AlertDialog.Builder(this)
                .setTitle(R.string.wake_title)
                .setMessage(message)
                .setPositiveButton(R.string.switch_yes, (d, w) -> {
                    answered(uri);
                    prefs().edit().putString(KEY_WAKE_URL, origin).putString(KEY_WAKE_TOKEN, token).apply();
                    if (prefs().getString(KEY_ORIGIN, null) != null) {
                        loadHome();   // keep the app page (and any draft) when a computer is paired
                    } else {
                        loadOffline();
                    }
                })
                .setNegativeButton(R.string.switch_no, (d, w) -> { answered(uri); d.dismiss(); }));
        return true;
    }

    private void loadOffline() {
        web.loadUrl(LOCAL + "?t=" + System.currentTimeMillis() + "#offline");   // a new query: a real reload, never just a hash change
    }

    private void openWakeRelay() {
        String url = Pairing.wakePageUrl(savedWakeUrl(), prefs().getString(KEY_WAKE_TOKEN, null));
        if (url != null) {
            // the relay page opens in the browser, never inside the app: an http page in this WebView could reach
            // the bundled pages, post forms Android does not report, or imitate the pairing screen
            openOutside(Uri.parse(url));
        }
    }

    private void forgetWakeRelay() {
        prefs().edit().remove(KEY_WAKE_URL).remove(KEY_WAKE_TOKEN).apply();
        clearHistoryAfterLoad = true;   // Back must not return to an app page that still offers the wake link
        loadOffline();
    }

    /** Shows the "Turn on PC" block of the offline page, only when a relay is saved (no JavaScript bridge). */
    private void showWakeBlock(WebView view) {
        String origin = savedWakeUrl();
        if (origin != null) {
            view.evaluateJavascript("(function(){var w=document.getElementById('wake');if(w){w.hidden=false;"
                    + "document.getElementById('wakeHost').textContent=" + org.json.JSONObject.quote(Pairing.hostOf(origin)) + "}})()", null);
        }
    }

    private void loadHome() {
        String origin = savedOrigin();
        web.loadUrl(origin == null ? LOCAL + "#welcome" : appUrl(origin));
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
        String message = current == null || current.equals(origin)
                ? getString(R.string.pair_message, Pairing.hostOf(origin))
                : getString(R.string.switch_message, Pairing.hostOf(origin), Pairing.hostOf(current));
        ask(uri, new AlertDialog.Builder(this)
                .setTitle(current == null || current.equals(origin) ? R.string.pair_title : R.string.switch_title)
                .setMessage(message)
                .setPositiveButton(R.string.switch_yes, (d, w) -> { answered(uri); pairWith(origin, token); })
                .setNegativeButton(R.string.switch_no, (d, w) -> { answered(uri); d.dismiss(); }));   // keep the page (and any draft)
        return true;
    }

    private void pairWith(String origin, String token) {
        prefs().edit().putString(KEY_ORIGIN, origin).apply();
        clearHistoryAfterLoad = true;
        // A fresh query value makes it a real page load even when this computer's page is already open
        // (a fragment-only change would not reload it).
        web.loadUrl(appUrl(origin) + "&p=" + Long.toString(System.nanoTime(), 36) + "#pair=" + token);
    }

    private void openOutside(Uri uri) {
        String scheme = uri.getScheme();
        if ("autopilotremote".equals(scheme) || "vobank-wake".equals(scheme)) {
            return;   // the app's own links are never bounced back to it from a page
        }
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, uri));
        } catch (RuntimeException ignored) {
            // nothing can open it, or the system refused (ActivityNotFoundException, SecurityException): stay here
        }
    }

    private final class Client extends WebViewClient {
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri uri = request.getUrl();
            String current = view.getUrl();
            boolean bundled = current != null && current.startsWith(ASSETS);
            if ("autopilotremote".equals(uri.getScheme())) {
                if (!bundled) {
                    return true;   // the relay's page (plain http) or any other origin can never fire app actions
                }
                String action = uri.getHost();
                if ("pair".equals(action)) {
                    handlePairing(uri);
                } else if ("offline".equals(action)) {
                    loadOffline();
                } else if ("wake".equals(action)) {
                    openWakeRelay();
                } else if ("wakeforget".equals(action)) {
                    forgetWakeRelay();
                } else if ("retry".equals(action)) {
                    loadHome();
                } else if ("forget".equals(action)) {
                    prefs().edit().remove(KEY_ORIGIN).apply();
                    WebStorage.getInstance().deleteAllData();   // the forgotten computer's token goes too
                    clearHistoryAfterLoad = true;
                    web.loadUrl(LOCAL + "#welcome");
                }
                return true;
            }
            if (uri.toString().startsWith(ASSETS)) {
                // the bundled pages, but only from a bundled page: the relay's page (plain http) must not open the app
                // page with an ?api= of its choice, which would send signed requests (and the stored token's work) there
                return !bundled;
            }
            if (bundled && request.hasGesture()) {
                openOutside(uri);   // a link the user tapped on a bundled page: the browser opens it
            }   // anything else, the paired computer included, never replaces the app's own code
            return true;
        }

        @Override
        public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
            // only bundled pages live in this WebView; a navigation Android did not report to
            // shouldOverrideUrlLoading (a form POST, for one) is replaced by the offline page here (the request itself
            // may already have been sent; what it returns never stays in the app)
            if (url != null && !url.startsWith(ASSETS) && !url.startsWith("about:")) {
                view.stopLoading();
                loadOffline();
            }
        }

        @Override
        public void onPageFinished(WebView view, String url) {
            if (url != null && url.startsWith(LOCAL) && (url.endsWith("#offline") || url.endsWith("#wake"))) {
                showWakeBlock(view);
            }
            if (clearHistoryAfterLoad) {   // clearHistory() only works once the new page is the current one
                clearHistoryAfterLoad = false;
                view.clearHistory();
            }
        }

    }
}
