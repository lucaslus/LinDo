/**
 * 发帖 / 回复 / 私信编辑器附件上传未完成守卫与一键中止控制器。
 * 对齐 Android `ComposerUploadGuard.kt`（v1.1.64-beta.2）。
 */

const UNFINISHED_UPLOAD_PLACEHOLDER_RE: RegExp =
  /!?\[正在上传[^\]]*\]\((?:uploading-[a-zA-Z0-9_-]+|uploading:\/\/pending-[a-zA-Z0-9_-]+)\)|!?\[Uploading:\s*[^\]]+\]\(\)/i;

export const UPLOAD_IN_PROGRESS_SUBMIT_BLOCK_HINT: string =
  '附件仍在上传，请等待完成或取消上传后再发送';

export const UPLOAD_ABORT_CONFIRM_TITLE: string =
  '中止正在上传的附件？';

export const UPLOAD_ABORT_CONFIRM_DETAIL: string =
  '图片/附件正在上传，返回将中止本次上传（已输入的文字草稿会保留）。';

export const UPLOAD_ABORT_CONFIRM_BUTTON: string =
  '中止上传并返回';

export const UPLOAD_ABORT_WAIT_BUTTON: string =
  '继续等待';

export function hasUnfinishedUploadPlaceholder(raw: string): boolean {
  return raw.length > 0 && UNFINISHED_UPLOAD_PLACEHOLDER_RE.test(raw);
}

export function stripUnfinishedUploadPlaceholders(raw: string): string {
  if (raw.length === 0 || !hasUnfinishedUploadPlaceholder(raw)) {
    return raw;
  }
  const stripRe: RegExp =
    /\n?!?\[正在上传[^\]]*\]\((?:uploading-[a-zA-Z0-9_-]+|uploading:\/\/pending-[a-zA-Z0-9_-]+)\)\n?|\n?!?\[Uploading:\s*[^\]]+\]\(\)\n?/gi;
  return raw
    .replace(stripRe, (matched: string): string => {
      if (matched.startsWith('\n') && matched.endsWith('\n')) {
        return '\n';
      }
      return '';
    })
    .replace(/\n{3,}/g, '\n\n');
}

export class MarkdownUploadController {
  private cancelEpoch: number = 0;
  private abortRequest: (() => void) | null = null;

  bindAbort(abort: (() => void) | null): void {
    this.abortRequest = abort;
  }
  onStripAndReset: (() => void) | null = null;

  currentEpoch(): number {
    return this.cancelEpoch;
  }

  abortAll(): void {
    this.cancelEpoch += 1;
    const cancel: (() => void) | null = this.abortRequest;
    this.abortRequest = null;
    if (cancel !== null) {
      cancel();
    }
    const cb: (() => void) | null = this.onStripAndReset;
    if (cb !== null) {
      cb();
    }
  }
}
