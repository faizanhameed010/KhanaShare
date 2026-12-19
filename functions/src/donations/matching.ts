import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { karachiDayKey } from "../orders/pickup";

export interface CharityCandidate {
  orgId: string;
  enabled: boolean;
  orgActive: boolean;
  serviceAreaIds: string[];
  foodCapabilities: string[];
  handlesChilled: boolean;
  remainingCapacity: number;
}

export interface DonationMatchTarget {
  areaId: string;
  foodType: string;
  storageType: string;
}

/**
 * Pure deterministic matching & ranking (§10 FR-C02).
 * Filters eligible charities and ranks by remaining capacity desc, then orgId asc tie-break.
 */
export function rankEligibleCharities(
  candidates: CharityCandidate[],
  donation: DonationMatchTarget,
): CharityCandidate[] {
  const needsChilled =
    donation.storageType === "CHILLED" || donation.storageType === "FROZEN";

  return candidates
    .filter((c) => {
      if (!c.enabled || !c.orgActive) return false;
      if (!c.serviceAreaIds.includes(donation.areaId)) return false;
      if (!c.foodCapabilities.includes(donation.foodType)) return false;
      if (needsChilled && !c.handlesChilled) return false;
      if (c.remainingCapacity <= 0) return false;
      return true;
    })
    .sort((a, b) => {
      if (b.remainingCapacity !== a.remainingCapacity) {
        return b.remainingCapacity - a.remainingCapacity;
      }
      return a.orgId.localeCompare(b.orgId);
    });
}

export async function generateCharityOffersForDonation(
  donationId: string,
  donation: FirebaseFirestore.DocumentData,
): Promise<number> {
  const db = getFirestore();
  const profilesSnap = await db
    .collection("charityProfiles")
    .where("enabled", "==", true)
    .limit(50)
    .get();

  if (profilesSnap.empty) return 0;

  const dayKey = karachiDayKey(Timestamp.now());
  const candidates: CharityCandidate[] = [];

  for (const profDoc of profilesSnap.docs) {
    const orgId = profDoc.id;
    const p = profDoc.data();
    const [orgSnap, capSnap] = await Promise.all([
      db.collection("organizations").doc(orgId).get(),
      db.collection("charityCapacity").doc(`${orgId}_${dayKey}`).get(),
    ]);
    const cap = capSnap.exists ? capSnap.data()! : { committedQty: 0, collectedQty: 0 };
    const limit = (p.capacityPerDay as number | undefined) ?? 0;
    const used = ((cap.committedQty as number | undefined) ?? 0) +
      ((cap.collectedQty as number | undefined) ?? 0);

    candidates.push({
      orgId,
      enabled: p.enabled === true,
      orgActive: orgSnap.exists && orgSnap.data()?.status === "ACTIVE",
      serviceAreaIds: (p.serviceAreaIds as string[] | undefined) ?? [],
      foodCapabilities: (p.foodCapabilities as string[] | undefined) ?? [],
      handlesChilled: p.handlesChilled !== false,
      remainingCapacity: Math.max(0, limit - used),
    });
  }

  const ranked = rankEligibleCharities(candidates, {
    areaId: donation.areaId as string,
    foodType: donation.foodType as string,
    storageType: donation.storageType as string,
  }).slice(0, 10);

  const ref = db.collection("donations").doc(donationId);
  return db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data();
    if (!current || current.mode !== "CHARITY" ||
        !["OPEN", "PARTIALLY_ALLOCATED"].includes(current.status)) return 0;
    // A replay of openDonation must not replace the original audience.
    if (Array.isArray(current.offerOrgIds)) return current.offerOrgIds.length;
    const offerOrgIds = ranked.map((c) => c.orgId);
    tx.update(ref, { offerOrgIds });
    syncCharityOffers(tx, donationId, { ...current, offerOrgIds }, Timestamp.now());
    return offerOrgIds.length;
  });
}

/** Refresh the bounded set of matched inboxes alongside the donation write. */
export function syncCharityOffers(
  tx: FirebaseFirestore.Transaction,
  donationId: string,
  donation: FirebaseFirestore.DocumentData,
  now: Timestamp,
): void {
  const orgIds: string[] = donation.offerOrgIds ?? [];
  for (const [index, orgId] of orgIds.entries()) {
    const ref = getFirestore().collection("charityOffers").doc(orgId)
      .collection("items").doc(donationId);
    if (donation.availableQty <= 0 ||
        !["OPEN", "PARTIALLY_ALLOCATED"].includes(donation.status) ||
        donation.effectiveCutoffAt.toMillis() <= now.toMillis()) {
      tx.delete(ref);
      continue;
    }
    tx.set(ref, {
      donationId,
      areaId: donation.areaId,
      foodType: donation.foodType,
      title: donation.title,
      availableQty: donation.availableQty,
      pickupStartAt: donation.pickupStartAt,
      pickupEndAt: donation.pickupEndAt,
      effectiveCutoffAt: donation.effectiveCutoffAt,
      rank: index + 1,
      offerVersion: donation.version,
      updatedAt: now,
    });
  }
}
