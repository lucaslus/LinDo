/** Reader pagination can change offscreen height estimates after appending replies in WebView2. */
export interface ReaderTailPage {
  topic: number;
  last: number;
  count: number;
}

export function isReaderTailAppend(
  previous: ReaderTailPage | null,
  next: { id: number; posts: readonly { id: number }[] } | null,
): boolean {
  return !!previous && !!next && previous.topic === next.id &&
    previous.count < next.posts.length && next.posts[previous.count - 1]?.id === previous.last;
}

export function holdReaderOverflowAnchor(root: HTMLElement): () => void {
  const saved = root.style.overflowAnchor;
  root.style.overflowAnchor = "none";
  let height = -1, stableFrames = 0, frames = 0;
  const restore = () => { root.style.overflowAnchor = saved; };
  const measure = () => {
    const next = root.scrollHeight;
    stableFrames = next === height ? stableFrames + 1 : 0;
    height = next;
    if (stableFrames >= 2 || ++frames >= 8) restore();
    else frame = requestAnimationFrame(measure);
  };
  let frame = requestAnimationFrame(measure);
  return () => {
    cancelAnimationFrame(frame);
    restore();
  };
}
