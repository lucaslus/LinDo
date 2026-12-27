import { expect, it } from "vitest";
import { resolveSearchWireOrder } from "../lib/api";

it("uses Discourse server order:latest_topic and order:read without local sorting", () => {
  expect(resolveSearchWireOrder("newest_topic")).toBe("latest_topic");
  expect(resolveSearchWireOrder("recently_viewed")).toBe("read");
  expect(resolveSearchWireOrder("latest")).toBe("latest");
  expect(resolveSearchWireOrder("views")).toBe("views");
});
