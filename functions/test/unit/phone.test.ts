import { describe, expect, it } from "vitest";
import { maskPhone, normalizePkPhone } from "../../src/shared/phone";

describe("Pakistani phone normalization (§03)", () => {
  it("normalizes 03XXXXXXXXX and +923XXXXXXXXX to E.164", () => {
    expect(normalizePkPhone("03001234567")).toBe("+923001234567");
    expect(normalizePkPhone("0300-123 4567")).toBe("+923001234567");
    expect(normalizePkPhone("+923001234567")).toBe("+923001234567");
    expect(normalizePkPhone("923001234567")).toBe("+923001234567");
  });

  it("rejects malformed or non-mobile numbers", () => {
    expect(() => normalizePkPhone("0511234567")).toThrow();
    expect(() => normalizePkPhone("+14155551234")).toThrow();
    expect(() => normalizePkPhone("030012345")).toThrow();
    expect(() => normalizePkPhone("abc")).toThrow();
  });

  it("masks phone numbers for admin display", () => {
    expect(maskPhone("+923001234567")).toBe("+9230****67");
  });
});
