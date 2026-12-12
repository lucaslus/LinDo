const waitFor = async (read, description, timeout = 20_000) => {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const value = read();
    if (value) return value;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(`Timed out waiting for ${description}`);
};

const button = (label) => [...document.querySelectorAll('button')]
  .find((element) => !element.disabled && element.textContent.trim().startsWith(label));
const invoke = (command, args) => window.__TAURI_INTERNALS__.invoke(command, args);
const request = (headers = null) => invoke('site_request', {
  url: 'https://linux.do/issue9-ci-challenge.json', method: 'GET', form: null, headers,
});

async function report(result) {
  const diag = await Promise.race([
    invoke('get_diag_runtime_snapshot').catch(() => null),
    new Promise(resolve => setTimeout(() => resolve(null), 2500)),
  ]);
  if (diag) {
    result.verifying = diag.verifying;
    result.native = (diag.nativeDiagRing ?? []).filter(s => /SiteWindow|SessionCheck/.test(s)).slice(-6)
      .map(s => s.slice(-155));
  }
  const url = `https://linux.do/issue9-ci-result?report=${encodeURIComponent(JSON.stringify(result))}`;
  await fetch(url, { mode: 'no-cors', cache: 'no-store' });
}

try {
  (await waitFor(() => button('网络设置'), 'the welcome network settings')).click();
  await waitFor(() => button('测试连接'), 'ready network settings');
  const smart = await invoke('get_ech_status');
  if (smart.mode !== 'smart_auto' || smart.active || smart.proxyOrVpnActive ||
      !smart.upstreamFakeIp || smart.echHandshakeCount !== 0) {
    throw new Error('Cold start did not yield to the upstream Fake-IP: ' +
      JSON.stringify([smart.mode, smart.active, smart.proxyOrVpnActive, smart.upstreamFakeIp, smart.echHandshakeCount]));
  }
  (await waitFor(() => button('测试连接'), 'the enabled connection test')).click();
  await waitFor(() => document.body.innerText.includes('站点已响应 · HTTP 200'), 'HTTP 200 in the settings UI');
  const afterProbe = await invoke('get_ech_status');
  if (!afterProbe.upstreamFakeIp || afterProbe.echHandshakeCount !== 0) throw new Error('Probe changed route');
  (await waitFor(() => button('跟随系统网络'), 'the system route switch')).click();
  await waitFor(() => !document.body.innerText.includes('站点已响应 · HTTP 200'), 'old result cleared');
  (await waitFor(() => button('测试连接'), 'connection test after the mode change')).click();
  await waitFor(() => document.body.innerText.includes('站点已响应 · HTTP 200'), 'system connection');
  const route = await invoke('get_ech_status');
  if (route.mode !== 'system_default' || route.active !== false) {
    throw new Error(`Unexpected routing state ${route.mode}/${route.active}`);
  }
  (await waitFor(() => button('清除网络记忆'), 'clear network history')).click();
  await waitFor(() => document.body.innerText.includes('已清除网络记忆'), 'history cleared');
  const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
  const stage = name => fetch('https://linux.do/issue9-ci-stage/' + name, { mode: 'no-cors', cache: 'no-store' });
  const actions = () => {
    const retry = button('重试');
    const verify = retry?.parentElement.querySelector('button');
    return verify?.textContent.trim() === '去验证' && { retry, verify };
  };
  (await waitFor(() => button('使用 Linuxdo 登录'), 'login button')).click();
  await waitFor(actions, 'first feed 429 with both actions');
  await sleep(1800);
  await stage('retry-feed');
  actions().retry.click();
  const topic = await waitFor(() => document.querySelector('[data-topic-id="900001"]'), 'recovered feed');
  await sleep(2800);
  const boot = await invoke('bootstrap_state');
  if (!boot.isAuthorized || boot.state.currentUser?.username !== 'fixture') throw new Error('Lost browser login');
  await stage('open-topic');
  topic.click();
  await waitFor(actions, 'topic 429 with both actions');
  await sleep(600);
  await stage('retry-topic');
  actions().retry.click();
  await sleep(1000);
  await waitFor(actions, 'topic 429 after retry');
  await stage('open-verification');
  actions().verify.click();
  await waitFor(() => document.body.innerText.includes('Recovered issue nine body'), 'original topic after site return');
  await sleep(1800);
  await stage('check-auth');
  const notification = () => invoke('site_request', {
    url: 'https://linux.do/notifications.json?issue9=1', method: 'GET', form: null,
    headers: { 'Discourse-Background': 'true' },
  });
  if ((await notification()).status !== 200 || (await notification()).status !== 403) {
    throw new Error('Unexpected notification responses');
  }
  await sleep(3400);
  if (!(await invoke('bootstrap_state')).isAuthorized) throw new Error('Unconfirmed logout');
  await stage('check-waits');
  const background = () => invoke('site_request', {
    url: 'https://linux.do/issue9-bg.json', method: 'GET', form: null, headers: { 'Discourse-Background': 'true' },
  });
  const blocked = await background();
  if (blocked.status !== 429 || blocked.rateLimitedMs !== 75000) throw new Error('Missing background wait');
  await background();
  const challenged = await request();
  if (challenged.status !== 429 || challenged.isChallenge !== true) {
    throw new Error(`Expected challenge 429, got ${challenged.status}/${challenged.isChallenge}`);
  }
  const duringCooldown = await request();
  if (!duringCooldown.diag?.localCooldown) {
    throw new Error(`A second request was not blocked locally: HTTP ${duringCooldown.status}`);
  }
  if (!duringCooldown.isChallenge || duringCooldown.rateLimitedMs != null) {
    throw new Error('Local pause became a server countdown');
  }
  const manual = { 'X-LinDo-Force-Retry': '1' };
  const other = await invoke('site_request', {
    url: 'https://linux.do/issue9-other.json', method: 'GET', form: null, headers: manual,
  });
  if (!other.diag?.localCooldown) throw new Error('Wrong retry owner');
  const retry = await request(manual);
  if (retry.status !== 429 || retry.diag?.localCooldown) throw new Error('Manual retry not dispatched');
  if ((await request(manual)).status !== 200) throw new Error('Manual recovery failed');
  const limited = () => invoke('site_request', {
    url: 'https://linux.do/issue9-limit.json', method: 'GET', form: null, headers: manual,
  });
  if ((await limited()).rateLimitedMs !== 75000 || !(await limited()).diag?.localCooldown) {
    throw new Error('Server wait must block even an explicit retry');
  }
  await report({ ok: true, mode: route.mode, smartFakeIp: smart.upstreamFakeIp, challenge: challenged.status, localCooldown: true,
    login: true, feed: [429, 200], topic: [429, 429, 200], manual: true, serverWait: true });
} catch (error) {
  await report({ ok: false, error: String(error), screen: document.body.innerText.slice(0, 280) });
}
