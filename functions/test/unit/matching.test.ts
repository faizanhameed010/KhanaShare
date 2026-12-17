import { describe, expect, it } from "vitest";
import { rankEligibleCharities } from "../../src/donations/matching";

describe("Deterministic charity matching (§10 FR-C02)", () => {
  it("filters by area, foodType, chilled capability, and capacity, with deterministic tie-break", () => {
    const ranked = rankEligibleCharities(
      [
        {
          orgId: "charity-b",
          enabled: true,
          orgActive: true,
          serviceAreaIds: ["f10"],
          foodCapabilities: ["PREPARED"],
          handlesChilled: true,
          remainingCapacity: 80,
        },
        {
          orgId: "charity-a",
          enabled: true,
          orgActive: true,
          serviceAreaIds: ["f10"],
          foodCapabilities: ["PREPARED"],
          handlesChilled: true,
          remainingCapacity: 80,
        },
        {
          orgId: "charity-no-chilled",
          enabled: true,
          orgActive: true,
          serviceAreaIds: ["f10"],
          foodCapabilities: ["PREPARED"],
          handlesChilled: false,
          remainingCapacity: 100,
        },
        {
          orgId: "charity-wrong-area",
          enabled: true,
          orgActive: true,
          serviceAreaIds: ["g13"],
          foodCapabilities: ["PREPARED"],
          handlesChilled: true,
          remainingCapacity: 100,
        },
      ],
      { areaId: "f10", foodType: "PREPARED", storageType: "CHILLED" },
    );

    expect(ranked.map((c) => c.orgId)).toEqual(["charity-a", "charity-b"]);
  });
});
