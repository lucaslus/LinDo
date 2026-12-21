/**
 * LinDo 应用内功能深链路由与历史废弃域名指纹脱敏（1:1 对齐 Android `core/links/FeatureLinks.kt` + `NativeFeature.kt`）。
 * FNV-1a 仅用于识别与脱敏历史废弃域名，绝不授予权限或触发网络访问。
 */
export type NativeFeatureSlug = 'beta' | 'network' | 'diagnostics' | 'appearance' | 'apps' | 'shortcuts';

export class NativeFeature {
  readonly slug: NativeFeatureSlug;
  readonly pathLabel: string;
  readonly terms: string;
  readonly url: string;
  readonly anchor: string;

  constructor(slug: NativeFeatureSlug, pathLabel: string, terms: string) {
    this.slug = slug;
    this.pathLabel = pathLabel;
    this.terms = terms;
    this.url = 'lindo://go/' + slug;
    this.anchor = '#lindo-go-' + slug;
  }
}

export const NATIVE_FEATURES: NativeFeature[] = [
  new NativeFeature('beta', '我的 → Beta 版本', '更新 测试版 升级'),
  new NativeFeature('network', '我的 → 网络设置', '网络 直连 代理 路由 VPN'),
  new NativeFeature('diagnostics', '我的 → 诊断日志', '崩溃 排查 反馈 导出'),
  new NativeFeature('appearance', '我的 → 界面主题', '轻量 标准 外观'),
  new NativeFeature('apps', '发现 → 应用广场', '微应用 收藏'),
  new NativeFeature('shortcuts', '我的 → 操作快捷键', '键盘 桌面 快捷键')
];

const FNV1A_OFFSET_BASIS: bigint = 0xcbf29ce484222325n;
const FNV1A_PRIME: bigint = 1099511628211n;
const FNV1A_MASK_64: bigint = 0xffffffffffffffffn;
const RETIRED_HOST_FNV1A: bigint = 0x1ce1003d48c6cef1n;

const LEGACY_URL_RE: RegExp = /^https:\/\/([a-z0-9.-]{24}):18443\/dl\/assets\/lindo-go\/([a-z]+)\/?$/;
const LEGACY_NAME_RE: RegExp = /\b[a-zA-Z0-9.-]{24}\b/g;
const TOPIC_FRAGMENT_RE: RegExp = /^(?:https:\/\/linux\.do)?\/t\/(?:[^/?#\s]+\/)?[0-9]+(?:\/[0-9]+)?\/?(#lindo-go-[a-z]+)$/;
const OLD_GUIDE_PREFIX: string = 'https://lucaslus.github.io/LinDo/go/';

export class FeatureLinks {
  static forSlug(slug: NativeFeatureSlug): string {
    return 'lindo://go/' + slug;
  }

  static fnv1a64(input: string): bigint {
    let h: bigint = FNV1A_OFFSET_BASIS;
    for (let i = 0; i < input.length; i++) {
      h = ((h ^ BigInt(input.charCodeAt(i))) * FNV1A_PRIME) & FNV1A_MASK_64;
    }
    return h;
  }

  static isLegacyHost(host: string): boolean {
    if (host.length !== 24) {
      return false;
    }
    return FeatureLinks.fnv1a64(host) === RETIRED_HOST_FNV1A;
  }

  static redactLegacyHost(value: string): string {
    if (value.length < 24 || !value.toLowerCase().includes('.org')) {
      return value;
    }
    return value.replace(LEGACY_NAME_RE, (matched: string): string => {
      return FeatureLinks.isLegacyHost(matched.toLowerCase()) ? '<REDACTED_HOST>' : matched;
    });
  }

  static resolveFeature(raw: string): NativeFeature | null {
    const trimmed: string = raw.trim();
    if (trimmed.length < 12 || trimmed.length > 180) {
      return null;
    }
    let key: string = '';
    if (trimmed.startsWith('lindo://go/') || trimmed.startsWith('#lindo-go-')) {
      key = trimmed.endsWith('/') ? trimmed.slice(0, trimmed.length - 1) : trimmed;
    } else if (trimmed.startsWith(OLD_GUIDE_PREFIX)) {
      const slug: string = trimmed.slice(OLD_GUIDE_PREFIX.length).replace(/\/+$/, '');
      key = 'lindo://go/' + slug;
    } else if (trimmed.includes('#lindo-go-')) {
      const m: RegExpExecArray | null = TOPIC_FRAGMENT_RE.exec(trimmed);
      if (m === null || (m[1] ?? '').length === 0) {
        return null;
      }
      key = m[1] ?? '';
    } else if (trimmed.includes('/dl/assets/lindo-go/')) {
      const m: RegExpExecArray | null = LEGACY_URL_RE.exec(trimmed);
      if (m === null || !FeatureLinks.isLegacyHost(m[1] ?? '')) {
        return null;
      }
      key = 'lindo://go/' + (m[2] ?? '');
    } else {
      return null;
    }

    for (let i = 0; i < NATIVE_FEATURES.length; i++) {
      const f: NativeFeature = NATIVE_FEATURES[i];
      if (key === f.url || key === f.anchor) {
        return f;
      }
    }
    return null;
  }
}
