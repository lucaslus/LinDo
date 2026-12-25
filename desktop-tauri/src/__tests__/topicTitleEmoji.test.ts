import { describe, expect, it } from "vitest";
import { parseTopicTitleSegments, resolvePlainTopicTitle } from "../components/TopicTitleText";
import { registerCustomSiteEmojis } from "../lib/markdownPreview";

describe("TopicTitleText emoji parsing", () => {
  it("resolves standard Discourse shortcode emojis to Unicode while leaving URLs and ports intact", () => {
    expect(resolvePlainTopicTitle("分享一个好工具 :tada: :rocket: http://127.0.0.1:8080")).toBe(
      "分享一个好工具 🎉 🚀 http://127.0.0.1:8080"
    );
  });

  it("extracts custom Linux.do image emojis from fancyTitle while converting Twemoji shortcodes to Unicode", () => {
    const fancy =
      '太强了 <img src="https://cdn3.linux.do/images/emoji/twemoji/tada.png?v=12" title=":tada:" class="emoji" alt=":tada:"> ' +
      '<img src="/uploads/default/original/3X/a/b/custom.png" title=":bili_01:" class="emoji emoji-custom" alt=":bili_01:">';
    const segs = parseTopicTitleSegments("太强了 :tada: :bili_01:", fancy);
    expect(segs.some((s) => s.text === "🎉" && !s.emojiUrl)).toBe(true);
    const customSeg = segs.find((s) => s.emojiAlt === ":bili_01:");
    expect(customSeg?.emojiUrl).toBe("https://linux.do/uploads/default/original/3X/a/b/custom.png");
  });

  it("resolves registered custom site emoji shortcodes even when fancyTitle is absent", () => {
    registerCustomSiteEmojis([
      { name: "linuxdo_test_badge", url: "https://linux.do/uploads/custom/test.png" },
    ]);
    const segs = parseTopicTitleSegments("测试 :linuxdo_test_badge: 标题");
    expect(segs.find((s) => s.emojiAlt === ":linuxdo_test_badge:")?.emojiUrl).toBe(
      "https://linux.do/uploads/custom/test.png"
    );
  });

  it("rejects untrusted javascript: src URLs in fancyTitle", () => {
    const segs = parseTopicTitleSegments(
      "安全测试 :evil:",
      '安全测试 <img src="javascript:alert(1)" class="emoji emoji-custom" alt=":evil:">'
    );
    expect(segs.every((s) => !s.emojiUrl || s.emojiUrl.startsWith("https://"))).toBe(true);
  });
});
