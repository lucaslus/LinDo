export function cn(...parts: Array<string | false | null | undefined>): string {
  return parts.filter(Boolean).join(" ");
}

/** Guards Enter/shortcut handling against Chinese/Japanese/Korean IME composition. */
export function isImeComposing(event: {
  nativeEvent?: { isComposing?: boolean; keyCode?: number };
  keyCode?: number;
}): boolean {
  return Boolean(
    event.nativeEvent?.isComposing ||
      event.nativeEvent?.keyCode === 229 ||
      event.keyCode === 229
  );
}
