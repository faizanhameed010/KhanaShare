import { Timestamp } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import {
  hashPickupCode,
  karachiDayKey,
  verifyHashConstantTime,
} from "../../src/orders/pickup";

describe("Pickup HMAC verification & Karachi dayKey (§13, §17)", () => {
  it("verifies valid HMAC hashes in constant time and rejects mismatches", () => {
    process.env.FUNCTIONS_EMULATOR = "true";
    const h1 = hashPickupCode("ABCD1234", "ORDER_ord1");
    const h2 = hashPickupCode("ABCD1234", "ORDER_ord1");
    const hWrong = hashPickupCode("WXYZ9999", "ORDER_ord1");
    const hOtherOrder = hashPickupCode("ABCD1234", "ORDER_ord2");

    expect(verifyHashConstantTime(h1, h2)).toBe(true);
    expect(verifyHashConstantTime(h1, hWrong)).toBe(false);
    expect(verifyHashConstantTime(h1, hOtherOrder)).toBe(false);
  });

  it("computes Asia/Karachi dayKey across UTC midnight boundary", () => {
    // 2026-12-17T20:00:00Z is 2026-12-18 01:00 PKT
    const ts = Timestamp.fromDate(new Date("2026-12-17T20:00:00Z"));
    expect(karachiDayKey(ts)).toBe("2026-12-18");
  });
});
