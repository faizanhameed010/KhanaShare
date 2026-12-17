import { initializeApp } from "firebase-admin/app";
import { setGlobalOptions } from "firebase-functions/v2";
import { onCall } from "firebase-functions/v2/https";

initializeApp();

// Region choice is provisional; confirm before any real deployment (§21).
setGlobalOptions({ region: "asia-south1", maxInstances: 10 });

/** Phase 0 smoke endpoint: proves emulator wiring. Returns server time only (no data). */
export const health = onCall(() => ({
  status: "ok",
  serverTime: new Date().toISOString(),
}));

export { bootstrapProfile, updateProfile, requestDeletion } from "./auth/profile";
export {
  prepareUpload,
  finalizeEvidence,
  submitApplication,
  withdrawApplication,
  reviewApplication,
} from "./organizations/applications";
export { setAdminAccess } from "./admin/access";
export {
  createListing,
  publishListing,
  updateListing,
  pauseListing,
  resumeListing,
  adjustStock,
} from "./catalog/listings";
export { reserveOrder, markReady, cancelOrder } from "./orders/orders";
export { issuePickupToken, confirmPickup } from "./orders/pickup";
export { markNotificationRead } from "./notifications/inbox";
export {
  createDonation,
  submitDonation,
  reviewDonation,
  confirmActualFood,
  openDonation,
  cancelDonation,
} from "./donations/donations";
export {
  setEventSteward,
  reserveDirectClaim,
  reserveCoordinatorBatch,
  cancelDirectClaim,
  recordBatchHandover,
} from "./donations/direct_claims";
export {
  updateCharityProfile,
  acceptDonation,
  scheduleCollection,
  cancelAllocation,
  confirmCharityPickup,
  recordDistribution,
  getPrivateHandoverDetails,
} from "./donations/charity";
export {
  adminModerate,
  submitReport,
  resolveReport,
  submitReview,
} from "./admin/moderation";
export { scheduledExpirySweep, runExpirySweepNow } from "./jobs/expiry";
