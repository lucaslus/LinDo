export class HighlightSpan {
  text: string;
  colorHex: string;
  bold: boolean;
  italic: boolean;

  constructor(text: string, colorHex: string = '', bold: boolean = false, italic: boolean = false) {
    this.text = text;
    this.colorHex = colorHex;
    this.bold = bold;
    this.italic = italic;
  }
}

export class MermaidPreviewModel {
  diagramType: string;
  lines: string[];

  constructor(diagramType: string, lines: string[]) {
    this.diagramType = diagramType;
    this.lines = lines;
  }
}

class SyntaxPalette {
  keyword: string;
  str: string;
  num: string;
  comment: string;
  prop: string;
  literal: string;
  diffAdd: string;
  diffDel: string;
  diffMeta: string;

  constructor(
    keyword: string,
    str: string,
    num: string,
    comment: string,
    prop: string,
    literal: string,
    diffAdd: string,
    diffDel: string,
    diffMeta: string
  ) {
    this.keyword = keyword;
    this.str = str;
    this.num = num;
    this.comment = comment;
    this.prop = prop;
    this.literal = literal;
    this.diffAdd = diffAdd;
    this.diffDel = diffDel;
    this.diffMeta = diffMeta;
  }
}

const DARK_SYNTAX: SyntaxPalette = new SyntaxPalette(
  '#C678DD', '#98C379', '#D19A66', '#7F848E', '#E06C75', '#56B6C2', '#98C379', '#E06C75', '#61AFEF'
);
const LIGHT_SYNTAX: SyntaxPalette = new SyntaxPalette(
  '#CF222E', '#0A3069', '#0550AE', '#6E7781', '#116329', '#0550AE', '#116329', '#CF222E', '#0550AE'
);

const COMMON_KEYWORDS: Set<string> = new Set<string>([
  'fun', 'val', 'var', 'class', 'object', 'interface', 'enum', 'sealed', 'data', 'override',
  'private', 'public', 'protected', 'internal', 'suspend', 'inline', 'return', 'if', 'else',
  'when', 'for', 'while', 'do', 'try', 'catch', 'finally', 'throw', 'import', 'package',
  'function', 'const', 'let', 'async', 'await', 'export', 'default', 'from', 'type', 'extends',
  'implements', 'new', 'switch', 'case', 'break', 'continue', 'def', 'elif', 'lambda', 'with',
  'as', 'pass', 'yield', 'raise', 'fn', 'pub', 'struct', 'impl', 'trait', 'match', 'mut', 'use',
  'mod', 'crate', 'ref', 'move', 'select', 'insert', 'update', 'delete', 'where', 'join', 'left',
  'right', 'inner', 'outer', 'group', 'order', 'by', 'limit', 'into', 'values', 'create', 'table',
  'alter', 'drop', 'index', 'and', 'or', 'not', 'in', 'is', 'echo', 'local', 'then',
  'fi', 'esac', 'done', 'func', 'go', 'defer', 'chan', 'range', 'static', 'void', 'final'
]);

const COMMON_LITERALS: Set<string> = new Set<string>([
  'true', 'false', 'null', 'nil', 'none', 'undefined', 'this', 'self', 'super'
]);

const HASH_COMMENT_LANGS: Set<string> = new Set<string>([
  '', 'py', 'python', 'sh', 'bash', 'zsh', 'shell', 'yaml', 'yml', 'toml',
  'ruby', 'rb', 'perl', 'r', 'dockerfile', 'ini', 'conf'
]);

const DASH_COMMENT_LANGS: Set<string> = new Set<string>(['sql', 'lua', 'haskell']);

/**
 * 120Hz 安全零依赖代码语法高亮分词器（1:1 对齐 Android `CodeSyntaxHighlighter.kt`）。
 */
export class CodeSyntaxHighlighter {
  static readonly MAX_HIGHLIGHT_CHARS: number = 20000;
  private static readonly MAX_TOKEN_CACHE: number = 64;
  private static tokenCache: Map<string, HighlightSpan[]> = new Map<string, HighlightSpan[]>();

  private static fastCodeHash(raw: string): number {
    let h: number = 2166136261;
    for (let i = 0; i < raw.length; i++) {
      h = Math.imul(h ^ raw.charCodeAt(i), 16777619) >>> 0;
    }
    return h >>> 0;
  }

  static isMermaidLanguage(language: string): boolean {
    const norm: string = language.trim().toLowerCase();
    return norm === 'mermaid' || norm === 'mmd';
  }

  static parseMermaidPreview(code: string): MermaidPreviewModel {
    const rawLines: string[] = [];
    const splitLines: string[] = code.split(/\r?\n/);
    for (let i = 0; i < splitLines.length; i++) {
      const t: string = splitLines[i].trim();
      if (t.length > 0 && !t.startsWith('%%')) {
        rawLines.push(t);
      }
    }
    const header: string = rawLines.length > 0 ? rawLines[0].toLowerCase() : '';
    let diagramType: string = 'Mermaid 图表';
    if (header.startsWith('sequencediagram')) {
      diagramType = '时序图 (Sequence)';
    } else if (header.startsWith('flowchart') || header.startsWith('graph')) {
      diagramType = '流程图 (Flowchart)';
    } else if (header.startsWith('statediagram')) {
      diagramType = '状态图 (State)';
    } else if (header.startsWith('classdiagram')) {
      diagramType = '类图 (Class)';
    } else if (header.startsWith('erdiagram')) {
      diagramType = 'ER 关系图';
    } else if (header.startsWith('gantt')) {
      diagramType = '甘特图 (Gantt)';
    } else if (header.startsWith('pie')) {
      diagramType = '饼图 (Pie)';
    } else if (header.startsWith('mindmap')) {
      diagramType = '思维导图 (Mindmap)';
    }

    const bodyLines: string[] = [];
    for (let i = 1; i < rawLines.length && bodyLines.length < 16; i++) {
      bodyLines.push(
        rawLines[i]
          .replace(/-->/g, ' → ')
          .replace(/-\.->/g, ' ⇢ ')
          .replace(/==>/g, ' ⇒ ')
          .replace(/---/g, ' — ')
          .replace(/->>/g, ' → ')
          .replace(/-->>/g, ' ⇢ ')
      );
    }
    return new MermaidPreviewModel(diagramType, bodyLines);
  }

  static tokenize(code: string, language: string, isDark: boolean): HighlightSpan[] {
    if (code.length === 0) {
      return [];
    }
    if (code.length > CodeSyntaxHighlighter.MAX_HIGHLIGHT_CHARS) {
      return [new HighlightSpan(code)];
    }
    const colors: SyntaxPalette = isDark ? DARK_SYNTAX : LIGHT_SYNTAX;
    const lang: string = language.trim().toLowerCase();
    const cacheKey: string = (isDark ? '1|' : '0|') + lang + '|' + code.length.toString() + '|' +
      CodeSyntaxHighlighter.fastCodeHash(code).toString(36);
    const cached: HighlightSpan[] | undefined = CodeSyntaxHighlighter.tokenCache.get(cacheKey);
    if (cached !== undefined) {
      CodeSyntaxHighlighter.tokenCache.delete(cacheKey);
      CodeSyntaxHighlighter.tokenCache.set(cacheKey, cached);
      return cached;
    }

    let spans: HighlightSpan[];
    if (lang === 'diff' || lang === 'patch') {
      spans = CodeSyntaxHighlighter.tokenizeDiff(code, colors);
    } else if (lang === 'json' || lang === 'jsonc' || lang === 'json5') {
      spans = CodeSyntaxHighlighter.tokenizeJson(code, colors);
    } else {
      spans = CodeSyntaxHighlighter.tokenizeCode(code, lang, colors);
    }
    if (CodeSyntaxHighlighter.tokenCache.size >= CodeSyntaxHighlighter.MAX_TOKEN_CACHE) {
      const oldest: string | undefined = CodeSyntaxHighlighter.tokenCache.keys().next().value;
      if (oldest !== undefined) {
        CodeSyntaxHighlighter.tokenCache.delete(oldest);
      }
    }
    CodeSyntaxHighlighter.tokenCache.set(cacheKey, spans);
    return spans;
  }

  private static tokenizeDiff(code: string, colors: SyntaxPalette): HighlightSpan[] {
    const spans: HighlightSpan[] = [];
    const lines: string[] = code.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const suffix: string = i < lines.length - 1 ? '\n' : '';
      if (line.startsWith('@@') || line.startsWith('diff ')) {
        spans.push(new HighlightSpan(line + suffix, colors.diffMeta, true, false));
      } else if (line.startsWith('+') && !line.startsWith('+++')) {
        spans.push(new HighlightSpan(line + suffix, colors.diffAdd, false, false));
      } else if (line.startsWith('-') && !line.startsWith('---')) {
        spans.push(new HighlightSpan(line + suffix, colors.diffDel, false, false));
      } else {
        spans.push(new HighlightSpan(line + suffix));
      }
    }
    return spans;
  }

  private static tokenizeJson(code: string, colors: SyntaxPalette): HighlightSpan[] {
    const spans: HighlightSpan[] = [];
    const re: RegExp = /("(?:\\.|[^"\\])*")\s*(?=:)|("(?:\\.|[^"\\])*")|\b(true|false|null)\b|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)/g;
    let cursor: number = 0;
    let m: RegExpExecArray | null = re.exec(code);
    while (m !== null) {
      if (m.index > cursor) {
        spans.push(new HighlightSpan(code.slice(cursor, m.index)));
      }
      if (m[1] !== undefined) {
        const g1: string = m[1] ?? '';
        spans.push(new HighlightSpan(g1, colors.prop, false, false));
        cursor = m.index + g1.length;
        // preserve any whitespace between key and colon
        const fullEnd: number = m.index + m[0].length;
        if (fullEnd > cursor) {
          spans.push(new HighlightSpan(code.slice(cursor, fullEnd)));
          cursor = fullEnd;
        }
      } else if (m[2] !== undefined) {
        spans.push(new HighlightSpan(m[2] ?? '', colors.str, false, false));
        cursor = m.index + m[0].length;
      } else if (m[3] !== undefined) {
        spans.push(new HighlightSpan(m[3] ?? '', colors.literal, true, false));
        cursor = m.index + m[0].length;
      } else if (m[4] !== undefined) {
        spans.push(new HighlightSpan(m[4] ?? '', colors.num, false, false));
        cursor = m.index + m[0].length;
      } else {
        spans.push(new HighlightSpan(m[0]));
        cursor = m.index + m[0].length;
      }
      if (re.lastIndex === m.index) {
        re.lastIndex++;
      }
      m = re.exec(code);
    }
    if (cursor < code.length) {
      spans.push(new HighlightSpan(code.slice(cursor)));
    }
    return spans;
  }

  private static tokenizeCode(code: string, lang: string, colors: SyntaxPalette): HighlightSpan[] {
    const allowHash: boolean = HASH_COMMENT_LANGS.has(lang);
    const allowDash: boolean = DASH_COMMENT_LANGS.has(lang);
    const spans: HighlightSpan[] = [];
    const re: RegExp = /(\/\/[^\n]*|#[^\n]*|--[^\n]*|\/\*[\s\S]*?\*\/)|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`)|\b(0x[0-9a-fA-F]+|\d+(?:\.\d+)?)\b|\b([A-Za-z_][A-Za-z0-9_]*)\b/g;
    let cursor: number = 0;
    let m: RegExpExecArray | null = re.exec(code);
    while (m !== null) {
      if (m.index > cursor) {
        spans.push(new HighlightSpan(code.slice(cursor, m.index)));
      }
      if (m[1] !== undefined) {
        const text: string = m[1] ?? '';
        const valid: boolean = text.startsWith('//') || text.startsWith('/*') ||
          (text.startsWith('#') && allowHash) ||
          (text.startsWith('--') && allowDash);
        if (valid) {
          spans.push(new HighlightSpan(text, colors.comment, false, true));
        } else {
          spans.push(new HighlightSpan(text));
        }
      } else if (m[2] !== undefined) {
        spans.push(new HighlightSpan(m[2] ?? '', colors.str, false, false));
      } else if (m[3] !== undefined) {
        spans.push(new HighlightSpan(m[3] ?? '', colors.num, false, false));
      } else if (m[4] !== undefined) {
        const ident: string = m[4] ?? '';
        const word: string = ident.toLowerCase();
        if (COMMON_KEYWORDS.has(word)) {
          spans.push(new HighlightSpan(ident, colors.keyword, true, false));
        } else if (COMMON_LITERALS.has(word)) {
          spans.push(new HighlightSpan(ident, colors.literal, true, false));
        } else {
          spans.push(new HighlightSpan(ident));
        }
      } else {
        spans.push(new HighlightSpan(m[0]));
      }
      cursor = m.index + m[0].length;
      if (re.lastIndex === m.index) {
        re.lastIndex++;
      }
      m = re.exec(code);
    }
    if (cursor < code.length) {
      spans.push(new HighlightSpan(code.slice(cursor)));
    }
    return spans;
  }
}
