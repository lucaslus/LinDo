// @contract
// Owned state:    draftReadFailed (blocks overwriting encrypted drafts after parse failure)
// Inputs/Events:  loadDrafts, getDraft, saveDraft, deleteDraft, clearDraftsForOwner
// Forbidden:      UI imports, ArkWeb, AccountVault secrets
// Log tag:        [harmony.storage.drafts]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { preferences } from '@kit.ArkData';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readNum, readStr } from '../model/LinuxDoModels';
import { LocalDraftEntry } from './SessionModels';
import { PreferenceBackend } from './PreferenceBackend';

class DiscardedCloudDraftTombstone {
  token: number = 0;
  knownSeq: number = -1;
  replyToPostNumber: number = 0;
  discardedAtMs: number = 0;
}

export class LocalDraftStore {
  private static draftReadFailed: boolean = false;
  private static discardTombstoneSeq: number = 0;
  private static discardTombstones: Map<string, DiscardedCloudDraftTombstone> = new Map<string, DiscardedCloudDraftTombstone>();

  private static normalizeDraftKey(draftKey: string): string {
    const clean: string = draftKey.trim();
    return clean === 'new_pm' ? 'new_private_message' : clean;
  }

  private static tombstoneKey(owner: string, draftKey: string): string {
    return owner.trim().toLowerCase() + ':' + LocalDraftStore.normalizeDraftKey(draftKey);
  }

  static markCloudDraftDiscarded(
    owner: string,
    draftKey: string,
    knownSeq: number = -1,
    replyToPostNumber: number = 0
  ): number {
    const cleanKey: string = LocalDraftStore.normalizeDraftKey(draftKey);
    if (cleanKey.length === 0) {
      return 0;
    }
    const mapKey: string = LocalDraftStore.tombstoneKey(owner, cleanKey);
    const existing: DiscardedCloudDraftTombstone | undefined = LocalDraftStore.discardTombstones.get(mapKey);
    const token: number = ++LocalDraftStore.discardTombstoneSeq;
    const entry: DiscardedCloudDraftTombstone = new DiscardedCloudDraftTombstone();
    entry.token = token;
    if (knownSeq >= 0 && existing !== undefined && existing.knownSeq >= 0) {
      entry.knownSeq = Math.max(existing.knownSeq, knownSeq);
    } else if (knownSeq >= 0) {
      entry.knownSeq = knownSeq;
    } else if (existing !== undefined) {
      entry.knownSeq = existing.knownSeq;
    }
    entry.replyToPostNumber = replyToPostNumber > 0 ? replyToPostNumber : 0;
    entry.discardedAtMs = Date.now();
    LocalDraftStore.discardTombstones.set(mapKey, entry);
    return token;
  }

  static clearCloudDraftDiscarded(owner: string, draftKey: string, expectedToken: number = 0): void {
    const cleanKey: string = LocalDraftStore.normalizeDraftKey(draftKey);
    if (cleanKey.length === 0) {
      return;
    }
    const mapKey: string = LocalDraftStore.tombstoneKey(owner, cleanKey);
    if (expectedToken > 0) {
      const existing: DiscardedCloudDraftTombstone | undefined = LocalDraftStore.discardTombstones.get(mapKey);
      if (existing === undefined || existing.token !== expectedToken) {
        return;
      }
    }
    LocalDraftStore.discardTombstones.delete(mapKey);
  }

  static clearAllCloudDraftTombstones(): void {
    LocalDraftStore.discardTombstones.clear();
  }

  static isCloudDraftSuppressedByDiscard(
    owner: string,
    draftKey: string,
    remoteSeq: number,
    remoteFloor: number = 0
  ): boolean {
    const cleanKey: string = LocalDraftStore.normalizeDraftKey(draftKey);
    if (cleanKey.length === 0) {
      return false;
    }
    const mapKey: string = LocalDraftStore.tombstoneKey(owner, cleanKey);
    const entry: DiscardedCloudDraftTombstone | undefined = LocalDraftStore.discardTombstones.get(mapKey);
    if (entry === undefined) {
      return false;
    }
    if (entry.replyToPostNumber > 0 && remoteFloor > 0 && entry.replyToPostNumber !== remoteFloor) {
      return false;
    }
    if (entry.knownSeq >= 0 && remoteSeq > entry.knownSeq) {
      LocalDraftStore.discardTombstones.delete(mapKey);
      return false;
    }
    return true;
  }

  private static loadAllDraftsInternal(): LocalDraftEntry[] {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = PreferenceBackend.readProtected(p, PreferenceBackend.KEY_DRAFTS);
      const parsed: Object = JSON.parse(raw.length > 0 ? raw : '[]') as Object;
      if (!Array.isArray(parsed)) {
        LocalDraftStore.draftReadFailed = true;
        return [];
      }
      const arr: Object[] = asArray(parsed);
      LocalDraftStore.draftReadFailed = false;
      const out: LocalDraftEntry[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const entryOwner: string = readStr(rec, 'owner', '').trim();
        const d: LocalDraftEntry = new LocalDraftEntry();
        d.draftKey = readStr(rec, 'draftKey', '');
        d.owner = entryOwner;
        d.action = readStr(rec, 'action', 'reply');
        d.title = readStr(rec, 'title', '');
        d.raw = readStr(rec, 'raw', '');
        d.categoryId = readNum(rec, 'categoryId', 0);
        d.topicId = readNum(rec, 'topicId', 0);
        d.replyToPostNumber = readNum(rec, 'replyToPostNumber', 0);
        d.editPostId = readNum(rec, 'editPostId', 0);
        d.recipients = readStr(rec, 'recipients', '');
        d.updatedAtMs = readNum(rec, 'updatedAtMs', 0);
        const rawTags: Object[] = asArray(rec['tags']);
        for (let j = 0; j < rawTags.length; j++) {
          if (typeof rawTags[j] === 'string') {
            d.tags.push(rawTags[j] as string);
          }
        }
        if (
          d.draftKey.length > 0 &&
          (d.raw.trim().length > 0 || d.title.trim().length > 0 || (d.action === 'new_pm' && d.recipients.trim().length > 0))
        ) {
          out.push(d);
        }
      }
      return out;
    } catch (_err) {
      LocalDraftStore.draftReadFailed = true;
      return [];
    }
  }

  static loadDrafts(owner: string): LocalDraftEntry[] {
    const ownerNorm: string = owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return [];
    }
    const all: LocalDraftEntry[] = LocalDraftStore.loadAllDraftsInternal();
    const out: LocalDraftEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].owner.trim().toLowerCase() === ownerNorm) {
        out.push(all[i]);
      }
    }
    return out;
  }

  static getDraft(owner: string, draftKey: string): LocalDraftEntry | null {
    const all: LocalDraftEntry[] = LocalDraftStore.loadDrafts(owner);
    for (let i = 0; i < all.length; i++) {
      if (all[i].draftKey === draftKey) {
        return all[i];
      }
    }
    return null;
  }

  static saveDraft(draft: LocalDraftEntry): boolean {
    const ownerNorm: string = draft.owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return false;
    }
    LocalDraftStore.clearCloudDraftDiscarded(draft.owner, draft.draftKey);
    const all: LocalDraftEntry[] = LocalDraftStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [draft];
    for (let i = 0; i < all.length; i++) {
      if (!(all[i].owner.trim().toLowerCase() === ownerNorm && all[i].draftKey === draft.draftKey)) {
        next.push(all[i]);
      }
    }
    return LocalDraftStore.writeDraftList(next.slice(0, 30));
  }

  static deleteDraft(owner: string, draftKey: string): void {
    const ownerNorm: string = owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return;
    }
    const all: LocalDraftEntry[] = LocalDraftStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (!(all[i].owner.trim().toLowerCase() === ownerNorm && all[i].draftKey === draftKey)) {
        next.push(all[i]);
      }
    }
    LocalDraftStore.writeDraftList(next);
  }

  static clearDraftsForOwner(owner: string): void {
    const ownerNorm: string = owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return;
    }
    const all: LocalDraftEntry[] = LocalDraftStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].owner.trim().toLowerCase() !== ownerNorm) {
        next.push(all[i]);
      }
    }
    LocalDraftStore.writeDraftList(next);
  }

  private static writeDraftList(list: LocalDraftEntry[]): boolean {
    if (LocalDraftStore.draftReadFailed || PreferenceBackend.pref === null || PreferenceBackend.vaultKey === null) {
      return false;
    }
    const arr: Array<Record<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      const d: LocalDraftEntry = list[i];
      arr.push({
        'draftKey': d.draftKey,
        'owner': d.owner,
        'action': d.action,
        'title': d.title,
        'raw': d.raw,
        'categoryId': d.categoryId,
        'tags': d.tags,
        'topicId': d.topicId,
        'replyToPostNumber': d.replyToPostNumber,
        'editPostId': d.editPostId,
        'recipients': d.recipients,
        'updatedAtMs': d.updatedAtMs
      });
    }
    try {
      const protectedValue: string = PreferenceBackend.seal(PreferenceBackend.KEY_DRAFTS, JSON.stringify(arr));
      PreferenceBackend.pref.putSync(PreferenceBackend.KEY_DRAFTS, protectedValue);
      PreferenceBackend.pref.flushSync();
      return true;
    } catch (_err) {
      DiagnosticLogger.warn('SYSTEM', 'LocalDraftStore', 'Could not protect draft, preserving previous state');
      return false;
    }
  }
}
