// @contract
// Owned state:    none (stateless JS templates and script builders)
// Inputs/Events:  build_http_bridge_script*, DESKTOP_*_JS constants
// Forbidden:      blocking I/O, locking BridgeEngine state, UI dependencies
// Log tag:        [bridge.js_transport]
// Targeted test:  node scripts/test-desktop-webview-bridge.mjs

use super::*;

pub(super) const FORUM_DOCUMENT: &str = include_str!("../../../../composeApp/src/androidMain/assets/visible-forum-page.js");
/// Read-only isolated-world probe for Desktop `SiteWindow::Verification` (`!needs_user`).
/// Confirms a committed Discourse origin document as soon as `#data-preloaded` or
/// `[data-discourse-setup]` appears in the DOM (~100-300ms after HTTP 200 commit),
/// without waiting seconds for `DOMContentLoaded` (`<script defer>` bundles) or `window.onload`
/// (avatars/images). A rendered forum can retain an idle widget host after verification.
pub(crate) const DESKTOP_VERIFY_PAGE_PROBE_JS: &str = r#"(function inspectDesktopVerificationDocument(doc, inspectIdentity) {
    if (location.origin !== 'https://linux.do') return {};
    const interstitial = Boolean(doc.querySelector('#challenge-running, #challenge-stage, #challenge-form')) ||
        /^(Just a moment|请稍候|Attention Required!?|Security Check)(?:\.{3}|…|\s*\|\s*Cloudflare)?$/i.test((doc.title || '').trim());
    if (interstitial) return { challenge: true, reason: 'interstitial' };
    const preload = doc.getElementById('data-preloaded');
    const hasPreload = Boolean(preload || doc.querySelector('[data-discourse-setup]'));
    const guest = Boolean(preload && inspectIdentity && inspectIdentity(doc, false, false, true).guest);
    const renderedForum = Boolean(doc.querySelector('.d-header') && (
        doc.querySelector('#main-outlet .topic-list, #main-outlet #topic, #main-outlet .category-list, #main-outlet .categories-list, #main-outlet .about-page, #main-outlet .navigation-container, #main-outlet .list-container') ||
        (hasPreload && doc.querySelector('#main-outlet'))
    ));
    const widgetSelector = '.cf-turnstile, iframe[src^="https://challenges.cloudflare.com/"]';
    if (doc.querySelector(widgetSelector)) {
        // The forum embeds a site-wide/background Turnstile widget or 0x0 iframe on normal HTTP 200 pages.
        // Treat hidden, opacity-0, or zero/tiny-dimension Turnstile nodes as passive so a passed forum
        // document never stalls in `widget` for 300s, while visible interactive widgets still prompt the user.
        const view = doc.defaultView;
        const hidden = node => {
            if (node.closest('[hidden]')) return true;
            if (!view) return false;
            const style = view.getComputedStyle(node);
            if (style.visibility === 'hidden' || style.visibility === 'collapse' || style.opacity === '0') return true;
            for (let el = node; el; el = el.parentElement) {
                const s = view.getComputedStyle(el);
                if (s.display === 'none' || s.visibility === 'hidden' || s.opacity === '0') return true;
            }
            return false;
        };
        const isVisiblySized = node => {
            const rect = node.getBoundingClientRect();
            return rect.width > 2 && rect.height > 2;
        };
        const passive = node => {
            if (hidden(node) || !isVisiblySized(node)) return true;
            if (node.matches('.cf-turnstile')) {
                if (!node.shadowRoot && Array.from(node.children).every(child => child.matches('input[type="hidden"]') || hidden(child))) {
                    return true;
                }
                const rect = node.getBoundingClientRect();
                if (rect.height === 0 || rect.width === 0) return true;
            }
            return false;
        };
        const nodes = Array.from(doc.querySelectorAll(widgetSelector));
        const allPassive = nodes.every(passive);
        if (renderedForum && allPassive) {
            return { forum: true, guest, hasPreload, reason: 'forum_with_idle_widget' };
        }
        if (hasPreload && !renderedForum && allPassive) {
            // Normal Discourse HTML is still hydrating `.d-header` / `#main-outlet`; wait instead of popping the modal early.
            return { forum: false, guest, hasPreload, reason: 'awaiting_forum' };
        }
        return { challenge: true, guest, hasPreload, reason: 'widget' };
    }
    if (location.pathname === '/challenge') {
        const navigation = performance.getEntriesByType('navigation')[0];
        if (navigation?.responseStatus === 404 && new URL(navigation.name).pathname === '/challenge')
            return { origin404: true };
    }
    return { forum: Boolean(hasPreload || renderedForum), guest, hasPreload };
})"#;

/// Stops Discourse's internal MessageBus on hidden bridge pages immediately and re-checks for 12s
/// in case deferred Ember bundles boot after initial DOM ready. Never runs on `/challenge`.
pub(super) const QUIET_DISCOURSE_MESSAGE_BUS_JS: &str = r#"try {
    const __stopBus = () => {
        try {
            if (window.MessageBus && typeof window.MessageBus.stop === 'function') {
                window.MessageBus.stop();
                if (Array.isArray(window.MessageBus.callbacks)) window.MessageBus.callbacks.length = 0;
            }
        } catch (_) {}
    };
    __stopBus();
    if (!window.__lindoBusQuietInstalled) {
        window.__lindoBusQuietInstalled = true;
        let __ticks = 0;
        const __t = setInterval(() => {
            __stopBus();
            if (++__ticks >= 8) { clearInterval(__t); window.__lindoBusQuietInstalled = false; }
        }, 1500);
    }
} catch (_) {}"#;

/// Neutralizes a settled, hidden `https://linux.do` bridge document so the Discourse Ember SPA,
/// `common_theme_138` infinite CSS animations, animated GIF/WebP avatars (`ImageDecoder` threads),
/// and WebRTC/Audio/MessageBus loops cannot spin CPU or hold hundreds of MB of RAM in the background.
///
/// Safety invariants:
/// - ONLY runs on `https://linux.do` (`location.origin === 'https://linux.do'` && `location.hostname === 'linux.do'`).
/// - NEVER runs on `/challenge`, `/login`, or `/session/otp/` paths, nor on any active Cloudflare challenge DOM/title.
/// - Preserves `location.origin`, cookies, `sessionStorage`, `<meta name="csrf-token">`, and `window.__lindoCsrf`
///   (caching `<meta name="csrf-token">` onto `window.__lindoCsrf` when allowed), and marks the bare document with
///   `<meta name="lindo-bridge-document" content="1">` so subsequent `origin_ready` probes recognize it cleanly.
pub(crate) const NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS: &str = r#"try {
    const __isProtectedBridgeDoc = () => {
        if (location.origin !== 'https://linux.do' || location.hostname !== 'linux.do') return true;
        const __p = (location.pathname || '').toLowerCase();
        if (/^\/(?:challenge|login|session\/otp)(?:\/|$)/.test(__p)) return true;
        if (document.querySelector('#challenge-running, #challenge-stage, #challenge-form, .cf-turnstile, iframe[src^="https://challenges.cloudflare.com/"]')) return true;
        if (/^(Just a moment|请稍候|Attention Required!?|Security Check)(?:\.{3}|…|\s*\|\s*Cloudflare)?$/i.test((document.title || '').trim())) return true;
        return false;
    };
    if (!__isProtectedBridgeDoc()) {
        try {
            const __csrfVal = document.querySelector('meta[name="csrf-token"]')?.content || '';
            if (__csrfVal && !window.__lindoIgnoreDomCsrf && !window.__lindoCsrf) {
                window.__lindoCsrf = __csrfVal;
            }
        } catch (_) {}
        try { window.stop(); } catch (_) {}
        const __neutralizeBridgeDoc = () => {
            if (__isProtectedBridgeDoc()) return false;
            try {
                if (window.MessageBus && typeof window.MessageBus.stop === 'function') {
                    window.MessageBus.stop();
                    if (Array.isArray(window.MessageBus.callbacks)) window.MessageBus.callbacks.length = 0;
                }
            } catch (_) {}
            try {
                if (typeof document.getAnimations === 'function') {
                    document.getAnimations().forEach((a) => { try { a.cancel(); } catch (_) {} });
                }
            } catch (_) {}
            try {
                document.querySelectorAll('video, audio').forEach((m) => {
                    try {
                        if (typeof m.pause === 'function') m.pause();
                        if (m.srcObject && typeof m.srcObject.getTracks === 'function') {
                            m.srcObject.getTracks().forEach((t) => { try { t.stop(); } catch (_) {} });
                        }
                        m.srcObject = null;
                        m.removeAttribute('src');
                        if (typeof m.load === 'function') m.load();
                    } catch (_) {}
                });
            } catch (_) {}
            try {
                document.querySelectorAll('style:not(#__lindo_bridge_quiet), link[rel="stylesheet"], link[rel="preload"], link[rel="modulepreload"], img, picture, video, audio, iframe, svg, script, canvas').forEach((el) => {
                    try {
                        if (el.tagName === 'IMG') {
                            el.removeAttribute('src');
                            el.removeAttribute('srcset');
                        } else if (el.tagName === 'IFRAME') {
                            el.src = 'about:blank';
                        } else if (el.tagName === 'LINK') {
                            el.disabled = true;
                        }
                        el.remove();
                    } catch (_) {}
                });
            } catch (_) {}
            try {
                if (document.body) {
                    document.body.replaceChildren();
                    document.body.removeAttribute('style');
                }
                if (document.documentElement) {
                    document.documentElement.removeAttribute('style');
                }
            } catch (_) {}
            try {
                const __head = document.head || document.documentElement;
                if (__head) {
                    if (!document.querySelector('meta[name="lindo-bridge-document"]')) {
                        const __meta = document.createElement('meta');
                        __meta.setAttribute('name', 'lindo-bridge-document');
                        __meta.setAttribute('content', '1');
                        __head.appendChild(__meta);
                    }
                    if (!document.getElementById('__lindo_bridge_quiet')) {
                        const __style = document.createElement('style');
                        __style.id = '__lindo_bridge_quiet';
                        __style.textContent = '*{animation:none!important;transition:none!important;}';
                        __head.appendChild(__style);
                    }
                }
            } catch (_) {}
            return true;
        };
        __neutralizeBridgeDoc();
        if (!window.__lindoBusQuietInstalled) {
            window.__lindoBusQuietInstalled = true;
            let __ticks = 0;
            const __t = setInterval(() => {
                if (!__neutralizeBridgeDoc() || ++__ticks >= 4) {
                    clearInterval(__t);
                    window.__lindoBusQuietInstalled = false;
                }
            }, 1500);
        }
    }
} catch (_) {}"#;


pub(crate) const DESKTOP_HTTP_BRIDGE_TEMPLATE_JS: &str = r#"(() => new Promise((resolve) => {
    const c = __LINDO_CFG_JSON__;
    const hardCapMs = Math.max(3000, Number(c.hardCapMs) || 22000);
    const deadlineMs = Date.now() + hardCapMs;
    let settled = false;
    let phase = 'init';
    let localTimerFired = false;
    let responseStatus = null;
    const activeControllers = new Set();
    const reqKey = (typeof c.reqKey === 'string' && c.reqKey.length > 0)
        ? c.reqKey
        : ('r_' + Date.now() + '_' + Math.random().toString(36).slice(2, 8));
    window.__lindoCoreActiveHttp = window.__lindoCoreActiveHttp || Object.create(null);
    window.__lindoCoreCancelledHttp = window.__lindoCoreCancelledHttp || Object.create(null);
    window.__lindoCoreCancelledKeys = window.__lindoCoreCancelledKeys || [];
    if (!window.__lindoCoreCancelHttp) {
        window.__lindoCoreCancelHttp = function(k) {
            try {
                if (typeof k === 'string' && k.length > 0) {
                    if (!window.__lindoCoreCancelledHttp[k]) {
                        window.__lindoCoreCancelledHttp[k] = 1;
                        window.__lindoCoreCancelledKeys.push(k);
                        while (window.__lindoCoreCancelledKeys.length > 128) {
                            const oldK = window.__lindoCoreCancelledKeys.shift();
                            if (oldK) delete window.__lindoCoreCancelledHttp[oldK];
                        }
                    }
                    const ac = window.__lindoCoreActiveHttp && window.__lindoCoreActiveHttp[k];
                    if (ac) { delete window.__lindoCoreActiveHttp[k]; ac.abort(); }
                }
            } catch (_) {}
        };
    }
    const isCancelledNow = () => Boolean(window.__lindoCoreCancelledHttp && window.__lindoCoreCancelledHttp[reqKey]);
    const finish = (payload) => {
        if (settled) return;
        settled = true;
        clearTimeout(hardTimer);
        try { if (window.__lindoCoreActiveHttp) delete window.__lindoCoreActiveHttp[reqKey]; } catch (_) {}
        try { if (window.__lindoCoreCancelledHttp) delete window.__lindoCoreCancelledHttp[reqKey]; } catch (_) {}
        resolve(payload);
    };
    const makeScopedSignal = (capMs) => {
        const remain = Math.max(400, deadlineMs - Date.now() - 150);
        const effMs = Math.max(400, Math.min(Number(capMs) || 10000, remain));
        const ctrl = new AbortController();
        activeControllers.add(ctrl);
        const t = setTimeout(() => {
            localTimerFired = true;
            try { ctrl.abort(); } catch (_) {}
        }, effMs);
        return {
            ctrl,
            cleanup: () => {
                clearTimeout(t);
                activeControllers.delete(ctrl);
            }
        };
    };
    let targetDispatched = false;
    const hardTimer = setTimeout(() => {
        for (const ctrl of Array.from(activeControllers)) {
            try { ctrl.abort(); } catch (_) {}
        }
        activeControllers.clear();
        let originLostNow = false;
        try { originLostNow = location.origin !== 'https://linux.do'; } catch (_) { originLostNow = true; }
        finish({
            netErr: 'bridge_js_hard_timeout:' + phase + ':' + hardCapMs + 'ms',
            originLost: originLostNow,
            phase, responseStatus, targetDispatched, timedOut: true
        });
    }, hardCapMs);

    (async () => {
        try {
            if (location.origin !== 'https://linux.do') {
                return finish({ originLost: true, phase });
            }
            const owner = (typeof c.csrfOwner === 'string' && c.csrfOwner.length > 0) ? c.csrfOwner : '__anon__';
            const hadPriorOwner = typeof window.__lindoCsrfOwner === 'string' && window.__lindoCsrfOwner.length > 0;
            if (hadPriorOwner && window.__lindoCsrfOwner !== owner) {
                window.__lindoCsrf = null;
                window.__lindoIgnoreDomCsrf = true;
                window.__lindoCsrfCooldownUntil = 0;
            }
            window.__lindoCsrfOwner = owner;

            const write = !['GET', 'HEAD'].includes(c.method);
            const isOtp = c.url.indexOf('/session/otp/') !== -1;
            const reqTimeoutMs = Number(c.reqTimeoutMs) || (write ? 15000 : 12000);
            const csrfTimeoutMs = Number(c.csrfTimeoutMs) || 8000;
            const retryTimeoutMs = Number(c.retryTimeoutMs) || 10000;
            const reqReferrer = c.referrer || 'https://linux.do/';
            const readResetHdr = (hdrs) =>
                hdrs.get('x-ratelimit-reset') || hdrs.get('ratelimit-reset') || hdrs.get('x-rate-limit-reset');

            async function fetchFreshCsrf(bypassCooldown) {
                const nowMs = Date.now();
                if (!bypassCooldown && window.__lindoCsrfCooldownUntil && nowMs < window.__lindoCsrfCooldownUntil) {
                    return { err: { status: 429, body: '{"errors":["会话凭证刷新冷却中，请稍候再试"]}', localCooldown: true } };
                }
                if (window.__lindoCsrfPromise) {
                    // Each waiter sees the same failure, but there was only one HTTP exchange.
                    phase = 'csrf_shared';
                    const shared = await window.__lindoCsrfPromise;
                    return shared.err ? { err: { ...shared.err, sharedCsrf: true } } : shared;
                }
                window.__lindoCsrfPromise = (async () => {
                    const sig = makeScopedSignal(csrfTimeoutMs);
                    try {
                        const cr = await fetch('/session/csrf.json', {
                            credentials: 'include',
                            cache: 'no-store',
                            referrer: reqReferrer,
                            referrerPolicy: 'strict-origin-when-cross-origin',
                            headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'X-Requested-With': 'XMLHttpRequest', 'Discourse-Present': 'true' },
                            signal: sig.ctrl.signal
                        });
                        phase = 'csrf_body';
                        if (!cr.ok) {
                            const csrfErrBody = await cr.text();
                            const csrfCfHdr = cr.headers.get('cf-mitigated') || '';
                            const csrfIsChallenge = csrfCfHdr.toLowerCase().indexOf('challenge') !== -1 ||
                                /just a moment|cf-turnstile|_cf_chl_opt|challenge-platform/i.test(csrfErrBody);
                            // Only arm the 30s local CSRF cooldown on non-challenge 429/403/503 rate/access blocks;
                            // never lock out all writes for 30s on recoverable Cloudflare challenges or network drops.
                            if (!csrfIsChallenge && (cr.status === 429 || cr.status === 403 || cr.status === 503)) {
                                window.__lindoCsrfCooldownUntil = Date.now() + 30000;
                            }
                            return {
                                err: {
                                    status: cr.status,
                                    body: csrfErrBody,
                                    retryAfter: cr.headers.get('Retry-After'),
                                    rateLimitReset: readResetHdr(cr.headers),
                                    challenge: csrfCfHdr || null,
                                    cfRay: cr.headers.get('cf-ray'),
                                    contentType: cr.headers.get('content-type')
                                }
                            };
                        }
                        const tok = (await cr.json()).csrf;
                        if (tok) {
                            window.__lindoCsrf = tok;
                            window.__lindoCsrfCooldownUntil = 0;
                        }
                        return { token: tok };
                    } catch (e) {
                        throw e;
                    } finally {
                        sig.cleanup();
                        window.__lindoCsrfPromise = null;
                    }
                })();
                return await window.__lindoCsrfPromise;
            }

            const hasUserApiKey = Object.keys(c.headers || {}).some((k) => k.toLowerCase() === 'user-api-key' && String(c.headers[k] || '').trim().length > 0);
            if (isCancelledNow()) {
                return finish({ netErr: 'aborted', phase: 'cancelled_before_dispatch', targetDispatched: false });
            }
            if (write && !hasUserApiKey) {
                phase = 'csrf';
                let token = isOtp
                    ? null
                    : (window.__lindoCsrf || (!window.__lindoIgnoreDomCsrf && document.querySelector('meta[name="csrf-token"]')?.content));
                if (!token) {
                    // Register a per-caller AbortController while awaiting shared CSRF so cancelling
                    // this write aborts immediately without poisoning other waiters' shared CSRF fetch
                    // and NEVER dispatches a ghost POST once CSRF resolves.
                    const csrfWaitCtrl = new AbortController();
                    window.__lindoCoreActiveHttp[reqKey] = csrfWaitCtrl;
                    const fc = await new Promise((resCsrf, rejCsrf) => {
                        if (isCancelledNow() || csrfWaitCtrl.signal.aborted) {
                            return resCsrf({ cancelled: true });
                        }
                        const onAbort = () => resCsrf({ cancelled: true });
                        csrfWaitCtrl.signal.addEventListener('abort', onAbort, { once: true });
                        fetchFreshCsrf(false).then(
                            (v) => { csrfWaitCtrl.signal.removeEventListener('abort', onAbort); resCsrf(v); },
                            (e) => { csrfWaitCtrl.signal.removeEventListener('abort', onAbort); rejCsrf(e); }
                        );
                    });
                    if (window.__lindoCoreActiveHttp[reqKey] === csrfWaitCtrl) {
                        delete window.__lindoCoreActiveHttp[reqKey];
                    }
                    // A shared CSRF lookup may finish after this request has already timed out or been cancelled.
                    if (settled) return;
                    if (fc.cancelled || isCancelledNow() || csrfWaitCtrl.signal.aborted) {
                        return finish({ netErr: 'aborted', phase: 'csrf_cancelled', targetDispatched: false });
                    }
                    if (Date.now() >= deadlineMs) {
                        return finish({ netErr: 'deadline_before_dispatch', phase, responseStatus, timedOut: true });
                    }
                    if (fc.err) return finish({
                        ...fc.err, responseSource: fc.err.localCooldown ? 'local' : 'csrf', targetDispatched: false
                    });
                    token = fc.token;
                }
                if (!token) return finish({ responseSource: 'local', targetDispatched: false, status: 422, body: '{"errors":["会话尚未就绪，请稍后再试"]}' });
                c.headers['X-CSRF-Token'] = token;
            }

            if (isCancelledNow()) {
                return finish({ netErr: 'aborted', phase: 'cancelled_before_dispatch', targetDispatched: false });
            }
            phase = 'fetch';
            const primarySig = makeScopedSignal(reqTimeoutMs);
            window.__lindoCoreActiveHttp[reqKey] = primarySig.ctrl;
            const noStore = !!c.forceNoStore || /\/session\/(csrf|current)\.json|\/notifications|\/drafts/i.test(c.url);
            let r;
            let bodyText;
            let outStatus = 0;
            try {
                targetDispatched = true;
                r = await fetch(c.url, {
                    method: c.method,
                    headers: c.headers,
                    credentials: 'include',
                    referrer: reqReferrer,
                    referrerPolicy: 'strict-origin-when-cross-origin',
                    cache: noStore ? 'no-store' : 'default',
                    redirect: isOtp ? 'manual' : 'follow',
                    body: typeof c.rawJsonBody === 'string' ? c.rawJsonBody : (c.form ? new URLSearchParams(c.form) : undefined),
                    signal: primarySig.ctrl.signal
                });
                // WHATWG Fetch spec: `redirect: 'manual'` returns `type === 'opaqueredirect'` with
                // `status === 0` for 302 Found on `/session/otp/<token>` (carrying `Set-Cookie: _t`).
                // Map it to 302 so callers recognize OTP acceptance and sync/persist `_t`.
                outStatus = (isOtp && r && r.type === 'opaqueredirect') ? 302 : r.status;
                responseStatus = outStatus;
                phase = 'read_body';
                bodyText = (isOtp && r && r.type === 'opaqueredirect') ? '' : await r.text();
            } finally {
                primarySig.cleanup();
                try { if (window.__lindoCoreActiveHttp[reqKey] === primarySig.ctrl) delete window.__lindoCoreActiveHttp[reqKey]; } catch (_) {}
            }

            let cfHeader = r.headers.get('cf-mitigated');
            let csrfRefreshed = false;
            const isAuthOnlyReadUrl = (rawUrl) => {
                try {
                    const p = new URL(rawUrl, location.origin).pathname.toLowerCase();
                    return p === '/notifications' || p === '/notifications.json' || p.startsWith('/notifications/') ||
                        p === '/drafts' || p === '/drafts.json' || p.startsWith('/drafts/') ||
                        p === '/bookmarks' || p === '/bookmarks.json' || p.startsWith('/bookmarks/') ||
                        p.startsWith('/topics/private-messages') ||
                        p === '/chat' || p === '/chat.json' || p.startsWith('/chat/') ||
                        p.startsWith('/my/') ||
                        p === '/unread.json' || p === '/new.json' || p === '/read.json' || p === '/posted.json' ||
                        p === '/search.json' || p === '/search/query.json' || p === '/u/search/users.json' ||
                        p === '/session/current.json' ||
                        (p.startsWith('/u/') && (p.endsWith('/bookmarks.json') || p.includes('/preferences/') || p.endsWith('/emails.json')));
                } catch (_) { return false; }
            };
            if (!c.singleRead && !write && !cfHeader && (outStatus === 403 || outStatus === 401) && c.headers['Discourse-Logged-In'] && !isAuthOnlyReadUrl(c.url) && /not_logged_in|need to be logged in/i.test(bodyText)) {
                if (!isCancelledNow() && deadlineMs - Date.now() > 1200) {
                    phase = 'guest_fallback';
                    const guestHdrs = Object.assign({}, c.headers);
                    delete guestHdrs['Discourse-Logged-In'];
                    const guestSig = makeScopedSignal(retryTimeoutMs);
                    window.__lindoCoreActiveHttp[reqKey] = guestSig.ctrl;
                    try {
                        const gr = await fetch(c.url, {
                            method: c.method,
                            headers: guestHdrs,
                            credentials: 'include',
                            referrer: reqReferrer,
                            referrerPolicy: 'strict-origin-when-cross-origin',
                            cache: 'no-store',
                            signal: guestSig.ctrl.signal
                        });
                        if (gr.ok || gr.status === 429) {
                            return finish({
                                status: gr.status,
                                body: await gr.text(),
                                retryAfter: gr.headers.get('Retry-After'),
                                rateLimitReset: readResetHdr(gr.headers),
                                challenge: gr.headers.get('cf-mitigated'),
                                cfRay: gr.headers.get('cf-ray'),
                                contentType: gr.headers.get('content-type'),
                                requestId: gr.headers.get('x-request-id'),
                                discourseUser: gr.headers.get('x-discourse-username') || '',
                                loggedOutHeader: gr.headers.get('discourse-logged-out') || '',
                                hadUnauthLoggedHeader: true,
                                responseSource: 'guest', targetDispatched,
                                guestFallback: true
                            });
                        }
                    } finally {
                        guestSig.cleanup();
                        try { if (window.__lindoCoreActiveHttp[reqKey] === guestSig.ctrl) delete window.__lindoCoreActiveHttp[reqKey]; } catch (_) {}
                    }
                }
            }

            if (write && !isOtp && !cfHeader && (outStatus === 403 || outStatus === 422) && /csrf|authenticity token/i.test(bodyText)) {
                window.__lindoCsrf = null;
                window.__lindoIgnoreDomCsrf = true;
            }

            return finish({
                status: outStatus,
                body: bodyText,
                responseSource: 'target', targetDispatched,
                redirected: r.redirected,
                retryAfter: r.headers.get('Retry-After'),
                rateLimitReset: readResetHdr(r.headers),
                challenge: cfHeader,
                cfRay: r.headers.get('cf-ray'),
                contentType: r.headers.get('content-type'),
                requestId: r.headers.get('x-request-id'),
                discourseUser: r.headers.get('x-discourse-username') || '',
                loggedOutHeader: r.headers.get('discourse-logged-out') || '',
                csrfRefreshed
            });
        } catch (err) {
            let originLostNow = false;
            try { originLostNow = location.origin !== 'https://linux.do'; } catch (_) { originLostNow = true; }
            return finish({
                netErr: String((err && err.message) || err || 'Network error'),
                originLost: originLostNow, phase, responseStatus, targetDispatched, timedOut: localTimerFired
            });
        }
    })();
}))()"#;

pub(super) fn discourse_form_entries(form: &HashMap<String, String>) -> Vec<(String, &str)> {
    let mut pairs: Vec<_> = form.iter().map(|(key, value)| {
        if let Some((base, index)) = key.strip_suffix(']').and_then(|k| k.split_once('[')) {
            if matches!(
                base,
                "tags"
                    | "options"
                    | "post_ids"
                    | "short_urls"
                    | "target_usernames"
                    | "upload_ids"
                    | "uploads"
                    | "usernames"
            ) {
                if let Ok(index) = index.parse::<usize>() {
                    return (format!("{base}[]"), index, value.as_str());
                }
            }
        }
        (key.clone(), 0, value.as_str())
    }).collect();
    pairs.sort_by(|a, b| (&a.0, a.1).cmp(&(&b.0, b.1)));
    pairs.into_iter().map(|(key, _, value)| (key, value)).collect()
}

pub(super) fn split_bridge_body_payload(
    form: &Option<HashMap<String, String>>,
) -> (Option<String>, Option<Vec<(String, &str)>>) {
    let raw_json_body = form
        .as_ref()
        .filter(|m| m.len() == 1)
        .and_then(|m| m.get("__lindo_json_body__"))
        .cloned();
    let form_entries = if raw_json_body.is_some() {
        None
    } else {
        form.as_ref().map(discourse_form_entries)
    };
    (raw_json_body, form_entries)
}

pub(crate) fn build_http_bridge_script(
    url: &str,
    method: &str,
    headers: &HashMap<String, String>,
    form: &Option<HashMap<String, String>>,
    referrer: &str,
    force_no_store: bool,
    csrf_owner: &str,
    timeouts: BridgeTimeoutSpec,
    single_read: bool,
) -> String {
    build_http_bridge_script_with_req_key(
        url,
        method,
        headers,
        form,
        referrer,
        force_no_store,
        csrf_owner,
        timeouts,
        single_read,
        None,
    )
}

pub(crate) fn build_http_bridge_script_with_req_key(
    url: &str,
    method: &str,
    headers: &HashMap<String, String>,
    form: &Option<HashMap<String, String>>,
    referrer: &str,
    force_no_store: bool,
    csrf_owner: &str,
    timeouts: BridgeTimeoutSpec,
    single_read: bool,
    req_key: Option<&str>,
) -> String {
    let (raw_json_body, form_entries) = split_bridge_body_payload(form);
    let cfg = json!({
        "url": url,
        "method": method,
        "headers": headers,
        "form": form_entries,
        "rawJsonBody": raw_json_body,
        "referrer": referrer,
        "forceNoStore": force_no_store,
        "csrfOwner": csrf_owner,
        "singleRead": single_read,
        "reqKey": req_key,
        "reqTimeoutMs": timeouts.fetch_timeout_ms,
        "csrfTimeoutMs": timeouts.csrf_timeout_ms,
        "retryTimeoutMs": timeouts.retry_fetch_timeout_ms,
        "hardCapMs": timeouts.js_hard_cap_ms,
    });
    DESKTOP_HTTP_BRIDGE_TEMPLATE_JS.replacen("__LINDO_CFG_JSON__", &cfg.to_string(), 1)
}


pub fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}
