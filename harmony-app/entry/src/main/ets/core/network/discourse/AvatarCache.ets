// @contract
// Owned state:    userAvatarCache, noAvatarUntil, inFlightAvatarJobs, avatarActivePermits/Waiters
// Inputs/Events:  cache, get, resolve(username, callDiscourse), clearNegative
// Forbidden:      UI imports, DiscourseClient direct import
// Log tag:        [harmony.cache.avatar]
// Targeted test:  node scripts/test-harmony-avatar.cjs

import { asRecord, readStr } from '../../model/LinuxDoModels';
import { DiscourseCallResult } from '../LindoDiscourseClient';

export class AvatarCache {
  private static readonly MAX_USER_AVATAR_CACHE: number = 500;
  private static readonly MAX_NO_AVATAR_CACHE: number = 256;
  private static readonly NO_AVATAR_TTL_MS: number = 8_000;
  private static readonly MAX_AVATAR_CONCURRENCY: number = 2;

  private static userAvatarCache: Map<string, string> = new Map<string, string>();
  private static inFlightAvatarJobs: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static avatarActivePermits: number = 0;
  private static avatarPermitWaiters: Array<() => void> = [];
  private static noAvatarUntil: Map<string, number> = new Map<string, number>();

  static cleanUsername(username: string): string {
    const trimmed: string = username.trim();
    return trimmed.startsWith('@') ? trimmed.slice(1).trim() : trimmed;
  }

  static cache(username: string, avatarTemplate: string): void {
    const key: string = AvatarCache.cleanUsername(username).toLowerCase();
    const tpl: string = avatarTemplate.trim();
    if (key.length === 0 || tpl.length === 0 || key === 'system' || key === 'linux do') {
      return;
    }
    if (AvatarCache.userAvatarCache.has(key)) {
      AvatarCache.userAvatarCache.delete(key);
    } else if (AvatarCache.userAvatarCache.size >= AvatarCache.MAX_USER_AVATAR_CACHE) {
      const oldestKey: string | undefined = AvatarCache.userAvatarCache.keys().next().value;
      if (oldestKey !== undefined) {
        AvatarCache.userAvatarCache.delete(oldestKey);
      }
    }
    AvatarCache.userAvatarCache.set(key, tpl);
  }

  static get(username: string): string {
    const key: string = AvatarCache.cleanUsername(username).toLowerCase();
    if (key.length === 0) {
      return '';
    }
    return AvatarCache.userAvatarCache.get(key) ?? '';
  }

  static clearNegative(): void {
    AvatarCache.noAvatarUntil.clear();
  }

  private static markNegative(key: string, nowMs: number): void {
    if (AvatarCache.noAvatarUntil.has(key)) {
      AvatarCache.noAvatarUntil.delete(key);
    } else if (AvatarCache.noAvatarUntil.size >= AvatarCache.MAX_NO_AVATAR_CACHE) {
      const oldest: string | undefined = AvatarCache.noAvatarUntil.keys().next().value;
      if (oldest !== undefined) {
        AvatarCache.noAvatarUntil.delete(oldest);
      }
    }
    AvatarCache.noAvatarUntil.set(key, nowMs + AvatarCache.NO_AVATAR_TTL_MS);
  }

  private static acquirePermit(): Promise<void> {
    if (AvatarCache.avatarActivePermits < AvatarCache.MAX_AVATAR_CONCURRENCY) {
      AvatarCache.avatarActivePermits += 1;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      AvatarCache.avatarPermitWaiters.push(() => {
        AvatarCache.avatarActivePermits += 1;
        resolve();
      });
    });
  }

  private static releasePermit(): void {
    AvatarCache.avatarActivePermits = Math.max(0, AvatarCache.avatarActivePermits - 1);
    if (
      AvatarCache.avatarActivePermits < AvatarCache.MAX_AVATAR_CONCURRENCY &&
      AvatarCache.avatarPermitWaiters.length > 0
    ) {
      const next: (() => void) | undefined = AvatarCache.avatarPermitWaiters.shift();
      if (next !== undefined) {
        next();
      }
    }
  }

  static async resolve(
    username: string,
    callDiscourse: (op: string, params: Record<string, Object>) => Promise<DiscourseCallResult>
  ): Promise<string> {
    const clean: string = AvatarCache.cleanUsername(username);
    const key: string = clean.toLowerCase();
    if (clean.length === 0 || key === 'l' || key === '楼层' || key === 'linuxdo' || key === 'linux_do' ||
      key === 'discobot' || key === 'linuxdo_user' || key === 'system' || key === 'linux do' ||
      key.startsWith('user_')) {
      return '';
    }
    const cached: string = AvatarCache.get(clean);
    if (cached.length > 0) {
      return cached;
    }
    const nowMs: number = Date.now();
    const negUntil: number | undefined = AvatarCache.noAvatarUntil.get(key);
    if (negUntil !== undefined) {
      if (nowMs < negUntil) {
        return '';
      }
      AvatarCache.noAvatarUntil.delete(key);
    }
    const existingJob: Promise<string> | undefined = AvatarCache.inFlightAvatarJobs.get(key);
    if (existingJob !== undefined) {
      return existingJob;
    }
    const job: Promise<string> = (async (): Promise<string> => {
      await AvatarCache.acquirePermit();
      try {
        const hitAfterWait: string = AvatarCache.get(clean);
        if (hitAfterWait.length > 0) {
          return hitAfterWait;
        }
        const cardParams: Record<string, Object> = {};
        cardParams['username'] = clean;
        cardParams['fallbackToProfileOn404'] = true;
        cardParams['background'] = true;
        const cardRes: DiscourseCallResult = await callDiscourse('fetch_user_card', cardParams);
        if (!cardRes.ok) {
          return '';
        }
        const cardData: Record<string, Object> | null = asRecord(cardRes.data);
        const tpl: string = readStr(cardData, 'avatarTemplate', '').trim();
        if (tpl.length > 0) {
          AvatarCache.noAvatarUntil.delete(key);
          AvatarCache.cache(clean, tpl);
          return tpl;
        }
        AvatarCache.markNegative(key, Date.now());
        return '';
      } finally {
        AvatarCache.releasePermit();
      }
    })().finally(() => {
      AvatarCache.inFlightAvatarJobs.delete(key);
    });
    AvatarCache.inFlightAvatarJobs.set(key, job);
    return job;
  }
}
