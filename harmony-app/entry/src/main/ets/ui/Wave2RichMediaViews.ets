import { pasteboard } from '@kit.BasicServicesKit';
import { EchImage } from '../components/EchImage';
import { stripHtmlToPlainText } from '../core/model/LinuxDoModels';
import { DiscourseClient } from '../core/network/DiscourseClient';
import { CodeSyntaxHighlighter, MermaidPreviewModel } from '../core/render/CodeSyntaxHighlighter';
import { ExternalUrlAssessment, ExternalUrlSafetyTier } from '../core/site/LinuxDoSiteRules';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

class NotifLevelSpec {
  level: number;
  title: string;
  desc: string;

  constructor(level: number, title: string, desc: string) {
    this.level = level;
    this.title = title;
    this.desc = desc;
  }
}

const NOTIF_LEVELS: NotifLevelSpec[] = [
  new NotifLevelSpec(3, '特别关注', '每次有新回复都将立刻通知你'),
  new NotifLevelSpec(2, '追踪', '统计新回复数，@提及或回复你时通知'),
  new NotifLevelSpec(1, '常规', '仅在 @提及或回复你时接收通知'),
  new NotifLevelSpec(0, '已免扰', '不再接收此话题的任何消息与提醒')
];

/**
 * 脚注定义数据模型（1:1 对齐 Android `FootnoteDefinition`）。
 */
export class FootnoteDefinition {
  id: string;
  label: string;
  text: string;

  constructor(id: string, label: string, text: string) {
    this.id = id;
    this.label = label;
    this.text = text;
  }
}

/**
 * 从 Discourse cooked HTML 提取脚注列表（1:1 对齐 Android `extractFootnotesFromHtml`）。
 */
export function hasLikelyFootnoteMarkup(cookedHtml: string): boolean {
  const lower: string = cookedHtml.toLowerCase();
  return lower.includes('footnote') ||
    lower.includes('id="fn') ||
    lower.includes("id='fn") ||
    lower.includes('#fn');
}

export function extractFootnotesFromHtml(cookedHtml: string): Map<string, FootnoteDefinition> {
  const map: Map<string, FootnoteDefinition> = new Map<string, FootnoteDefinition>();
  if (!hasLikelyFootnoteMarkup(cookedHtml)) {
    return map;
  }
  const liRe: RegExp = /<li\b([^>]*)>([\s\S]*?)<\/li>/gi;
  let m: RegExpExecArray | null = null;
  let idx: number = 0;
  while ((m = liRe.exec(cookedHtml)) !== null) {
    const attrs: string = m[1] ?? '';
    const innerHtml: string = m[2] ?? '';
    const idMatch: RegExpExecArray | null = /\bid\s*=\s*(?:"([^"]*)"|'([^']*)')/i.exec(attrs);
    const rawId: string = ((idMatch !== null ? (idMatch[1] ?? idMatch[2] ?? '') : '')).trim();
    const isFnItem: boolean = /^fn/i.test(rawId) || /footnote/i.test(attrs) || /footnote-backref/i.test(innerHtml);
    if (!isFnItem) {
      continue;
    }
    idx += 1;
    const effectiveId: string = rawId.length > 0 ? rawId : ('fn' + idx.toString());
    const cleanedHtml: string = innerHtml
      .replace(/<a\b[^>]*class\s*=\s*(?:"[^"]*footnote-backref[^"]*"|'[^']*footnote-backref[^']*')[^>]*>[\s\S]*?<\/a>/gi, '')
      .replace(/<a\b[^>]*href\s*=\s*(?:"(?:#?fnref[^"]*)"|'(?:#?fnref[^']*)')[^>]*>[\s\S]*?<\/a>/gi, '');
    const body: string = stripHtmlToPlainText(cleanedHtml, false).trim();
    if (body.length === 0) {
      continue;
    }
    const numMatch: RegExpExecArray | null = /(\d+)$/.exec(effectiveId);
    const num: string = numMatch !== null && (numMatch[1] ?? '').length > 0 ? (numMatch[1] ?? '') : idx.toString();
    const def: FootnoteDefinition = new FootnoteDefinition(effectiveId, '脚注 [' + num + ']', body);
    map.set(effectiveId.toLowerCase(), def);
    map.set('fn' + num, def);
    map.set('fn-' + num, def);
    map.set('fn:' + num, def);
  }
  return map;
}

export function resolveFootnoteForAnchor(
  footnotes: Map<string, FootnoteDefinition>,
  rawHref: string
): FootnoteDefinition | null {
  let clean: string = rawHref.trim().toLowerCase();
  const hashIdx: number = clean.lastIndexOf('#');
  if (hashIdx >= 0) {
    clean = clean.slice(hashIdx + 1);
  }
  if (clean.length === 0) {
    return null;
  }
  const exact: FootnoteDefinition | undefined = footnotes.get(clean);
  if (exact !== undefined) {
    return exact;
  }
  const numMatch: RegExpExecArray | null = /(\d+)$/.exec(clean);
  if (numMatch !== null) {
    const num: string = numMatch[1] ?? '';
    if (num.length > 0) {
      const hit1: FootnoteDefinition | undefined = footnotes.get('fn' + num);
      if (hit1 !== undefined) {
        return hit1;
      }
      const hit2: FootnoteDefinition | undefined = footnotes.get('fn-' + num);
      if (hit2 !== undefined) {
        return hit2;
      }
      const hit3: FootnoteDefinition | undefined = footnotes.get('fn:' + num);
      if (hit3 !== undefined) {
        return hit3;
      }
    }
  }
  let matched: FootnoteDefinition | null = null;
  footnotes.forEach((v: FootnoteDefinition, k: string) => {
    if (matched === null && (k.endsWith(clean) || clean.endsWith(k))) {
      matched = v;
    }
  });
  return matched;
}

class MathReplacePair {
  from: string;
  to: string;

  constructor(from: string, to: string) {
    this.from = from;
    this.to = to;
  }
}

const MATH_SYMBOL_REPLACEMENTS: MathReplacePair[] = [
  new MathReplacePair('\\alpha', 'α'),
  new MathReplacePair('\\beta', 'β'),
  new MathReplacePair('\\gamma', 'γ'),
  new MathReplacePair('\\delta', 'δ'),
  new MathReplacePair('\\varepsilon', 'ε'),
  new MathReplacePair('\\epsilon', 'ε'),
  new MathReplacePair('\\zeta', 'ζ'),
  new MathReplacePair('\\eta', 'η'),
  new MathReplacePair('\\theta', 'θ'),
  new MathReplacePair('\\lambda', 'λ'),
  new MathReplacePair('\\mu', 'μ'),
  new MathReplacePair('\\nu', 'ν'),
  new MathReplacePair('\\xi', 'ξ'),
  new MathReplacePair('\\pi', 'π'),
  new MathReplacePair('\\rho', 'ρ'),
  new MathReplacePair('\\sigma', 'σ'),
  new MathReplacePair('\\tau', 'τ'),
  new MathReplacePair('\\varphi', 'φ'),
  new MathReplacePair('\\phi', 'φ'),
  new MathReplacePair('\\chi', 'χ'),
  new MathReplacePair('\\psi', 'ψ'),
  new MathReplacePair('\\omega', 'ω'),
  new MathReplacePair('\\Gamma', 'Γ'),
  new MathReplacePair('\\Delta', 'Δ'),
  new MathReplacePair('\\Theta', 'Θ'),
  new MathReplacePair('\\Lambda', 'Λ'),
  new MathReplacePair('\\Pi', 'Π'),
  new MathReplacePair('\\Sigma', 'Σ'),
  new MathReplacePair('\\Phi', 'Φ'),
  new MathReplacePair('\\Psi', 'Ψ'),
  new MathReplacePair('\\Omega', 'Ω'),
  new MathReplacePair('\\infty', '∞'),
  new MathReplacePair('\\sum', '∑'),
  new MathReplacePair('\\prod', '∏'),
  new MathReplacePair('\\int', '∫'),
  new MathReplacePair('\\partial', '∂'),
  new MathReplacePair('\\nabla', '∇'),
  new MathReplacePair('\\pm', '±'),
  new MathReplacePair('\\mp', '∓'),
  new MathReplacePair('\\times', '×'),
  new MathReplacePair('\\cdot', '·'),
  new MathReplacePair('\\div', '÷'),
  new MathReplacePair('\\leq', '≤'),
  new MathReplacePair('\\le', '≤'),
  new MathReplacePair('\\geq', '≥'),
  new MathReplacePair('\\ge', '≥'),
  new MathReplacePair('\\neq', '≠'),
  new MathReplacePair('\\ne', '≠'),
  new MathReplacePair('\\approx', '≈'),
  new MathReplacePair('\\equiv', '≡'),
  new MathReplacePair('\\notin', '∉'),
  new MathReplacePair('\\in', '∈'),
  new MathReplacePair('\\subseteq', '⊆'),
  new MathReplacePair('\\subset', '⊂'),
  new MathReplacePair('\\cup', '∪'),
  new MathReplacePair('\\cap', '∩'),
  new MathReplacePair('\\forall', '∀'),
  new MathReplacePair('\\exists', '∃'),
  new MathReplacePair('\\Leftrightarrow', '⇔'),
  new MathReplacePair('\\Rightarrow', '⇒'),
  new MathReplacePair('\\Leftarrow', '⇐'),
  new MathReplacePair('\\rightarrow', '→'),
  new MathReplacePair('\\to', '→'),
  new MathReplacePair('\\leftarrow', '←'),
  new MathReplacePair('\\mapsto', '↦'),
  new MathReplacePair('\\ldots', '…'),
  new MathReplacePair('\\cdots', '⋯'),
  new MathReplacePair('\\dots', '…'),
  new MathReplacePair('\\left', ''),
  new MathReplacePair('\\right', ''),
  new MathReplacePair('\\quad', '  '),
  new MathReplacePair('\\,', ' '),
  new MathReplacePair('\\;', ' ')
];

function mapSuperscript(inner: string): string {
  const keys: string = '0123456789+-ni';
  const vals: string = '⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿⁱ';
  let out: string = '';
  for (let i = 0; i < inner.length; i++) {
    const idx: number = keys.indexOf(inner.charAt(i));
    if (idx < 0) {
      return '^' + inner;
    }
    out += vals.charAt(idx);
  }
  return out;
}

function mapSubscript(inner: string): string {
  const keys: string = '0123456789+-ijnk';
  const vals: string = '₀₁₂₃₄₅₆₇₈₉₊₋ᵢⱼₙₖ';
  let out: string = '';
  for (let i = 0; i < inner.length; i++) {
    const idx: number = keys.indexOf(inner.charAt(i));
    if (idx < 0) {
      return '_' + inner;
    }
    out += vals.charAt(idx);
  }
  return out;
}

/**
 * 1:1 复刻 Android `formatMathForNativeDisplay`：将常见 LaTeX 语法格式化为可读 Unicode 数学排版。
 */
export function formatMathForNativeDisplay(rawLatex: string): string {
  let s: string = rawLatex.trim();
  if (s.startsWith('$$') && s.endsWith('$$') && s.length >= 4) {
    s = s.slice(2, s.length - 2).trim();
  } else if (s.startsWith('$') && s.endsWith('$') && s.length >= 2) {
    s = s.slice(1, s.length - 1).trim();
  }

  for (let pass = 0; pass < 3; pass++) {
    s = s.replace(/\\frac\{([^{}]+)\}\{([^{}]+)\}/g, (_all: string, nRaw: string, dRaw: string): string => {
      const num: string = (nRaw ?? '').trim();
      const den: string = (dRaw ?? '').trim();
      const left: string = (num.includes(' ') || num.includes('+') || num.includes('-')) ? '(' + num + ')' : num;
      const right: string = (den.includes(' ') || den.includes('+') || den.includes('-')) ? '(' + den + ')' : den;
      return left + ' / ' + right;
    });
  }

  s = s.replace(/\\sqrt\{([^{}]+)\}/g, (_all: string, inner: string): string => '√(' + (inner ?? '').trim() + ')');
  s = s.replace(/\\(?:text|mathrm|mathbf|operatorname)\{([^{}]+)\}/g, (_all: string, inner: string): string => (inner ?? ''));

  for (let i = 0; i < MATH_SYMBOL_REPLACEMENTS.length; i++) {
    const pair: MathReplacePair = MATH_SYMBOL_REPLACEMENTS[i];
    if (s.includes(pair.from)) {
      s = s.split(pair.from).join(pair.to);
    }
  }

  s = s.replace(/\^\{?([0-9+\-ni]+)\}?/g, (_all: string, inner: string): string => mapSuperscript(inner ?? ''));
  s = s.replace(/_\{?([0-9+\-ijnk]+)\}?/g, (_all: string, inner: string): string => mapSubscript(inner ?? ''));
  return s.replace(/\s{2,}/g, ' ').trim();
}

function copyTextToClipboard(text: string): boolean {
  try {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data);
    return true;
  } catch (_err) {
    return false;
  }
}

/**
 * 1:1 复刻 Android `TopicNotificationLevelDialog`。
 */
@Component
export struct TopicNotificationLevelDialog {
  @Prop currentLevel: number = 1;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSelectLevel: (level: number) => void = () => {};
  onDismiss: () => void = () => {};

  private scrimTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private sheetTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.move(TransitionEdge.BOTTOM)
        .combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 8 }) {
        Row() {
          Text('话题通知级别')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(NOTIF_LEVELS, (lv: NotifLevelSpec) => {
          Row({ space: 10 }) {
            LinDoIcon({
              name: lv.level === 3 ? 'BellSelected' : 'Bell',
              sizeVp: 16,
              color: this.currentLevel === lv.level ? this.palette.activeChipText : this.palette.inkSecondary
            })
            Column({ space: 2 }) {
              Text(lv.title)
                .fontSize(13.5)
                .fontWeight(600)
                .fontColor(this.currentLevel === lv.level ? this.palette.activeChipText : this.palette.inkPrimary)
              Text(lv.desc)
                .fontSize(11.5)
                .fontColor(this.palette.inkSecondary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.currentLevel === lv.level) {
              LinDoIcon({ name: 'Check', sizeVp: 16, color: this.palette.activeChipText })
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(12)
          .backgroundColor(this.currentLevel === lv.level ? this.palette.activeChipBg : this.palette.subtleSurface)
          .border({
            width: 0.6,
            color: this.currentLevel === lv.level
              ? withHexAlpha(this.palette.activeChipText, '66')
              : this.palette.hairline
          })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.onSelectLevel(lv.level);
            this.onDismiss();
          })
        }, (lv: NotifLevelSpec) => lv.level.toString() + '_' + (this.currentLevel === lv.level ? '1' : '0'))
      }
      .width('100%')
      .constraintSize({ maxWidth: 520, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 20 + this.bottomAvoidVp })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(this.sheetTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}

/**
 * 1:1 复刻 Android `AcademicPreviewDialog(isMermaid = true)`（Mermaid 结构化渲染预览与源码切换 + 复制）。
 */
@Component
export struct MermaidPreviewDialog {
  @Prop title: string = '渲染预览';
  @Prop sourceCode: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onCopy: (code: string) => void = () => {};
  onDismiss: () => void = () => {};

  private scrimTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private sheetTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.move(TransitionEdge.BOTTOM)
        .combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  @State private showRawSource: boolean = false;
  @State private copied: boolean = false;

  private previewModel(): MermaidPreviewModel {
    return CodeSyntaxHighlighter.parseMermaidPreview(this.sourceCode);
  }

  private isEdgeLine(step: string): boolean {
    return step.includes('→') || step.includes('->') || step.includes('-->');
  }

  private triggerCopy(): void {
    if (copyTextToClipboard(this.sourceCode)) {
      this.copied = true;
      setTimeout(() => {
        this.copied = false;
      }, 1600);
    }
    this.onCopy(this.sourceCode);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(this.title.length > 0 ? this.title : this.previewModel().diagramType)
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)

          Text(this.showRawSource ? '渲染视图' : '源码')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(this.palette.subtleSurface)
            .onClick(() => {
              this.showRawSource = !this.showRawSource;
            })

          Text(this.copied ? '已复制' : '复制')
            .fontSize(12)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(this.palette.activeChipBg)
            .onClick(() => {
              this.triggerCopy();
            })

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Scroll() {
          if (this.showRawSource) {
            Text(this.sourceCode)
              .fontSize(13)
              .lineHeight(20)
              .fontFamily('monospace')
              .fontColor(this.palette.inkPrimary)
              .width('100%')
              .padding(12)
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .copyOption(CopyOptions.LocalDevice)
          } else {
            Column({ space: 8 }) {
              Text(this.previewModel().diagramType)
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.palette.activeChipText)
                .width('100%')

              Column({ space: 8 }) {
                ForEach(this.previewModel().lines, (line: string, idx: number) => {
                  Row({ space: 8 }) {
                    Text((idx + 1).toString())
                      .fontSize(11)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.activeChipText)
                      .width(20)
                    Text(line)
                      .fontSize(13)
                      .lineHeight(19)
                      .fontColor(this.palette.inkPrimary)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                  .borderRadius(8)
                  .backgroundColor(
                    this.isEdgeLine(line)
                      ? this.palette.cardSurface
                      : withHexAlpha(this.palette.activeChipBg, '8C')
                  )
                  .border({ width: 0.5, color: this.palette.hairline })
                  .alignItems(VerticalAlign.Center)
                }, (line: string, idx: number) => idx.toString() + '_' + line)
              }
              .width('100%')
              .padding(14)
              .borderRadius(12)
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: 0.6, color: this.palette.hairline })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .constraintSize({ maxHeight: 380 })
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .width('100%')
      .constraintSize({ maxWidth: 600, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 20 + this.bottomAvoidVp })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(this.sheetTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}

/**
 * 1:1 复刻 Android `AcademicPreviewDialog(isMermaid = false)`（数学公式 Unicode 渲染视图 + 源码切换 + 一键复制）。
 */
@Component
export struct AcademicPreviewDialog {
  @Prop title: string = '数学公式';
  @Prop latexCode: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onCopy: (code: string) => void = () => {};
  onDismiss: () => void = () => {};

  private scrimTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private sheetTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.move(TransitionEdge.BOTTOM)
        .combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  @State private showRawSource: boolean = false;
  @State private copied: boolean = false;

  private triggerCopy(): void {
    if (copyTextToClipboard(this.latexCode)) {
      this.copied = true;
      setTimeout(() => {
        this.copied = false;
      }, 1600);
    }
    this.onCopy(this.latexCode);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Code', sizeVp: 18, color: this.palette.brandGold })
          Text(this.title.length > 0 ? this.title : '数学公式')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)

          Text(this.showRawSource ? '渲染视图' : '源码')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(this.palette.subtleSurface)
            .onClick(() => {
              this.showRawSource = !this.showRawSource;
            })

          Text(this.copied ? '已复制' : '复制')
            .fontSize(12)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(this.palette.activeChipBg)
            .onClick(() => {
              this.triggerCopy();
            })

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (this.showRawSource) {
          Scroll() {
            Text(this.latexCode)
              .fontSize(13)
              .lineHeight(20)
              .fontFamily('monospace')
              .fontColor(this.palette.inkPrimary)
              .width('100%')
              .copyOption(CopyOptions.LocalDevice)
          }
          .constraintSize({ maxHeight: 320 })
          .padding(12)
          .borderRadius(10)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.6, color: this.palette.hairline })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        } else {
          Scroll() {
            Row() {
              Text(formatMathForNativeDisplay(this.latexCode))
                .fontSize(18)
                .lineHeight(28)
                .fontFamily('serif')
                .fontStyle(FontStyle.Italic)
                .fontColor(this.palette.inkPrimary)
                .copyOption(CopyOptions.LocalDevice)
            }
            .constraintSize({ minWidth: '100%' })
            .justifyContent(FlexAlign.Center)
            .padding({ left: 18, right: 18, top: 20, bottom: 20 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .borderRadius(12)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.6, color: this.palette.hairline })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 600, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 20 + this.bottomAvoidVp })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(this.sheetTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}

/**
 * 1:1 复刻 Android `FootnotePopoverDialog`。
 */
@Component
export struct FootnotePopoverDialog {
  @Prop footnote: FootnoteDefinition = new FootnoteDefinition('', '脚注', '');
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onDismiss: () => void = () => {};

  private scrimTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private cardTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 10 }) {
        Row() {
          Text(this.footnote.label)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Text(this.footnote.text)
          .fontSize(14)
          .lineHeight(22)
          .fontColor(this.palette.inkBody)
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('90%')
      .constraintSize({ maxWidth: 440 })
      .padding(16)
      .borderRadius(16)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.6, color: this.palette.hairline })
      .transition(this.cardTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}

/**
 * 1:1 复刻 Android `InlineAudioPlayerBar`。
 */
@Component
export struct InlineAudioPlayerBar {
  @Prop label: string = '';
  @Prop url: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onOpenExternal: (url: string) => void = () => {};

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        Text('▶')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onAccent)
          .padding({ left: 2 })
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(this.palette.brandGold)
      .onClick(() => {
        if (this.url.length > 0) {
          this.onOpenExternal(this.url);
        }
      })

      Column({ space: 2 }) {
        Text(this.label.trim().length > 0 ? this.label.trim() : '音频附件')
          .fontSize(13)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('点击播放音频')
          .fontSize(11.2)
          .fontColor(this.palette.inkTertiary)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.url.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ExternalLink', sizeVp: 15, color: this.palette.inkSecondary })
        }
        .width(30)
        .height(30)
        .onClick(() => {
          this.onOpenExternal(this.url);
        })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(12)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.6, color: this.palette.hairline })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.url.length > 0) {
        this.onOpenExternal(this.url);
      }
    })
  }
}

/**
 * 1:1 复刻 Android `InlineVideoPlayerCard`：
 * - 深黑预览区 + 封面图（若提供 posterUrl）+ 底部暗角遮罩 + 54vp 圆形播放键；
 * - 直链 mp4/webm/m3u8/mov 支持点击切换原生 `Video` 内嵌播放，底部保留「全屏 / 外部播放」入口。
 */
@Component
export struct InlineVideoPlayerCard {
  @Prop label: string = '';
  @Prop url: string = '';
  @Prop posterUrl: string = '';
  @Prop mediaKind: string = 'video';
  @Prop mimeType: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onOpenExternal: (url: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private playingInline: boolean = false;
  @State private resolvingShortUrl: boolean = false;
  @State private inlinePlayError: boolean = false;
  @State private resolvedVideoSrc: string = '';
  @State private posterLoaded: boolean = false;
  @State private posterFailed: boolean = false;
  private videoController: VideoController = new VideoController();
  private resolveReqSeq: number = 0;

  private isDirectPlayableVideo(): boolean {
    if (this.mediaKind !== 'video') {
      return false;
    }
    const lower: string = this.url.trim().toLowerCase();
    if (!lower.startsWith('https://') && !lower.startsWith('http://')) {
      return false;
    }
    if (this.mimeType.trim().toLowerCase().startsWith('video/') || lower.includes('/uploads/short-url/')) {
      return true;
    }
    const cleanPath: string = lower.split('#')[0].split('?')[0];
    return cleanPath.endsWith('.mp4') || cleanPath.endsWith('.webm') ||
      cleanPath.endsWith('.mov') || cleanPath.endsWith('.m3u8') || cleanPath.endsWith('.m4v');
  }

  private effectiveVideoUrl(): string {
    return this.resolvedVideoSrc.length > 0 ? this.resolvedVideoSrc : this.url;
  }

  private async startInlinePlayback(): Promise<void> {
    if (this.resolvingShortUrl) {
      return;
    }
    this.inlinePlayError = false;
    const raw: string = this.url.trim();
    if (raw.toLowerCase().includes('/uploads/short-url/') && this.resolvedVideoSrc.length === 0) {
      const seq: number = ++this.resolveReqSeq;
      this.resolvingShortUrl = true;
      let resolved: string = '';
      try {
        resolved = await DiscourseClient.resolveUploadShortUrl(raw);
      } catch (_err) {
        resolved = '';
      }
      if (seq !== this.resolveReqSeq) {
        return;
      }
      this.resolvingShortUrl = false;
      this.resolvedVideoSrc = resolved.length > 0 ? resolved : raw;
    } else if (this.resolvedVideoSrc.length === 0) {
      this.resolvedVideoSrc = raw;
    }
    this.playingInline = true;
  }

  private copyVideoDirectUrl(): void {
    const target: string = this.effectiveVideoUrl().trim();
    if (target.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, target);
      pasteboard.getSystemPasteboard().setData(data);
      this.onToast('已复制视频链接');
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private hasPoster(): boolean {
    return this.posterUrl.trim().length > 0 && !this.posterFailed;
  }

  private footerText(): string {
    if (this.resolvingShortUrl) {
      return '正在解析视频直链…';
    }
    if (this.playingInline) {
      return '正在内嵌播放';
    }
    if (this.inlinePlayError) {
      return '内置播放暂不支持该视频格式';
    }
    const clean: string = this.label.trim();
    if (clean.length > 0 && clean !== '视频 / 嵌入式内容' && !clean.toLowerCase().endsWith('.xz')) {
      return clean;
    }
    return this.mediaKind === 'iframe' ? '嵌入式视频' : '视频预览';
  }

  private centerFallbackText(): string {
    if (this.resolvingShortUrl) {
      return '正在解析视频…';
    }
    const clean: string = this.label.trim();
    if (clean.length > 0 && clean !== '视频 / 嵌入式内容' && !clean.toLowerCase().endsWith('.xz')) {
      return clean;
    }
    if (this.isDirectPlayableVideo()) {
      return '点击播放视频';
    }
    return '视频内容';
  }

  build() {
    Column() {
      if (this.playingInline && this.isDirectPlayableVideo()) {
        Video({
          src: this.effectiveVideoUrl(),
          controller: this.videoController
        })
          .width('100%')
          .height(220)
          .autoPlay(true)
          .controls(true)
          .objectFit(ImageFit.Contain)
          .backgroundColor('#111318')
          .onError(() => {
            this.playingInline = false;
            this.inlinePlayError = true;
          })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          if (this.hasPoster()) {
            EchImage({
              url: this.posterUrl,
              imgWidth: '100%',
              imgHeight: 205,
              fit: ImageFit.Cover,
              placeholderBg: '#111318',
              onLoadSuccess: () => {
                this.posterLoaded = true;
              },
              onLoadFailed: () => {
                this.posterLoaded = false;
                this.posterFailed = true;
              }
            })
          }

          if (this.posterLoaded) {
            Column()
              .width('100%')
              .height('100%')
              .linearGradient({
                direction: GradientDirection.Bottom,
                colors: [['#14000000', 0.0], ['#29000000', 0.5], ['#6B000000', 1.0]]
              })
          }

          if (this.inlinePlayError) {
            Column({ space: 10 }) {
              Text('内置播放器暂不支持该视频编码')
                .fontSize(12.5)
                .fontColor('#F3F4F6')
                .textAlign(TextAlign.Center)
              Row({ space: 10 }) {
                Text('外部打开')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(999)
                  .backgroundColor('#33FFFFFF')
                  .border({ width: 0.6, color: '#66FFFFFF' })
                  .onClick(() => {
                    const target: string = this.effectiveVideoUrl();
                    if (target.length > 0) {
                      this.onOpenExternal(target);
                    }
                  })
                Text('复制直链')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E5E7EB')
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(999)
                  .backgroundColor('#1FFFFFFF')
                  .border({ width: 0.6, color: '#40FFFFFF' })
                  .onClick(() => {
                    this.copyVideoDirectUrl();
                  })
              }
            }
            .padding({ left: 16, right: 16 })
            .alignItems(HorizontalAlign.Center)
          } else {
            Column({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                Text('▶')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 2 })
              }
              .width(54)
              .height(54)
              .borderRadius(27)
              .backgroundColor(this.posterLoaded ? '#85000000' : '#33FFFFFF')
              .border({
                width: this.posterLoaded ? 1.2 : 1,
                color: this.posterLoaded ? '#D9FFFFFF' : '#73FFFFFF'
              })

              if (!this.posterLoaded) {
                Text(this.centerFallbackText())
                  .fontSize(12.5)
                  .fontColor('#E6FFFFFF')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding({ left: 16, right: 16 })
              }
            }
            .alignItems(HorizontalAlign.Center)
          }
        }
        .width('100%')
        .height(205)
        .backgroundColor('#111318')
        .onClick(() => {
          if (this.inlinePlayError) {
            return;
          }
          if (this.isDirectPlayableVideo()) {
            this.startInlinePlayback();
          } else if (this.url.length > 0) {
            this.onOpenExternal(this.effectiveVideoUrl());
          }
        })
      }

      Row({ space: 8 }) {
        Text(this.footerText())
          .fontSize(11.8)
          .fontColor(this.palette.inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.url.length > 0) {
          Text('全屏 / 外部播放')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              this.playingInline = false;
              this.onOpenExternal(this.effectiveVideoUrl());
            })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 8, top: 6, bottom: 6 })
      .backgroundColor(this.palette.subtleSurface)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .borderRadius(12)
    .clip(true)
    .backgroundColor('#111318')
    .border({ width: 0.6, color: this.palette.hairline })
  }
}

/**
 * 1:1 复刻 Android `ExternalLinkSafetyDialog`（非 linux.do 外链安全确认、仿冒/短链风险告警与信任记忆）。
 */
@Component
export struct ExternalLinkSafetyDialog {
  @Prop assessment: ExternalUrlAssessment = new ExternalUrlAssessment(ExternalUrlSafetyTier.STANDARD, '', '', true, '');
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onOpenOnce: (url: string) => void = () => {};
  onTrustAndOpen: (host: string, url: string) => void = () => {};
  onCopyUrl: (url: string) => void = () => {};
  onDismiss: () => void = () => {};

  private scrimTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private cardTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private isBlocked(): boolean {
    return this.assessment.tier === ExternalUrlSafetyTier.BLOCKED;
  }

  private isRisky(): boolean {
    return this.assessment.tier === ExternalUrlSafetyTier.RISKY;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 14 }) {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: this.isBlocked() || this.isRisky() ? 'AlertTriangle' : 'ExternalLink',
              sizeVp: 19,
              color: this.isBlocked() ? '#EF4444' : (this.isRisky() ? '#F59E0B' : this.palette.brandGold)
            })
          }
          .width(36)
          .height(36)
          .borderRadius(10)
          .backgroundColor(withHexAlpha(
            this.isBlocked() ? '#EF4444' : (this.isRisky() ? '#F59E0B' : this.palette.brandGold),
            '18'
          ))

          Column({ space: 2 }) {
            Text(this.isBlocked() ? '已拦截风险链接' : (this.isRisky() ? '即将离开 LINUX DO（注意风险）' : '即将访问外部网站'))
              .fontSize(15.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            if (this.assessment.hostname.length > 0) {
              Text(this.assessment.hostname)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isBlocked() ? '#EF4444' : this.palette.activeChipText)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.assessment.riskReason.length > 0) {
          Text(this.assessment.riskReason)
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor(this.isBlocked() ? '#EF4444' : '#D97706')
            .width('100%')
            .padding(10)
            .borderRadius(10)
            .backgroundColor(withHexAlpha(this.isBlocked() ? '#EF4444' : '#F59E0B', '14'))
        }

        Text(this.assessment.normalizedUrl)
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.palette.inkSecondary)
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding(10)
          .borderRadius(10)
          .backgroundColor(this.palette.subtleSurface)

        Column({ space: 8 }) {
          if (!this.isBlocked()) {
            Row({ space: 8 }) {
              Button('打开链接')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.onOpenOnce(this.assessment.normalizedUrl);
                })

              if (this.assessment.canRememberHost && this.assessment.hostname.length > 0) {
                Button('信任该域名')
                  .type(ButtonType.Capsule)
                  .layoutWeight(1)
                  .height(40)
                  .backgroundColor(this.palette.activeChipBg)
                  .fontColor(this.palette.activeChipText)
                  .fontSize(13)
                  .fontWeight(600)
                  .onClick(() => {
                    this.onTrustAndOpen(this.assessment.hostname, this.assessment.normalizedUrl);
                  })
              }
            }
            .width('100%')
          }

          Row({ space: 8 }) {
            Button('复制链接')
              .type(ButtonType.Capsule)
              .layoutWeight(1)
              .height(38)
              .backgroundColor(this.palette.subtleSurface)
              .fontColor(this.palette.inkPrimary)
              .fontSize(13)
              .onClick(() => {
                this.onCopyUrl(this.assessment.normalizedUrl);
              })

            Button('取消')
              .type(ButtonType.Capsule)
              .layoutWeight(1)
              .height(38)
              .backgroundColor(this.palette.subtleSurface)
              .fontColor(this.palette.inkSecondary)
              .fontSize(13)
              .onClick(() => {
                this.onDismiss();
              })
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('88%')
      .constraintSize({ maxWidth: 360 })
      .padding(18)
      .borderRadius(20)
      .backgroundColor(this.palette.elevatedCardSurface)
      .border({ width: 0.6, color: this.palette.hairline })
      .transition(this.cardTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}
