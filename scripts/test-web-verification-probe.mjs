import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const script = readFileSync(new URL('../crates/lindo-core/assets/visible-forum-page.js', import.meta.url), 'utf8');

function observe({origin = 'https://linux.do', title = '', loading = false, challenge = false, forum = false, user} = {}) {
  const document = {
    title, readyState: loading ? 'loading' : 'complete',
    querySelector: selector => selector.startsWith('#challenge') ? challenge : forum,
    getElementById: () => user && {getAttribute: () => JSON.stringify({currentUser: JSON.stringify(user)})},
  };
  return JSON.parse(JSON.stringify(vm.runInNewContext(script+"(document)", { location: {origin}, document })));
}

test('the visible forum document supplies its own user and completion state', () => {
  const user = {id: 42, username: 'fixture'};
  assert.deepEqual(observe({user}), {forum: true, csrf:"", current_user: user, guest:false});
  assert.deepEqual(observe({forum: true}), {forum: true, csrf:"", current_user: null, guest:false});
});

test('an interstitial, unrelated origin, unfinished or unrecognized page cannot complete verification', () => {
  assert.deepEqual(observe({forum: true, challenge: true}), {challenge: true});
  assert.deepEqual(observe({title: 'Just a moment...'}), {challenge: true});
  assert.deepEqual(observe({forum: true, origin: 'https://another.example'}), {});
  assert.deepEqual(observe({forum: true, loading: true}), {});
  assert.equal(observe().forum, false);
});
