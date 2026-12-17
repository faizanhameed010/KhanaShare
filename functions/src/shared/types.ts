export const SCHEMA_VERSION = 1;

export const USER_STATUSES = ["ACTIVE", "SUSPENDED", "DELETION_PENDING"] as const;
export type UserStatus = (typeof USER_STATUSES)[number];

export const LOCALES = ["en", "ur"] as const;
export type AppLocale = (typeof LOCALES)[number];

export const ORG_TYPES = [
  "RESTAURANT",
  "BAKERY",
  "GROCERY",
  "PRODUCE_MERCHANT",
  "WEDDING_HALL",
  "CHARITY",
] as const;
export type OrgType = (typeof ORG_TYPES)[number];

export const ORG_STATUSES = ["ACTIVE", "SUSPENDED"] as const;
export type OrgStatus = (typeof ORG_STATUSES)[number];

export const MEMBER_ROLES = ["OWNER", "STAFF"] as const;
export type MemberRole = (typeof MEMBER_ROLES)[number];

export const APPLICATION_STATUSES = [
  "DRAFT",
  "SUBMITTED",
  "UNDER_REVIEW",
  "NEEDS_CHANGES",
  "APPROVED",
  "REJECTED",
  "WITHDRAWN",
] as const;
export type ApplicationStatus = (typeof APPLICATION_STATUSES)[number];

export const ADMIN_CAPABILITIES = [
  "REVIEWER",
  "MODERATOR",
  "OPERATIONS",
  "SUPER_ADMIN",
] as const;
export type AdminCapability = (typeof ADMIN_CAPABILITIES)[number];

export const EVIDENCE_KINDS = [
  "ORG_LICENSE",
  "ORG_OWNERSHIP",
  "ORG_CHARITY_REG",
  "ORG_FOOD_POLICY",
  "ORG_PHOTO",
  "EVENT_PROOF",
  "LISTING_PHOTO",
  "REPORT_EVIDENCE",
] as const;
export type EvidenceKind = (typeof EVIDENCE_KINDS)[number];

export const ALLOWED_MIME_TYPES = [
  "image/jpeg",
  "image/png",
  "image/webp",
  "application/pdf",
] as const;

export const MAX_IMAGE_BYTES = 5 * 1024 * 1024; // 5 MB
export const MAX_EVIDENCE_BYTES = 10 * 1024 * 1024; // 10 MB

export function serverNowIso(): string {
  return new Date().toISOString();
}
