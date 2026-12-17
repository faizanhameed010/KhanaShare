#!/usr/bin/env node
/**
 * Emulator-only demo seed script (§20).
 * Safety guard: refuses to run unless project starts with "demo-" and emulator env vars are set.
 */
import { createRequire } from "node:module";
const require = createRequire(new URL("../functions/package.json", import.meta.url));
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");

const projectId = process.env.FIREBASE_PROJECT_ID || "demo-khanashare";
if (!projectId.startsWith("demo-")) {
  console.error(`REFUSED: Project ID "${projectId}" does not start with "demo-".`);
  process.exit(1);
}
if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  console.error(
    "REFUSED: FIRESTORE_EMULATOR_HOST and FIREBASE_AUTH_EMULATOR_HOST must be set (demo-only).",
  );
  process.exit(1);
}

initializeApp({ projectId });
const auth = getAuth();
const db = getFirestore();

const DEMO_USERS = [
  { uid: "demo-consumer-a", phone: "+923001110001", name: "Ayesha Khan (Demo)", city: "islamabad", area: "f10" },
  { uid: "demo-consumer-b", phone: "+923001110002", name: "Bilal Ahmed (Demo)", city: "islamabad", area: "f11" },
  { uid: "demo-bakery-owner", phone: "+923001110003", name: "Tariq Mahmood (Demo Bakery)", city: "islamabad", area: "f10" },
  { uid: "demo-restaurant-owner", phone: "+923001110004", name: "Sadia Malik (Demo Restaurant)", city: "islamabad", area: "g9" },
  { uid: "demo-grocery-owner", phone: "+923001110005", name: "Usman Raza (Demo Grocery)", city: "islamabad", area: "f11" },
  { uid: "demo-hall-owner", phone: "+923001110006", name: "Hamza Sheikh (Demo Hall)", city: "islamabad", area: "g13" },
  { uid: "demo-individual-host", phone: "+923001110007", name: "Zainab Ali (Demo Host)", city: "islamabad", area: "f10" },
  { uid: "demo-charity-a", phone: "+923001110008", name: "Faisal Edhi-Demo (Welfare A)", city: "islamabad", area: "g9" },
  { uid: "demo-charity-b", phone: "+923001110009", name: "Nadia Raza (Welfare B)", city: "rawalpindi", area: "saddar" },
  { uid: "demo-applicant", phone: "+923001110010", name: "Kamran Applicant (Demo)", city: "islamabad", area: "f10" },
  { uid: "demo-admin", phone: "+923001110099", name: "Demo Super Admin", city: "islamabad", area: "f10", admin: true },
];

async function upsertAuthUser(u) {
  try {
    await auth.getUser(u.uid);
    await auth.updateUser(u.uid, { phoneNumber: u.phone, displayName: u.name });
  } catch {
    await auth.createUser({ uid: u.uid, phoneNumber: u.phone, displayName: u.name });
  }
  if (u.admin) {
    await auth.setCustomUserClaims(u.uid, { admin: true });
  }
}

async function main() {
  const now = Timestamp.now();
  const batch = db.batch();

  // Cities & pilot areas (§20)
  const cities = {
    islamabad: {
      nameEn: "Islamabad",
      nameUr: "اسلام آباد",
      areas: [
        { id: "f10", nameEn: "F-10 Markaz", nameUr: "ایف-10 مرکز", sortOrder: 1 },
        { id: "f11", nameEn: "F-11 Markaz", nameUr: "ایف-11 مرکز", sortOrder: 2 },
        { id: "g9", nameEn: "G-9 Markaz", nameUr: "جی-9 مرکز", sortOrder: 3 },
        { id: "g13", nameEn: "G-13", nameUr: "جی-13", sortOrder: 4 },
      ],
    },
    rawalpindi: {
      nameEn: "Rawalpindi",
      nameUr: "راولپنڈی",
      areas: [
        { id: "saddar", nameEn: "Saddar", nameUr: "صدر", sortOrder: 1 },
        { id: "satellite_town", nameEn: "Satellite Town", nameUr: "سیٹلائٹ ٹاؤن", sortOrder: 2 },
      ],
    },
  };

  for (const [cityId, city] of Object.entries(cities)) {
    batch.set(db.collection("cities").doc(cityId), {
      nameEn: city.nameEn,
      nameUr: city.nameUr,
      enabled: true,
    });
    for (const area of city.areas) {
      batch.set(db.collection("cities").doc(cityId).collection("areas").doc(area.id), {
        nameEn: area.nameEn,
        nameUr: area.nameUr,
        enabled: true,
        sortOrder: area.sortOrder,
      });
    }
  }

  for (const u of DEMO_USERS) {
    await upsertAuthUser(u);
    batch.set(db.collection("users").doc(u.uid), {
      displayName: u.name,
      cityId: u.city,
      areaId: u.area,
      locale: "en",
      status: "ACTIVE",
      consentVersion: "v1",
      consentAt: now,
      schemaVersion: 1,
      version: 1,
      createdAt: now,
      updatedAt: now,
    });
    batch.set(db.collection("privateUsers").doc(u.uid), {
      verifiedPhoneE164: u.phone,
      phoneVerifiedAt: now,
      privateContact: u.phone,
      deletionRequestedAt: null,
      schemaVersion: 1,
      updatedAt: now,
    });
    if (u.admin) {
      batch.set(db.collection("adminAccess").doc(u.uid), {
        active: true,
        capabilities: ["REVIEWER", "MODERATOR", "OPERATIONS", "SUPER_ADMIN"],
        grantedBy: "emulator-seed",
        grantedAt: now,
        revokedAt: null,
        updatedAt: now,
        schemaVersion: 1,
      });
    }
  }

  // Verified Demo Organizations (§20)
  const orgs = [
    { id: "demo-org-bakery", type: "BAKERY", ownerUid: "demo-bakery-owner", displayName: "Demo Bakery (F-10)", cityId: "islamabad", areaId: "f10", cats: ["PREPARED"] },
    { id: "demo-org-restaurant", type: "RESTAURANT", ownerUid: "demo-restaurant-owner", displayName: "Demo Restaurant (G-9)", cityId: "islamabad", areaId: "g9", cats: ["PREPARED"] },
    { id: "demo-org-grocery", type: "GROCERY", ownerUid: "demo-grocery-owner", displayName: "Demo Grocery (F-11)", cityId: "islamabad", areaId: "f11", cats: ["PACKAGED", "PRODUCE"] },
    { id: "demo-org-hall", type: "WEDDING_HALL", ownerUid: "demo-hall-owner", displayName: "Demo Hall (G-13)", cityId: "islamabad", areaId: "g13", cats: ["EVENT_DONATION"] },
    { id: "demo-org-charity-a", type: "CHARITY", ownerUid: "demo-charity-a", displayName: "Demo Welfare A", cityId: "islamabad", areaId: "g9", cats: ["CHARITY_COLLECTION"] },
    { id: "demo-org-charity-b", type: "CHARITY", ownerUid: "demo-charity-b", displayName: "Demo Welfare B", cityId: "rawalpindi", areaId: "saddar", cats: ["CHARITY_COLLECTION"] },
  ];

  for (const o of orgs) {
    batch.set(db.collection("organizations").doc(o.id), {
      type: o.type,
      ownerUid: o.ownerUid,
      legalName: `${o.displayName} Pvt Ltd (Demo)`,
      displayName: o.displayName,
      cityId: o.cityId,
      areaId: o.areaId,
      status: "ACTIVE",
      verifiedCategories: o.cats,
      verificationExpiresAt: Timestamp.fromMillis(now.toMillis() + 365 * 86400 * 1000),
      evidenceVersion: 1,
      contact: { person: o.displayName, phone: "+923000000000" },
      privateAddress: `Plot 1, ${o.areaId.toUpperCase()} (Demo)`,
      policyAgreementVersion: "v1",
      openingHours: "09:00-23:00 PKT",
      version: 1,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    });
    batch.set(db.collection("memberships").doc(`${o.id}_${o.ownerUid}`), {
      orgId: o.id,
      uid: o.ownerUid,
      memberRole: "OWNER",
      permissions: ["MANAGE_ORG", "MANAGE_LISTINGS", "MANAGE_ORDERS", "MANAGE_DONATIONS"],
      active: true,
      joinedAt: now,
      schemaVersion: 1,
    });
    batch.set(db.collection("publicOrganizations").doc(o.id), {
      orgId: o.id,
      displayName: o.displayName,
      category: o.type,
      cityId: o.cityId,
      areaId: o.areaId,
      publicBusinessAddress: `Sector ${o.areaId.toUpperCase()} (Demo)`,
      publicPhotoRef: null,
      verificationBadge: "PLATFORM_VERIFIED",
      openingHours: "09:00-23:00 PKT",
      active: true,
      updatedAt: now,
      schemaVersion: 1,
    });
  }

  // Pending application for admin review queue testing
  batch.set(db.collection("applications").doc("demo-pending-app"), {
    applicantUid: "demo-applicant",
    requestedOrgType: "BAKERY",
    submittedFields: {
      legalName: "Kamran Fresh Bakes (Demo)",
      displayName: "Kamran Bakes (Demo)",
      contactPerson: "Kamran Applicant",
      businessPhone: "+923001110010",
      cityId: "islamabad",
      areaId: "f10",
      address: "Street 4, F-10 Markaz (Demo)",
      publicConsentAddress: true,
      openingHours: "08:00-22:00 PKT",
      description: "Fictional demo bakery awaiting review.",
      agreedToRules: true,
    },
    evidenceIds: [],
    status: "SUBMITTED",
    submittedAt: now,
    assignedReviewerUid: null,
    userFacingReason: null,
    revision: 1,
    approvedOrgId: null,
    decisionAt: null,
    version: 1,
    updatedAt: now,
    schemaVersion: 1,
  });

  await batch.commit();
  console.log(`Seeded ${DEMO_USERS.length} demo users, ${orgs.length} orgs, 2 cities, 1 pending application into ${projectId}.`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
