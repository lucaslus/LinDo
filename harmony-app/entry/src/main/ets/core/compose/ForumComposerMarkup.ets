/**
 * Discourse 富文本与论坛创作模板生成引擎（1:1 对齐 Android `ForumComposerMarkup.kt` + `ForumTemplate.kt`）。
 */
export enum ForumMarkupKind {
  TOC = 'toc',
  SCROLL = 'scroll',
  MERMAID = 'mermaid',
  GRAPHVIZ = 'graphviz',
  FOOTNOTE = 'footnote',
  AI_QUOTE = 'ai_quote',
  AI_CODE = 'ai_code',
  AI_DETAILS = 'ai_details'
}

export class ChartRowSpec {
  label: string = '';
  value: string = '';

  constructor(label: string = '', value: string = '') {
    this.label = label;
    this.value = value;
  }
}

export class ForumComposerMarkup {
  static buildForumMarkup(kind: ForumMarkupKind, selected: string = ''): string {
    const clean: string = selected.trim();
    const body: string = clean.length > 0 ? clean : '内容';
    switch (kind) {
      case ForumMarkupKind.TOC:
        return '<div data-theme-toc="true">' + (clean.length > 0 ? clean : ' ') + '</div>';
      case ForumMarkupKind.SCROLL:
        return '<div data-theme-scrollable="true">\n\n' + body + '\n\n</div>';
      case ForumMarkupKind.MERMAID:
        return '```mermaid\n' + (clean.length > 0 ? clean : 'graph TD\n    A[开始] --> B[结束]') + '\n```';
      case ForumMarkupKind.GRAPHVIZ:
        return '[graphviz]\n' + (clean.length > 0 ? clean : 'digraph { A -> B }') + '\n[/graphviz]';
      case ForumMarkupKind.FOOTNOTE:
        return '^[' + (clean.length > 0 ? clean : '脚注内容') + ']';
      case ForumMarkupKind.AI_QUOTE: {
        const lines: string[] = body.split('\n');
        const quoted: string[] = [];
        for (let i = 0; i < lines.length; i++) {
          quoted.push('> ' + lines[i]);
        }
        return '> [!AI]\n' + quoted.join('\n');
      }
      case ForumMarkupKind.AI_DETAILS:
        return '[details="摘要" ai]\n' + body + '\n[/details]';
      case ForumMarkupKind.AI_CODE: {
        let maxTicks: number = 2;
        const m: RegExpMatchArray | null = body.match(/`+/g);
        if (m !== null) {
          for (let i = 0; i < m.length; i++) {
            if (m[i].length > maxTicks) {
              maxTicks = m[i].length;
            }
          }
        }
        const fence: string = '`'.repeat(maxTicks + 1);
        return fence + ' text ai\n' + body + '\n' + fence;
      }
    }
  }

  static buildTableMarkup(cols: number, rows: number): string {
    const safeCols: number = Math.max(2, Math.min(8, cols));
    const safeRows: number = Math.max(1, Math.min(12, rows));
    const headerCells: string[] = [];
    const sepCells: string[] = [];
    for (let c = 1; c <= safeCols; c++) {
      headerCells.push(' 列 ' + c.toString() + ' ');
      sepCells.push(' --- ');
    }
    const out: string[] = [
      '|' + headerCells.join('|') + '|',
      '|' + sepCells.join('|') + '|'
    ];
    for (let r = 1; r <= safeRows; r++) {
      const cells: string[] = [];
      for (let c = 1; c <= safeCols; c++) {
        cells.push(' 内容 ');
      }
      out.push('|' + cells.join('|') + '|');
    }
    return out.join('\n');
  }

  static buildPollMarkup(
    type: 'regular' | 'multiple',
    results: 'always' | 'on_vote' | 'on_close',
    isPublic: boolean,
    options: string[],
    minPick: number = 1,
    maxPick: number = 2
  ): string {
    const cleanOpts: string[] = [];
    for (let i = 0; i < options.length; i++) {
      const o: string = options[i].trim();
      if (o.length > 0) {
        cleanOpts.push('* ' + o);
      }
    }
    if (cleanOpts.length < 2) {
      cleanOpts.push('* 选项 A');
      cleanOpts.push('* 选项 B');
    }
    let header: string = '[poll type=' + type + ' results=' + results + ' public=' + (isPublic ? 'true' : 'false');
    if (type === 'multiple') {
      header += ' min=' + Math.max(1, minPick).toString() + ' max=' + Math.max(minPick, Math.min(cleanOpts.length, maxPick)).toString();
    }
    header += ']';
    return header + '\n' + cleanOpts.join('\n') + '\n[/poll]';
  }

  static buildCalloutMarkup(kind: 'NOTE' | 'TIP' | 'IMPORTANT' | 'WARNING' | 'CAUTION', body: string = ''): string {
    const clean: string = body.trim().length > 0 ? body.trim() : '这里填写提示说明内容';
    const lines: string[] = clean.split('\n');
    const out: string[] = ['> [!' + kind + ']'];
    for (let i = 0; i < lines.length; i++) {
      out.push('> ' + lines[i]);
    }
    return out.join('\n');
  }

  static buildDetailsMarkup(summary: string, body: string = ''): string {
    const title: string = summary.trim().length > 0 ? summary.trim().replace(/"/g, '\'') : '点击展开详情';
    const content: string = body.trim().length > 0 ? body.trim() : '这里填写折叠内容';
    return '[details="' + title + '"]\n' + content + '\n[/details]';
  }

  static buildSpoilerMarkup(body: string = ''): string {
    const content: string = body.trim().length > 0 ? body.trim() : '剧透或隐藏内容';
    return '[spoiler]' + content + '[/spoiler]';
  }

  static buildKbdMarkup(keys: string = 'Ctrl + C'): string {
    const parts: string[] = keys.split('+');
    const out: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const k: string = parts[i].trim();
      if (k.length > 0) {
        out.push('<kbd>' + k + '</kbd>');
      }
    }
    return out.length > 0 ? out.join(' + ') : '<kbd>Enter</kbd>';
  }

  static buildMathBlockMarkup(expr: string = ''): string {
    const content: string = expr.trim().length > 0 ? expr.trim() : 'E = mc^2';
    return '$$\n' + content + '\n$$';
  }

  static wrapMarkup(name: string, attributesText: string, selected: string = ''): string | null {
    const cleanName: string = name.trim();
    if (cleanName.length > 0 && !/^[\w-]+$/.test(cleanName)) {
      return null;
    }
    const attrs: string[] = [];
    const lines: string[] = attributesText.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      const eq: number = line.indexOf('=');
      if (eq < 1) {
        return null;
      }
      const key: string = line.slice(0, eq).trim();
      const val: string = line.slice(eq + 1).trim();
      if (!/^[\w-]+$/.test(key) || val.length === 0 || /["\[\]\\]/.test(val)) {
        return null;
      }
      attrs.push(' ' + key + '="' + val + '"');
    }
    if (cleanName.length === 0 && attrs.length === 0) {
      return null;
    }
    const body: string = selected.trim().length > 0 ? selected.trim() : '内容';
    return '[wrap' + (cleanName.length > 0 ? '=' + cleanName : '') + attrs.join('') + ']\n' + body + '\n[/wrap]';
  }

  static buildChartMarkup(title: string, axisTitle: string, rows: ChartRowSpec[]): string | null {
    const attrs: string[] = ["type='horizontalBar'"];
    const cleanTitle: string = title.trim();
    const cleanAxis: string = axisTitle.trim();
    if (cleanTitle.length > 0) {
      const q: string = cleanTitle.includes("'") ? '"' : "'";
      attrs.push('title=' + q + cleanTitle.replace(/[\[\]\r\n]/g, '') + q);
    }
    if (cleanAxis.length > 0) {
      const q: string = cleanAxis.includes("'") ? '"' : "'";
      attrs.push('xAxisTitle=' + q + cleanAxis.replace(/[\[\]\r\n]/g, '') + q);
    }
    const dataLines: string[] = [];
    for (let i = 0; i < rows.length; i++) {
      const lbl: string = rows[i].label.trim();
      const val: string = rows[i].value.trim();
      if (lbl.length === 0 && val.length === 0) {
        continue;
      }
      if (lbl.length === 0 || /[|\[\]\r\n]/.test(lbl) || !/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$/.test(val)) {
        return null;
      }
      dataLines.push(lbl + ' | ' + val);
    }
    if (dataLines.length === 0) {
      return null;
    }
    return '[chart ' + attrs.join(' ') + ']\n' + dataLines.join('\n') + '\n[/chart]';
  }

  /**
   * 盘古之中英文排版间距优化（跳过代码块、内联代码、URL 与 Markdown 链接目标）。
   */
  static formatPanguSpacing(raw: string): string {
    const lines: string[] = raw.split('\n');
    let inFence: boolean = false;
    const out: string[] = [];
    const protectedTokenRe: RegExp = /`[^`]*`|https?:\/\/[^\s<>()]+|\]\([^)]+\)/g;
    const formatSegment = (seg: string): string => {
      let s: string = seg.replace(/([\u4e00-\u9fa5])([A-Za-z0-9])/g, '$1 $2');
      s = s.replace(/([A-Za-z0-9])([\u4e00-\u9fa5])/g, '$1 $2');
      return s;
    };
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i];
      if (/^\s*```/.test(line)) {
        inFence = !inFence;
        out.push(line);
        continue;
      }
      if (inFence) {
        out.push(line);
        continue;
      }
      protectedTokenRe.lastIndex = 0;
      let cursor: number = 0;
      let built: string = '';
      let m: RegExpExecArray | null = protectedTokenRe.exec(line);
      while (m !== null) {
        if (m.index > cursor) {
          built += formatSegment(line.slice(cursor, m.index));
        }
        built += m[0];
        cursor = m.index + m[0].length;
        if (protectedTokenRe.lastIndex === m.index) {
          protectedTokenRe.lastIndex += 1;
        }
        m = protectedTokenRe.exec(line);
      }
      if (cursor < line.length) {
        built += formatSegment(line.slice(cursor));
      }
      out.push(built);
    }
    return out.join('\n');
  }
}
