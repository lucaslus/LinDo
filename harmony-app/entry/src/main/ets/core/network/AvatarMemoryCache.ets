import { image } from '@kit.ImageKit';

class AvatarBitmap {
  pixels: image.PixelMap;
  size: number;

  constructor(pixels: image.PixelMap, size: number) {
    this.pixels = pixels;
    this.size = size;
  }
}

// Hold only small public static thumbnails. Do not manually release evicted PixelMaps:
// a mounted Image can still own the same pixels. ImageSource is local to each decode.
export class AvatarMemoryCache {
  private static readonly LIMIT: number = 8 * 1024 * 1024;
  private static entries: Map<string, AvatarBitmap> = new Map<string, AvatarBitmap>();
  private static byteCount: number = 0;

  static get(key: string): image.PixelMap | undefined {
    const item = AvatarMemoryCache.entries.get(key);
    if (!item) {
      return undefined;
    }
    AvatarMemoryCache.entries.delete(key);
    AvatarMemoryCache.entries.set(key, item);
    return item.pixels;
  }

  static remove(key: string): void {
    const item = AvatarMemoryCache.entries.get(key);
    if (item) {
      AvatarMemoryCache.byteCount -= item.size;
      AvatarMemoryCache.entries.delete(key);
    }
  }

  static clear(): void {
    AvatarMemoryCache.entries.clear();
    AvatarMemoryCache.byteCount = 0;
  }

  static put(key: string, pixels: image.PixelMap): void {
    const size: number = pixels.getPixelBytesNumber();
    if (size <= 0 || size > 512 * 1024) {
      return;
    }
    AvatarMemoryCache.remove(key);
    while (AvatarMemoryCache.entries.size > 0 &&
      (AvatarMemoryCache.byteCount + size > AvatarMemoryCache.LIMIT || AvatarMemoryCache.entries.size >= 160)) {
      const oldest = AvatarMemoryCache.entries.keys().next();
      if (oldest.done) {
        break;
      }
      AvatarMemoryCache.remove(oldest.value);
    }
    AvatarMemoryCache.entries.set(key, new AvatarBitmap(pixels, size));
    AvatarMemoryCache.byteCount += size;
  }

  static async decode(path: string, bytes?: ArrayBuffer): Promise<image.PixelMap | undefined> {
    let src: image.ImageSource | undefined = undefined;
    try {
      src = bytes ? image.createImageSource(bytes) : image.createImageSource(path);
      if (!src) {
        return undefined;
      }
      const info = await src.getImageInfo();
      if (info.size.width > 288 || info.size.height > 288 || info.size.height <= 0 || info.size.width <= 0) {
        return undefined;
      }
      return await src.createPixelMap();
    } catch (_) {
      // Fall back to ArkUI's file decoder for unsupported formats.
      return undefined;
    } finally {
      if (src) {
        try {
          await src.release();
        } catch (_) {}
      }
    }
  }
}
