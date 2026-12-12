(function inspectForumDocument(doc, verificationPage = false, measureWidget = false, allowEarlyForum = false) {
    if (location.origin !== 'https://linux.do') return {};
    const interstitial = Boolean(doc.querySelector('#challenge-running, #challenge-stage, #challenge-form')) ||
        /^(Just a moment|请稍候|Attention Required!?|Security Check)(?:\.{3}|…|\s*\|\s*Cloudflare)?$/i.test((doc.title || '').trim());
    if (!interstitial && !allowEarlyForum && doc === document && doc.readyState === 'loading') return {};
    const el = doc.getElementById('data-preloaded');
    const forum = Boolean(el || doc.querySelector('[data-discourse-setup]'));
    const widgetSelector = '.cf-turnstile, iframe[src^="https://challenges.cloudflare.com/"]';
    if (interstitial || (verificationPage && !forum && doc.querySelector(widgetSelector))) {
        if (!measureWidget) return {challenge:true};
        const widgetVisible = Array.from(doc.querySelectorAll(widgetSelector)).some(node => {
            const rect = node.getBoundingClientRect();
            const css = getComputedStyle(node);
            return rect.width > 0 && rect.height > 0 && css.visibility === 'visible' && css.opacity !== '0' &&
                rect.right > 0 && rect.bottom > 0 && rect.left < innerWidth && rect.top < innerHeight;
        });
        return {challenge:true, widgetVisible};
    }
    if (allowEarlyForum && !forum && doc === document && doc.readyState === 'loading') return {};
    if (measureWidget || (verificationPage && allowEarlyForum)) return {forum};
    const csrf = doc.querySelector('meta[name="csrf-token"]')?.content || '';
    let user = null, guest = false;
    if (el) {
        try {
            const data = JSON.parse((el.textContent || '').trim() || el.getAttribute('data-preloaded'));
            const value = typeof data.currentUser === 'string' ? JSON.parse(data.currentUser) : data.currentUser;
            if (value && Number(value.id) > 0 && typeof value.username === 'string' &&
                value.username.trim() && value.username !== 'linuxdo_user') user = value;
            // Site settings, CSRF and homepage metadata are present on signed-in pages too.
            const settled = doc !== document || doc.readyState !== 'loading';
            const anonymous = value === null || (value === undefined &&
                Boolean(doc.querySelector('html.anon, body > form#hidden-login-form')));
            guest = settled && anonymous &&
                !doc.querySelector('.d-header #current-user, .d-header #toggle-current-user, .d-header .header-dropdown-toggle.current-user');
        } catch (_) { /* An incomplete preload is inconclusive. */ }
    }
    return {forum, csrf, current_user:user, guest};
})
