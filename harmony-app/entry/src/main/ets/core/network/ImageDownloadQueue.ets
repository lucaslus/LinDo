// A slot is held only by a cache miss. Keep two slots for static avatars even
// when a first-party image is yielding to foreground traffic inside ArkWeb.
export class ImageSlot {
  host: string;
  avatar: boolean;
  cancelled: boolean = false;
  running: boolean = false;
  wake: (granted: boolean) => void = () => {};

  constructor(host: string, avatar: boolean) {
    this.host = host;
    this.avatar = avatar;
  }
}

export class ImageDownloadQueue {
  private readonly active: ImageSlot[] = [];
  private readonly waiting: ImageSlot[] = [];
  private avatarStreak: number = 0;

  acquire(slot: ImageSlot): Promise<boolean> {
    if (slot.cancelled) {
      return Promise.resolve(false);
    }
    return new Promise<boolean>((resolve: (granted: boolean) => void) => {
      slot.wake = resolve;
      this.waiting.push(slot);
      this.pump();
    });
  }

  setAvatarPriority(slot: ImageSlot, avatar: boolean): void {
    if (!slot.cancelled && slot.avatar !== avatar) {
      slot.avatar = avatar;
      this.pump();
    }
  }

  cancel(slot: ImageSlot): void {
    // Already dispatched work can populate the cache for the next subscriber.
    if (slot.running) {
      return;
    }
    slot.cancelled = true;
    const index: number = this.waiting.indexOf(slot);
    if (index >= 0) {
      this.waiting.splice(index, 1);
      slot.wake(false);
    }
  }

  release(slot: ImageSlot): void {
    const index: number = this.active.indexOf(slot);
    if (index >= 0) {
      this.active.splice(index, 1);
      slot.running = false;
      this.pump();
    }
  }

  private eligible(slot: ImageSlot): boolean {
    let hostCount: number = 0;
    let ordinary: number = 0;
    let sharedHostOrdinary: number = 0;
    for (const other of this.active) {
      if (!other.avatar) {
        ordinary++;
      }
      if (other.host === slot.host) {
        hostCount++;
        if (!other.avatar) {
          sharedHostOrdinary++;
        }
      }
    }
    if (hostCount >= 6) {
      return false;
    }
    if (slot.avatar) {
      return this.active.length - ordinary < 6;
    }
    // Standard emoji and static thumbnails use the same edge host.
    return ordinary < 6 && (slot.host !== 'cdn.ldstatic.com' || sharedHostOrdinary < 4);
  }

  private pump(): void {
    while (this.active.length < 8 && this.waiting.length > 0) {
      const preferAvatar: boolean = this.avatarStreak < 4;
      let index: number = this.waiting.findIndex((s: ImageSlot) => s.avatar === preferAvatar && this.eligible(s));
      if (index < 0) {
        index = this.waiting.findIndex((s: ImageSlot) => this.eligible(s));
      }
      if (index < 0) {
        return;
      }
      const next: ImageSlot = this.waiting.splice(index, 1)[0];
      this.avatarStreak = next.avatar ? Math.min(4, this.avatarStreak + 1) : 0;
      this.active.push(next);
      next.running = true;
      next.wake(true);
    }
  }
}
