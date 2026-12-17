import { Timestamp } from "firebase-admin/firestore";
import { z } from "zod";
import { fail } from "../shared/errors";

export const LISTING_TYPES = ["PREPARED", "PACKAGED", "PRODUCE"] as const;
export type ListingType = (typeof LISTING_TYPES)[number];

export const LISTING_STATUSES = [
  "DRAFT",
  "ACTIVE",
  "PAUSED",
  "SOLD_OUT",
  "EXPIRED",
  "REMOVED",
  "QUARANTINED",
] as const;
export type ListingStatus = (typeof LISTING_STATUSES)[number];

export const STORAGE_TYPES = ["CHILLED", "FROZEN", "AMBIENT_HOT", "AMBIENT"] as const;
export const ALLERGEN_STATUSES = ["KNOWN", "UNKNOWN"] as const;
export const MARKED_DATE_TYPES = ["USE_BY", "EXPIRY", "BEST_BEFORE"] as const;
export const PRODUCE_CONDITIONS = [
  "EXCESS_STOCK",
  "COSMETIC_IMPERFECTION",
  "RIPE_USE_SOON",
  "END_OF_DAY",
] as const;

export const SafetyInputSchema = z.object({
  preparedAt: z.string().datetime().optional(),
  storageType: z.enum(STORAGE_TYPES),
  storageDeclaration: z.string().trim().min(3).max(200),
  allergenStatus: z.enum(ALLERGEN_STATUSES).default("UNKNOWN"),
  allergenList: z.array(z.string().trim().min(1).max(40)).max(20).default([]),
  packagingIntact: z.boolean(),
  // Packaged grocery fields
  markedDateType: z.enum(MARKED_DATE_TYPES).optional(),
  markedDateRaw: z.string().trim().min(8).max(40).optional(),
  // Produce fields
  produceCondition: z.enum(PRODUCE_CONDITIONS).optional(),
  conditionAssessmentAt: z.string().datetime().optional(),
  edibleSafeDeclaration: z.boolean(),
});

export type SafetyInput = z.infer<typeof SafetyInputSchema>;

/**
 * Converts a printed date string (`YYYY-MM-DD` or ISO datetime) to a conservative
 * UTC Timestamp. Date-only strings use 18:00 PKT (13:00 UTC) on that date rather
 * than midnight so expired/same-day-late stock fails safely (§07, §12).
 */
export function parseConservativeMarkedDate(
  raw: string,
  cutoffHourPkt = 18,
): Timestamp {
  if (/^\d{4}-\d{2}-\d{2}$/.test(raw)) {
    const [y, m, d] = raw.split("-").map(Number) as [number, number, number];
    // PKT is UTC+5; cutoffHourPkt in PKT -> (cutoffHourPkt - 5) in UTC
    const utcMs = Date.UTC(y, m - 1, d, cutoffHourPkt - 5, 0, 0);
    if (Number.isNaN(utcMs)) {
      fail("invalid-argument", "INVALID_INPUT", "Invalid marked date.");
    }
    return Timestamp.fromMillis(utcMs);
  }
  const parsed = Date.parse(raw);
  if (Number.isNaN(parsed)) {
    fail("invalid-argument", "INVALID_INPUT", "Ambiguous or invalid marked date format.");
  }
  return Timestamp.fromMillis(parsed);
}

export interface ValidatedListingTiming {
  pickupStartAt: Timestamp;
  pickupEndAt: Timestamp;
  safeHandoverAt: Timestamp;
  markedDateCutoffAt: Timestamp | null;
  effectiveCutoffAt: Timestamp;
}

export function validateSafetyAndTiming(params: {
  type: ListingType;
  safety: SafetyInput;
  pickupStartIso: string;
  pickupEndIso: string;
  safeHandoverIso: string;
  batchId?: string;
  packWeightGrams?: number;
  nowMs: number;
  cutoffHourPkt: number;
}): ValidatedListingTiming {
  const {
    type,
    safety,
    pickupStartIso,
    pickupEndIso,
    safeHandoverIso,
    batchId,
    packWeightGrams,
    nowMs,
    cutoffHourPkt,
  } = params;

  if (!safety.edibleSafeDeclaration) {
    fail("invalid-argument", "UNSAFE", "Food must be declared safe and fit for human consumption.");
  }
  if (!safety.packagingIntact) {
    fail("invalid-argument", "UNSAFE", "Damaged or unsealed packaging is not permitted.");
  }

  const pickupStartMs = Date.parse(pickupStartIso);
  const pickupEndMs = Date.parse(pickupEndIso);
  const safeHandoverMs = Date.parse(safeHandoverIso);
  if ([pickupStartMs, pickupEndMs, safeHandoverMs].some(Number.isNaN)) {
    fail("invalid-argument", "INVALID_INPUT", "Invalid pickup or safety timestamp.");
  }
  if (pickupEndMs <= pickupStartMs) {
    fail("invalid-argument", "INVALID_INPUT", "Pickup end must be after pickup start.");
  }
  if (pickupEndMs <= nowMs) {
    fail("failed-precondition", "EXPIRED", "Pickup window has already ended.");
  }
  if (pickupEndMs > safeHandoverMs) {
    fail("invalid-argument", "UNSAFE", "Pickup end cannot exceed safe handover deadline.");
  }

  let markedDateCutoffAt: Timestamp | null = null;
  let effectiveMs = Math.min(pickupEndMs, safeHandoverMs);

  if (type === "PREPARED") {
    if (!safety.preparedAt) {
      fail("invalid-argument", "INVALID_INPUT", "Preparation time is required for prepared food.");
    }
    const prepMs = Date.parse(safety.preparedAt);
    if (Number.isNaN(prepMs) || prepMs > nowMs + 60_000) {
      fail("invalid-argument", "INVALID_INPUT", "Invalid preparation time.");
    }
  } else if (type === "PACKAGED") {
    if (!batchId || batchId.trim().length < 2) {
      fail("invalid-argument", "INVALID_INPUT", "Batch/lot identifier is required for packaged groceries.");
    }
    if (!safety.markedDateType || !safety.markedDateRaw) {
      fail("invalid-argument", "INVALID_INPUT", "Marked date type and printed date are required.");
    }
    markedDateCutoffAt = parseConservativeMarkedDate(safety.markedDateRaw, cutoffHourPkt);
    const markedMs = markedDateCutoffAt.toMillis();
    if (markedMs <= nowMs) {
      fail("failed-precondition", "EXPIRED", "Cannot list expired or past-marked-date packaged goods.");
    }
    if (pickupEndMs > markedMs) {
      fail("invalid-argument", "UNSAFE", "Pickup end cannot exceed marked-date safety cutoff.");
    }
    effectiveMs = Math.min(effectiveMs, markedMs);
  } else if (type === "PRODUCE") {
    if (!batchId || batchId.trim().length < 2) {
      fail("invalid-argument", "INVALID_INPUT", "Batch identifier is required for produce.");
    }
    if (!packWeightGrams || packWeightGrams <= 0) {
      fail("invalid-argument", "INVALID_INPUT", "Approximate net weight per pack (grams) is required.");
    }
    if (!safety.produceCondition || !safety.conditionAssessmentAt) {
      fail("invalid-argument", "INVALID_INPUT", "Produce condition and assessment time are required.");
    }
    const assessMs = Date.parse(safety.conditionAssessmentAt);
    if (Number.isNaN(assessMs) || assessMs > nowMs + 60_000 || nowMs - assessMs > 48 * 3600_000) {
      fail("invalid-argument", "UNSAFE", "Condition assessment must be recent (within 48 hours).");
    }
  }

  if (effectiveMs <= nowMs) {
    fail("failed-precondition", "EXPIRED", "Effective safety cutoff has already passed.");
  }

  return {
    pickupStartAt: Timestamp.fromMillis(pickupStartMs),
    pickupEndAt: Timestamp.fromMillis(pickupEndMs),
    safeHandoverAt: Timestamp.fromMillis(safeHandoverMs),
    markedDateCutoffAt,
    effectiveCutoffAt: Timestamp.fromMillis(effectiveMs),
  };
}
