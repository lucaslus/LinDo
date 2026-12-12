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
const request = () => invoke('site_request', {
  url: 'https://linux.do/issue9-ci-challenge.json', method: 'GET', form: null, headers: null,
});

async function report(result) {
  const url = `https://linux.do/issue9-ci-result?report=${encodeURIComponent(JSON.stringify(result))}`;
  await fetch(url, { mode: 'no-cors', cache: 'no-store' });
}

try {
  (await waitFor(() => button('网络设置'), 'the welcome network settings')).click();
  (await waitFor(() => button('测试连接'), 'the enabled connection test')).click();
  await waitFor(() => document.body.innerText.includes('站点已响应 · HTTP 200'), 'HTTP 200 in the settings UI');
  const route = await invoke('get_ech_status');
  if (route.mode !== 'system_default' || route.active !== false) {
    throw new Error(`Unexpected routing state ${route.mode}/${route.active}`);
  }
  (await waitFor(() => button('清除网络记忆'), 'clear network history')).click();
  await waitFor(() => document.body.innerText.includes('已清除网络记忆'), 'history cleared');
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
  await report({ ok: true, mode: route.mode, challenge: challenged.status, localCooldown: true });
} catch (error) {
  await report({ ok: false, error: String(error) });
}
