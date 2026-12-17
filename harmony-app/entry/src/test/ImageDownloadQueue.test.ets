import { describe, it, expect } from '@ohos/hypium';
import { ImageDownloadQueue, ImageSlot } from '../main/ets/core/network/ImageDownloadQueue';

export default function imageDownloadQueueTest(): void {
  describe('ImageDownloadQueue', () => {
    it('reservesTwoSlotsForVisibleThumbnails', 0, async () => {
      const q = new ImageDownloadQueue();
      const active: ImageSlot[] = [];
      for (let i = 0; i < 6; i++) {
        const post = new ImageSlot('linux.do', false);
        await q.acquire(post);
        active.push(post);
      }
      const a = new ImageSlot('cdn.ldstatic.com', true);
      const b = new ImageSlot('cdn.ldstatic.com', true);
      const c = new ImageSlot('cdn.ldstatic.com', true);
      await q.acquire(a);
      await q.acquire(b);
      const waiting = q.acquire(c);
      expect(c.running).assertFalse();
      q.release(active[0]);
      expect(await waiting).assertTrue();
      expect(c.running).assertTrue();
    });

    it('sharedCdnReservesThumbnailCapacityWithoutExceedingHostLimit', 0, async () => {
      const q = new ImageDownloadQueue();
      for (let i = 0; i < 4; i++) {
        await q.acquire(new ImageSlot('cdn.ldstatic.com', false));
      }
      const nextEmoji = new ImageSlot('cdn.ldstatic.com', false);
      const old = q.acquire(nextEmoji);
      const a = new ImageSlot('cdn.ldstatic.com', true);
      await q.acquire(a);
      await q.acquire(new ImageSlot('cdn.ldstatic.com', true));
      const b = new ImageSlot('cdn.ldstatic.com', true);
      const pending = q.acquire(b);
      expect(nextEmoji.running).assertFalse();
      expect(b.running).assertFalse();
      q.cancel(nextEmoji);
      expect(await old).assertFalse();
      q.release(a);
      expect(await pending).assertTrue();
    });

    it('cancelledQueuedJobsDoNotConsumeTheNextSlot', 0, async () => {
      const q = new ImageDownloadQueue();
      const first = new ImageSlot('cdn.ldstatic.com', true);
      await q.acquire(first);
      for (let i = 0; i < 5; i++) {
        await q.acquire(new ImageSlot('cdn.ldstatic.com', true));
      }
      const gone = new ImageSlot('cdn.ldstatic.com', true);
      const live = new ImageSlot('cdn.ldstatic.com', true);
      const stale = q.acquire(gone);
      const pending = q.acquire(live);
      q.cancel(gone);
      q.cancel(gone);
      expect(await stale).assertFalse();
      q.release(first);
      expect(await pending).assertTrue();
      expect(gone.running).assertFalse();
    });
  });
}
