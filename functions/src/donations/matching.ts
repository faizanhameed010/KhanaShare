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

  const now = Timestamp.now();
  const batch = db.batch();
  for (let i = 0; i < ranked.length; i++) {
    const c = ranked[i]!;
    batch.set(
      db.collection("charityOffers").doc(c.orgId).collection("items").doc(donationId),
      {
        donationId,
        areaId: donation.areaId,
        foodType: donation.foodType,
        title: donation.title,
        availableQty: donation.availableQty,
        pickupStartAt: donation.pickupStartAt,
        pickupEndAt: donation.pickupEndAt,
        effectiveCutoffAt: donation.effectiveCutoffAt,
        rank: i + 1,
        offerVersion: donation.version ?? 1,
        updatedAt: now,
      },
    );
  }
  await batch.commit();
  return ranked.length;
}
