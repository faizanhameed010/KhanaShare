import { Timestamp } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { requireCollectibleDonation } from "../../src/donations/handover";

describe("donation handover", () => {
  const now = Timestamp.fromMillis(1000);
  const open = { status: "FULLY_ALLOCATED", effectiveCutoffAt: Timestamp.fromMillis(1001) };

  it("allows reserved food to be collected even when no portions are left to claim", () => {
    expect(requireCollectibleDonation(open, now)).toBe(open);
  });

  it.each(["CANCELED", "QUARANTINED", "COMPLETED", "EXPIRED"])(
    "blocks a %s donation even with a future cutoff",
    (status) => {
      expect(() => requireCollectibleDonation({ ...open, status }, now)).toThrow(/closed/);
    },
  );

  it("rejects a missing donation, a missing cutoff and the exact cutoff instant", () => {
    expect(() => requireCollectibleDonation(undefined, now)).toThrow(/not found/);
    expect(() => requireCollectibleDonation({ status: "OPEN" }, now)).toThrow(/cutoff/);
    expect(() => requireCollectibleDonation(open, open.effectiveCutoffAt)).toThrow(/cutoff/);
  });
});
