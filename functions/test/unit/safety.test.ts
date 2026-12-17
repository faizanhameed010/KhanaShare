import { describe, expect, it } from "vitest";
import { parseConservativeMarkedDate, validateSafetyAndTiming } from "../../src/catalog/safety";

describe("Food safety & cutoff validation (§07, §12)", () => {
  const nowMs = Date.UTC(2026, 11, 17, 10, 0, 0); // 15:00 PKT
  const in2h = new Date(nowMs + 2 * 3600_000).toISOString();
  const in4h = new Date(nowMs + 4 * 3600_000).toISOString();
  const in6h = new Date(nowMs + 6 * 3600_000).toISOString();

  it("parses date-only YYYY-MM-DD conservatively at 18:00 PKT (13:00 UTC)", () => {
    const ts = parseConservativeMarkedDate("2026-12-18", 18);
    expect(ts.toDate().toISOString()).toBe("2026-12-18T13:00:00.000Z");
  });

  it("rejects broken packaging seal or unsafe declaration (AT-07, AT-08)", () => {
    expect(() =>
      validateSafetyAndTiming({
        type: "PACKAGED",
        batchId: "B1",
        pickupStartIso: in2h,
        pickupEndIso: in4h,
        safeHandoverIso: in6h,
        nowMs,
        cutoffHourPkt: 18,
        safety: {
          storageType: "CHILLED",
          storageDeclaration: "4C fridge",
          allergenStatus: "KNOWN",
          allergenList: ["Dairy"],
          packagingIntact: false,
          markedDateType: "USE_BY",
          markedDateRaw: "2026-12-20",
          edibleSafeDeclaration: true,
        },
      }),
    ).toThrow(/packaging/i);

    expect(() =>
      validateSafetyAndTiming({
        type: "PRODUCE",
        batchId: "P1",
        packWeightGrams: 1000,
        pickupStartIso: in2h,
        pickupEndIso: in4h,
        safeHandoverIso: in6h,
        nowMs,
        cutoffHourPkt: 18,
        safety: {
          storageType: "AMBIENT",
          storageDeclaration: "Dry crate",
          allergenStatus: "UNKNOWN",
          allergenList: [],
          packagingIntact: true,
          produceCondition: "RIPE_USE_SOON",
          conditionAssessmentAt: new Date(nowMs - 3600_000).toISOString(),
          edibleSafeDeclaration: false,
        },
      }),
    ).toThrow(/safe/i);
  });

  it("rejects expired marked date and pickup end exceeding marked-date cutoff (AT-07)", () => {
    expect(() =>
      validateSafetyAndTiming({
        type: "PACKAGED",
        batchId: "B2",
        pickupStartIso: in2h,
        pickupEndIso: in4h,
        safeHandoverIso: in6h,
        nowMs,
        cutoffHourPkt: 18,
        safety: {
          storageType: "CHILLED",
          storageDeclaration: "4C fridge",
          allergenStatus: "KNOWN",
          allergenList: [],
          packagingIntact: true,
          markedDateType: "EXPIRY",
          markedDateRaw: "2026-12-16",
          edibleSafeDeclaration: true,
        },
      }),
    ).toThrow(/expired/i);

    // Marked date is 2026-12-17 -> 13:00 UTC, which is in 3h; pickupEnd is in 4h -> UNSAFE
    expect(() =>
      validateSafetyAndTiming({
        type: "PACKAGED",
        batchId: "B3",
        pickupStartIso: in2h,
        pickupEndIso: in4h,
        safeHandoverIso: in6h,
        nowMs,
        cutoffHourPkt: 18,
        safety: {
          storageType: "CHILLED",
          storageDeclaration: "4C fridge",
          allergenStatus: "KNOWN",
          allergenList: [],
          packagingIntact: true,
          markedDateType: "USE_BY",
          markedDateRaw: "2026-12-17",
          edibleSafeDeclaration: true,
        },
      }),
    ).toThrow(/cutoff/i);
  });
});
