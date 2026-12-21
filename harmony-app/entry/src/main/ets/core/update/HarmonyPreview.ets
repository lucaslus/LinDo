import { asRecord } from '../model/LinuxDoModels';

/** Public release metadata only. Test eligibility is always decided by AppGallery. */
export class HarmonyPreview {
  static readonly BUNDLE: string = 'do.linux.lindo.preview';
  static readonly CHANNEL: string = 'appgallery-preview';
  static readonly URL: string = 'https://lucaslus.github.io/LinDo/harmony-version.json';
  static readonly MAX_BYTES: number = 16384;

  versionCode: number = 0;
  versionName: string = '';
  taskId: string = '';
  startsAt: number = 0;
  endsAt: number = 0;
  notes: string[] = [];

  private static timestamp(value: Object): number {
    if (typeof value !== 'string' || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(value)) {
      return 0;
    }
    const ms: number = Date.parse(value);
    return Number.isFinite(ms) && new Date(ms).toISOString() === value.slice(0, -1) + '.000Z' ? ms : 0;
  }

  // Malformed / inaccessible metadata must not look like a successful "up to date" check.
  static parse(raw: string): HarmonyPreview {
    if (raw.length > HarmonyPreview.MAX_BYTES) {
      throw new Error('Oversized preview manifest');
    }
    const root: Record<string, Object> | null = asRecord(JSON.parse(raw) as Object);
    if (root === null || root['schemaVersion'] !== 1 || root['bundleName'] !== HarmonyPreview.BUNDLE ||
      root['channel'] !== HarmonyPreview.CHANNEL || typeof root['enabled'] !== 'boolean') {
      throw new Error('Invalid preview channel');
    }
    const release: HarmonyPreview = new HarmonyPreview();
    if (root['enabled'] === false) {
      return release;
    }
    const code = root['versionCode'];
    const name = root['versionName'];
    const task = root['taskId'];
    const notes = root['releaseNotes'];
    const start: number = HarmonyPreview.timestamp(root['startsAt']);
    const end: number = HarmonyPreview.timestamp(root['endsAt']);
    if (typeof code !== 'number' || !Number.isSafeInteger(code) || code <= 0 || code > 2147483647 ||
      typeof name !== 'string' || name.length > 40 || !/^\d+\.\d+\.\d+(-[a-zA-Z0-9.-]+)?$/.test(name) ||
      typeof task !== 'string' || !/^[0-9a-fA-F]{32}$/.test(task) || start <= 0 || end <= start ||
      !Array.isArray(notes) || notes.length > 6) {
      throw new Error('Invalid preview release');
    }
    for (let i = 0; i < notes.length; i++) {
      const note: Object = notes[i];
      if (typeof note !== 'string' || note.trim().length === 0 || note.length > 120 ||
        /[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/.test(note)) {
        throw new Error('Invalid preview note');
      }
      release.notes.push(note.trim());
    }
    release.versionCode = code;
    release.versionName = name;
    release.taskId = task;
    release.startsAt = start;
    release.endsAt = end;
    return release;
  }

  available(installedCode: number, now: number): boolean {
    return installedCode > 0 && this.versionCode > installedCode && this.startsAt <= now && now < this.endsAt;
  }

  // Never open a free-form URL from the manifest, nor append a group invitation code.
  linkFor(displayed: HarmonyPreview, installedCode: number, now: number): string {
    if (!this.available(installedCode, now) || this.taskId !== displayed.taskId ||
      this.versionCode !== displayed.versionCode || this.versionName !== displayed.versionName ||
      !/^[0-9a-fA-F]{32}$/.test(this.taskId)) {
      return '';
    }
    return 'https://appgallery.huawei.com/app/test?taskId=' + this.taskId;
  }
}
