import { Timestamp } from "firebase-admin/firestore";
import { fail } from "../shared/errors";

export function requireCollectibleDonation(
  donation: FirebaseFirestore.DocumentData | undefined,
  now: Timestamp,
): FirebaseFirestore.DocumentData {
  if (!donation) fail("not-found", "NOT_FOUND", "Donation not found.");
  if (!["OPEN", "PARTIALLY_ALLOCATED", "FULLY_ALLOCATED"].includes(donation.status)) {
    fail("failed-precondition", "INVALID_STATE", "Donation is closed for collection.");
  }
  if (!(donation.effectiveCutoffAt instanceof Timestamp) ||
      donation.effectiveCutoffAt.toMillis() <= now.toMillis()) {
    fail("failed-precondition", "EXPIRED", "Collection cutoff has expired.");
  }
  return donation;
}
