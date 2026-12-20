#!/usr/bin/env node
/**
 * Seeds mock Islamabad/Rawalpindi restaurants, groceries, produce, cities,
 * policy config, and mock accounts into a real Firebase project (e.g. khanashare-prod).
 *
 * Requires Application Default Credentials (GOOGLE_APPLICATION_CREDENTIALS or
 * `gcloud auth application-default login`) and CONFIRM_PROD_MOCK_SEED=yes.
 */
import { createRequire } from "node:module";
const require = createRequire(new URL("../functions/package.json", import.meta.url));
const { initializeApp, applicationDefault } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");

const projectId = process.env.FIREBASE_PROJECT_ID || "khanashare-prod";
if (projectId.startsWith("demo-")) {
  console.error(`REFUSED: Use scripts/seed-demo.mjs for demo-* emulator projects.`);
  process.exit(1);
}
if (process.env.CONFIRM_PROD_MOCK_SEED !== "yes") {
  console.error("REFUSED: Set CONFIRM_PROD_MOCK_SEED=yes to seed a live Firebase project.");
  process.exit(1);
}

initializeApp({ projectId, credential: applicationDefault() });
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
  let targetUid = u.uid;
  try {
    await auth.getUser(u.uid);
    await auth.updateUser(u.uid, { phoneNumber: u.phone, displayName: u.name });
  } catch {
    try {
      await auth.createUser({ uid: u.uid, phoneNumber: u.phone, displayName: u.name });
    } catch (err) {
      if (err?.code === "auth/phone-number-already-exists") {
        const existing = await auth.getUserByPhoneNumber(u.phone);
        targetUid = existing.uid;
      } else {
        throw err;
      }
    }
  }
  if (u.admin) {
    await auth.setCustomUserClaims(targetUid, { admin: true });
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
        { id: "f6", nameEn: "F-6 Markaz", nameUr: "ایف-6 مرکز", sortOrder: 5 },
        { id: "f7", nameEn: "F-7 Markaz", nameUr: "ایف-7 مرکز", sortOrder: 6 },
        { id: "f8", nameEn: "F-8 Markaz", nameUr: "ایف-8 مرکز", sortOrder: 7 },
        { id: "blue_area", nameEn: "Blue Area", nameUr: "بلو ایریا", sortOrder: 8 },
        { id: "i8", nameEn: "I-8 Markaz", nameUr: "آئی-8 مرکز", sortOrder: 9 },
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

  let authEnabled = true;
  for (const u of DEMO_USERS) {
    if (authEnabled) {
      try {
        await upsertAuthUser(u);
      } catch (err) {
        if (err?.code === "auth/configuration-not-found") {
          authEnabled = false;
          console.warn(
            "WARN: Firebase Auth is not initialized yet on this project. Skipping Auth users and seeding Firestore data...",
          );
        } else {
          throw err;
        }
      }
    }
    batch.set(db.collection("users").doc(u.uid), {
      displayName: u.name,
      profileCompleted: true,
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

  // Demo Safety Policy (§12, §20)
  batch.set(db.collection("policies").doc("demo-v1"), {
    policyVersionId: "demo-v1",
    policyStatus: "ACTIVE",
    maxUnitsPerOrder: 5,
    defaultDateOnlyCutoffHourPkt: 18,
    allowedListingTypes: ["PREPARED", "PACKAGED", "PRODUCE"],
    activatedBy: "emulator-seed",
    activatedAt: now,
  });
  batch.set(db.collection("config").doc("activePolicy"), {
    policyVersionId: "demo-v1",
    updatedAt: now,
  });

  // Demo Catalog Listings (§20) — relative to server now
  const hourMs = 3600 * 1000;
  const in1h = Timestamp.fromMillis(now.toMillis() + 1 * hourMs);
  // Keep showcase/mock listings active for 30 days in prod-mock seeding.
  const in4h = Timestamp.fromMillis(now.toMillis() + 30 * 24 * hourMs);
  const in6h = Timestamp.fromMillis(now.toMillis() + 30 * 24 * hourMs);
  const in48h = Timestamp.fromMillis(now.toMillis() + 30 * 24 * hourMs);
  const past2h = Timestamp.fromMillis(now.toMillis() - 2 * hourMs);
  const futureDateStr = new Date(now.toMillis() + 30 * 86400 * 1000).toISOString().slice(0, 10);

  const demoListings = [
    {
      id: "demo-listing-bakery",
      orgId: "demo-org-bakery",
      orgName: "Demo Bakery (F-10)",
      orgLogoRef: "assets/images/logo_bakery.jpg",
      creatorUid: "demo-bakery-owner",
      type: "PREPARED",
      title: "Surplus Pastry Box (DEMO)",
      description: "Assorted fresh bakery pastries from today's batch (fictional demo item).",
      photoRefs: ["assets/images/bakery_pastries.jpg"],
      unitLabel: "box",
      packWeightGrams: null,
      qty: 10,
      orig: 100000,
      sale: 35000,
      cityId: "islamabad",
      areaId: "f10",
      lat: 33.6941,
      lng: 73.0124,
      start: in1h,
      end: in4h,
      cutoff: in4h,
      safety: {
        preparedAt: now.toDate().toISOString(),
        storageType: "AMBIENT",
        storageDeclaration: "Stored in clean display cabinet",
        allergenStatus: "KNOWN",
        allergenList: ["Wheat", "Dairy", "Eggs"],
        packagingIntact: true,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-restaurant",
      orgId: "demo-org-restaurant",
      orgName: "Demo Restaurant (G-9)",
      orgLogoRef: "assets/images/logo_restaurant.jpg",
      creatorUid: "demo-restaurant-owner",
      type: "PREPARED",
      title: "Chicken Biryani Meal Box (DEMO)",
      description: "Unserved surplus meal boxes packed in food-grade containers (fictional demo).",
      photoRefs: ["assets/images/biryani_meal.jpg"],
      unitLabel: "meal",
      packWeightGrams: null,
      qty: 12,
      orig: 65000,
      sale: 20000,
      cityId: "islamabad",
      areaId: "g9",
      lat: 33.6884,
      lng: 73.0332,
      start: in1h,
      end: in4h,
      cutoff: in4h,
      safety: {
        preparedAt: now.toDate().toISOString(),
        storageType: "AMBIENT_HOT",
        storageDeclaration: "Kept hot in insulated cambro",
        allergenStatus: "KNOWN",
        allergenList: ["Dairy"],
        packagingIntact: true,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-yogurt",
      orgId: "demo-org-grocery",
      orgName: "Demo Grocery (F-11)",
      orgLogoRef: "assets/images/logo_grocery.jpg",
      creatorUid: "demo-grocery-owner",
      type: "PACKAGED",
      title: "Sealed Plain Yogurt 400g (DEMO)",
      description: "Near use-by chilled dairy packs (fictional demo).",
      photoRefs: ["assets/images/grocery_yogurt.jpg"],
      unitLabel: "pack",
      packWeightGrams: 400,
      qty: 8,
      orig: 18000,
      sale: 10000,
      cityId: "islamabad",
      areaId: "f11",
      lat: 33.6844,
      lng: 72.9892,
      start: in1h,
      end: in6h,
      cutoff: in6h,
      safety: {
        storageType: "CHILLED",
        storageDeclaration: "Maintained at 4C chilled display",
        allergenStatus: "KNOWN",
        allergenList: ["Dairy"],
        packagingIntact: true,
        markedDateType: "USE_BY",
        markedDateRaw: futureDateStr,
        markedDateCutoffAt: in48h,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-bananas",
      orgId: "demo-org-grocery",
      orgName: "Demo Grocery (F-11)",
      orgLogoRef: "assets/images/logo_grocery.jpg",
      creatorUid: "demo-grocery-owner",
      type: "PRODUCE",
      title: "Ripe Bananas 1kg Pack (DEMO)",
      description: "Sweet ripe bananas ready for evening pickup (fictional demo).",
      photoRefs: ["assets/images/fresh_bananas.jpg"],
      unitLabel: "1 kg pack",
      packWeightGrams: 1000,
      qty: 6,
      orig: 25000,
      sale: 12000,
      cityId: "islamabad",
      areaId: "f11",
      lat: 33.6851,
      lng: 72.9904,
      start: in1h,
      end: in6h,
      cutoff: in6h,
      safety: {
        storageType: "AMBIENT",
        storageDeclaration: "Clean dry produce crates",
        allergenStatus: "UNKNOWN",
        allergenList: [],
        packagingIntact: true,
        produceCondition: "RIPE_USE_SOON",
        conditionAssessmentAt: now.toDate().toISOString(),
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-f6-cafe",
      orgId: "demo-org-bakery",
      orgName: "Super Market Bakehouse (F-6)",
      orgLogoRef: "assets/images/logo_bakery.jpg",
      creatorUid: "demo-bakery-owner",
      type: "PREPARED",
      title: "Artisan Croissants & Sandwiches (DEMO)",
      description: "End-of-day cafe assortment from F-6 Markaz (fictional demo).",
      photoRefs: ["assets/images/croissants_sandwiches.jpg"],
      unitLabel: "box",
      packWeightGrams: null,
      qty: 8,
      orig: 120000,
      sale: 45000,
      cityId: "islamabad",
      areaId: "f6",
      lat: 33.7294,
      lng: 73.0752,
      start: in1h,
      end: in4h,
      cutoff: in4h,
      safety: {
        preparedAt: now.toDate().toISOString(),
        storageType: "AMBIENT",
        storageDeclaration: "Stored in chilled pastry display",
        allergenStatus: "KNOWN",
        allergenList: ["Wheat", "Dairy"],
        packagingIntact: true,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-f7-karahi",
      orgId: "demo-org-restaurant",
      orgName: "Jinnah Super Kitchen (F-7)",
      orgLogoRef: "assets/images/logo_restaurant.jpg",
      creatorUid: "demo-restaurant-owner",
      type: "PREPARED",
      title: "Chicken Karahi & Naan Combo (DEMO)",
      description: "Freshly packed surplus dinner portions from F-7 Markaz (fictional demo).",
      photoRefs: ["assets/images/chicken_karahi_naan.jpg"],
      unitLabel: "meal",
      packWeightGrams: null,
      qty: 10,
      orig: 95000,
      sale: 35000,
      cityId: "islamabad",
      areaId: "f7",
      lat: 33.7215,
      lng: 73.0561,
      start: in1h,
      end: in4h,
      cutoff: in4h,
      safety: {
        preparedAt: now.toDate().toISOString(),
        storageType: "AMBIENT_HOT",
        storageDeclaration: "Kept hot in insulated food warmers",
        allergenStatus: "KNOWN",
        allergenList: ["Wheat", "Dairy"],
        packagingIntact: true,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-f8-grocery",
      orgId: "demo-org-grocery",
      orgName: "Ayub Market Pantry (F-8)",
      orgLogoRef: "assets/images/logo_grocery.jpg",
      creatorUid: "demo-grocery-owner",
      type: "PACKAGED",
      title: "Greek Yogurt & Lassi Bundle (DEMO)",
      description: "Chilled dairy surplus bundle from F-8 Markaz (fictional demo).",
      photoRefs: ["assets/images/yogurt_lassi_bundle.jpg"],
      unitLabel: "bundle",
      packWeightGrams: 800,
      qty: 7,
      orig: 55000,
      sale: 22000,
      cityId: "islamabad",
      areaId: "f8",
      lat: 33.7113,
      lng: 73.0389,
      start: in1h,
      end: in6h,
      cutoff: in6h,
      safety: {
        storageType: "REFRIGERATED",
        storageDeclaration: "Stored at 4C in dairy chiller",
        allergenStatus: "KNOWN",
        allergenList: ["Dairy"],
        packagingIntact: true,
        markedDateType: "USE_BY",
        markedDateRaw: futureDateStr,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-blue-area",
      orgId: "demo-org-restaurant",
      orgName: "Jinnah Avenue Grill (Blue Area)",
      orgLogoRef: "assets/images/logo_restaurant.jpg",
      creatorUid: "demo-restaurant-owner",
      type: "PREPARED",
      title: "Office Lunch Biryani Box (DEMO)",
      description: "Surplus corporate lunch boxes near Jinnah Avenue (fictional demo).",
      photoRefs: ["assets/images/biryani_meal.jpg"],
      unitLabel: "box",
      packWeightGrams: null,
      qty: 14,
      orig: 70000,
      sale: 25000,
      cityId: "islamabad",
      areaId: "blue_area",
      lat: 33.7077,
      lng: 73.0598,
      start: in1h,
      end: in4h,
      cutoff: in4h,
      safety: {
        preparedAt: now.toDate().toISOString(),
        storageType: "AMBIENT_HOT",
        storageDeclaration: "Kept hot in sealed food-grade containers",
        allergenStatus: "KNOWN",
        allergenList: ["Dairy"],
        packagingIntact: true,
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
    {
      id: "demo-listing-i8-produce",
      orgId: "demo-org-grocery",
      orgName: "I-8 Markaz Fruit Mart",
      orgLogoRef: "assets/images/logo_grocery.jpg",
      creatorUid: "demo-grocery-owner",
      type: "PRODUCE",
      title: "Fresh Banana & Fruit Basket (DEMO)",
      description: "Ripe seasonal fruit basket ready for evening pickup in I-8 (fictional demo).",
      photoRefs: ["assets/images/fruit_basket.jpg"],
      unitLabel: "2 kg basket",
      packWeightGrams: 2000,
      qty: 5,
      orig: 48000,
      sale: 20000,
      cityId: "islamabad",
      areaId: "i8",
      lat: 33.6683,
      lng: 73.0748,
      start: in1h,
      end: in6h,
      cutoff: in6h,
      safety: {
        storageType: "AMBIENT",
        storageDeclaration: "Clean dry produce crates",
        allergenStatus: "UNKNOWN",
        allergenList: [],
        packagingIntact: true,
        produceCondition: "RIPE_USE_SOON",
        conditionAssessmentAt: now.toDate().toISOString(),
        edibleSafeDeclaration: true,
        recalled: false,
      },
    },
  ];

  for (const l of demoListings) {
    batch.set(db.collection("listings").doc(l.id), {
      orgId: l.orgId,
      creatorUid: l.creatorUid,
      type: l.type,
      title: l.title,
      description: l.description,
      photoRefs: [],
      status: "ACTIVE",
      quantityTotal: l.qty,
      availableQty: l.qty,
      reservedQty: 0,
      collectedQty: 0,
      withdrawnQty: 0,
      unitLabel: l.unitLabel,
      packWeightGrams: l.packWeightGrams,
      priceOriginalPaisa: l.orig,
      priceSalePaisa: l.sale,
      version: 1,
      batchId: l.id,
      pickupStartAt: l.start,
      pickupEndAt: l.end,
      safeHandoverAt: l.cutoff,
      effectiveCutoffAt: l.cutoff,
      cityId: l.cityId,
      areaId: l.areaId,
      policyVersion: "demo-v1",
      safety: l.safety,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    });
    batch.set(db.collection("publicListings").doc(l.id), {
      listingId: l.id,
      orgId: l.orgId,
      orgName: l.orgName,
      orgLogoRef: l.orgLogoRef ?? null,
      verificationBadge: "PLATFORM_VERIFIED",
      type: l.type,
      title: l.title,
      description: l.description,
      photoRefs: l.photoRefs ?? [],
      unitLabel: l.unitLabel,
      packWeightGrams: l.packWeightGrams,
      availableQty: l.qty,
      priceOriginalPaisa: l.orig,
      priceSalePaisa: l.sale,
      pickupStartAt: l.start,
      pickupEndAt: l.end,
      effectiveCutoffAt: l.cutoff,
      markedDateType: l.safety.markedDateType ?? null,
      markedDateRaw: l.safety.markedDateRaw ?? null,
      produceCondition: l.safety.produceCondition ?? null,
      allergenStatus: l.safety.allergenStatus,
      allergenList: l.safety.allergenList,
      storageType: l.safety.storageType,
      storageDeclaration: l.safety.storageDeclaration,
      cityId: l.cityId,
      areaId: l.areaId,
      lat: l.lat ?? null,
      lng: l.lng ?? null,
      status: "ACTIVE",
      version: 1,
      updatedAt: now,
    });
  }

  // Expired listing (not in publicListings) for testing expired states
  batch.set(db.collection("listings").doc("demo-listing-expired"), {
    orgId: "demo-org-bakery",
    creatorUid: "demo-bakery-owner",
    type: "PREPARED",
    title: "Earlier Morning Scones (EXPIRED DEMO)",
    description: "Expired demo listing.",
    photoRefs: [],
    status: "EXPIRED",
    quantityTotal: 5,
    availableQty: 0,
    reservedQty: 0,
    collectedQty: 0,
    withdrawnQty: 5,
    unitLabel: "box",
    packWeightGrams: null,
    priceOriginalPaisa: 50000,
    priceSalePaisa: 20000,
    version: 2,
    batchId: "demo-listing-expired",
    pickupStartAt: past2h,
    pickupEndAt: past2h,
    safeHandoverAt: past2h,
    effectiveCutoffAt: past2h,
    cityId: "islamabad",
    areaId: "f10",
    policyVersion: "demo-v1",
    safety: { storageType: "AMBIENT", packagingIntact: true, edibleSafeDeclaration: true, recalled: false },
    createdAt: past2h,
    updatedAt: now,
    schemaVersion: 1,
  });

  // Demo Orders for Consumer A (§20: one prior collected, one pending reservation)
  batch.set(db.collection("orders").doc("demo-order-collected"), {
    buyerUid: "demo-consumer-a",
    orgId: "demo-org-bakery",
    listingId: "demo-listing-bakery",
    batchId: "demo-listing-bakery",
    qty: 1,
    status: "COLLECTED",
    unitPricePaisa: 35000,
    referencePricePaisa: 100000,
    totalPaisa: 35000,
    paymentMethod: "CASH_ON_PICKUP",
    paymentStatus: "CASH_RECORDED",
    listingVersion: 1,
    itemSnapshot: {
      title: "Surplus Pastry Box (DEMO)",
      unitLabel: "box",
      orgName: "Demo Bakery (F-10)",
      storageType: "AMBIENT",
      allergenStatus: "KNOWN",
      allergenList: ["Wheat", "Dairy", "Eggs"],
    },
    pickupStartAt: past2h,
    pickupEndAt: in1h,
    effectiveCutoffAt: in1h,
    cancelCutoffAt: past2h,
    statusReason: null,
    version: 2,
    createdAt: past2h,
    updatedAt: now,
    collectedAt: now,
    schemaVersion: 1,
  });

  batch.set(db.collection("orders").doc("demo-order-reserved"), {
    buyerUid: "demo-consumer-a",
    orgId: "demo-org-restaurant",
    listingId: "demo-listing-restaurant",
    batchId: "demo-listing-restaurant",
    qty: 1,
    status: "RESERVED",
    unitPricePaisa: 20000,
    referencePricePaisa: 65000,
    totalPaisa: 20000,
    paymentMethod: "CASH_ON_PICKUP",
    paymentStatus: "UNPAID",
    listingVersion: 1,
    itemSnapshot: {
      title: "Chicken Biryani Meal Box (DEMO)",
      unitLabel: "meal",
      orgName: "Demo Restaurant (G-9)",
      storageType: "AMBIENT_HOT",
      allergenStatus: "KNOWN",
      allergenList: ["Dairy"],
    },
    pickupStartAt: in1h,
    pickupEndAt: in4h,
    effectiveCutoffAt: in4h,
    cancelCutoffAt: in1h,
    statusReason: null,
    version: 1,
    createdAt: now,
    updatedAt: now,
    collectedAt: null,
    schemaVersion: 1,
  });

  // Demo Events & Donations (§20)
  batch.set(db.collection("events").doc("demo-event-hall"), {
    ownerUid: "demo-hall-owner",
    orgId: "demo-org-hall",
    eventType: "WEDDING",
    eventAt: in4h,
    cityId: "islamabad",
    areaId: "g13",
    privateVenue: "Grand Marquee Hall 2, G-13 (Demo)",
    designatedCollectionPoint: "Service Gate B, G-13 (Demo)",
    venuePermissionEvidenceIds: [],
    contact: { name: "Hamza Sheikh" },
    crowdPlan: "Token queue at Service Gate B",
    estimatedPortions: 80,
    status: "APPROVED_SCHEDULED",
    reviewRevision: 1,
    distributionPlan: "DIRECT",
    createdAt: now,
    updatedAt: now,
    schemaVersion: 1,
  });
  batch.set(db.collection("donations").doc("demo-donation-hall"), {
    eventId: "demo-event-hall",
    donorUid: "demo-hall-owner",
    orgId: "demo-org-hall",
    sourceListingId: null,
    mode: "DIRECT",
    cityId: "islamabad",
    areaId: "g13",
    designatedCollectionPoint: "Service Gate B, G-13 (Demo)",
    title: "Wedding Valima Surplus (DEMO)",
    description: "Scheduled wedding hall event awaiting actual food confirmation.",
    foodType: "PREPARED",
    storageType: "AMBIENT_HOT",
    storageDeclaration: "Hot insulated chafing containers",
    allergenStatus: "KNOWN",
    allergenList: ["Dairy", "Nuts"],
    status: "APPROVED_SCHEDULED",
    actualConfirmed: false,
    quantityTotal: 80,
    availableQty: 0,
    committedQty: 0,
    handedOverQty: 0,
    withdrawnQty: 0,
    maxPerClaim: 4,
    pickupStartAt: in4h,
    pickupEndAt: in6h,
    safeHandoverAt: in6h,
    effectiveCutoffAt: in6h,
    policyVersion: "demo-v1",
    approvalRevision: 1,
    userFacingReason: "Schedule approved",
    version: 1,
    createdAt: now,
    updatedAt: now,
    schemaVersion: 1,
  });

  // Individual Host: Direct 20-portion OPEN donation + Charity 150-portion donation
  batch.set(db.collection("donations").doc("demo-donation-direct"), {
    eventId: "demo-event-direct",
    donorUid: "demo-individual-host",
    orgId: null,
    sourceListingId: null,
    mode: "DIRECT",
    cityId: "islamabad",
    areaId: "f10",
    designatedCollectionPoint: "F-10 Park Community Gate (Demo)",
    title: "Family Event Chicken Pulao (DEMO)",
    description: "Unserved surplus portions packed in boxes (fictional demo).",
    foodType: "PREPARED",
    storageType: "AMBIENT_HOT",
    storageDeclaration: "Packed in thermal boxes",
    allergenStatus: "UNKNOWN",
    allergenList: [],
    status: "OPEN",
    actualConfirmed: true,
    quantityTotal: 20,
    availableQty: 20,
    committedQty: 0,
    handedOverQty: 0,
    withdrawnQty: 0,
    maxPerClaim: 4,
    pickupStartAt: in1h,
    pickupEndAt: in6h,
    safeHandoverAt: in6h,
    effectiveCutoffAt: in6h,
    policyVersion: "demo-v1",
    approvalRevision: 1,
    userFacingReason: "Verified demo direct donation",
    version: 1,
    createdAt: now,
    updatedAt: now,
    schemaVersion: 1,
  });
  batch.set(db.collection("publicDonations").doc("demo-donation-direct"), {
    donationId: "demo-donation-direct",
    title: "Family Event Chicken Pulao (DEMO)",
    foodType: "PREPARED",
    description: "Unserved surplus portions packed in boxes (fictional demo).",
    cityId: "islamabad",
    areaId: "f10",
    designatedCollectionPoint: "F-10 Park Community Gate (Demo)",
    availableQty: 20,
    maxPerClaim: 4,
    pickupStartAt: in1h,
    pickupEndAt: in6h,
    effectiveCutoffAt: in6h,
    storageType: "AMBIENT_HOT",
    allergenStatus: "UNKNOWN",
    allergenList: [],
    status: "OPEN",
    version: 1,
    updatedAt: now,
  });

  // Demo Charity Profiles & 150-portion CHARITY donation (§20)
  batch.set(db.collection("charityProfiles").doc("demo-org-charity-a"), {
    enabled: true,
    serviceAreaIds: ["f10", "f11", "g9", "g13"],
    foodCapabilities: ["PREPARED", "PACKAGED", "PRODUCE"],
    handlesChilled: true,
    capacityPerDay: 100,
    operatingHours: "08:00-23:00 PKT",
    maxPerPickup: 100,
    updatedAt: now,
    schemaVersion: 1,
  });
  batch.set(db.collection("charityProfiles").doc("demo-org-charity-b"), {
    enabled: true,
    serviceAreaIds: ["f10", "g9", "saddar"],
    foodCapabilities: ["PREPARED", "PACKAGED", "PRODUCE"],
    handlesChilled: true,
    capacityPerDay: 80,
    operatingHours: "08:00-23:00 PKT",
    maxPerPickup: 80,
    updatedAt: now,
    schemaVersion: 1,
  });

  batch.set(db.collection("donations").doc("demo-donation-charity"), {
    eventId: "demo-event-charity",
    donorUid: "demo-individual-host",
    orgId: null,
    sourceListingId: null,
    mode: "CHARITY",
    cityId: "islamabad",
    areaId: "f10",
    designatedCollectionPoint: "F-10 Markaz Community Hall (Demo)",
    title: "Wedding Walima Bulk Surplus (DEMO)",
    description: "150 portions ready for verified charity collection (fictional demo).",
    foodType: "PREPARED",
    storageType: "AMBIENT_HOT",
    storageDeclaration: "Insulated bulk containers",
    allergenStatus: "KNOWN",
    allergenList: ["Dairy"],
    status: "OPEN",
    actualConfirmed: true,
    quantityTotal: 150,
    availableQty: 150,
    committedQty: 0,
    handedOverQty: 0,
    withdrawnQty: 0,
    maxPerClaim: 150,
    pickupStartAt: in1h,
    pickupEndAt: in6h,
    safeHandoverAt: in6h,
    effectiveCutoffAt: in6h,
    policyVersion: "demo-v1",
    approvalRevision: 1,
    userFacingReason: "Approved for charity collection",
    version: 1,
    createdAt: now,
    updatedAt: now,
    schemaVersion: 1,
  });

  for (const cId of ["demo-org-charity-a", "demo-org-charity-b"]) {
    batch.set(
      db.collection("charityOffers").doc(cId).collection("items").doc("demo-donation-charity"),
      {
        donationId: "demo-donation-charity",
        areaId: "f10",
        foodType: "PREPARED",
        title: "Wedding Walima Bulk Surplus (DEMO)",
        availableQty: 150,
        pickupStartAt: in1h,
        pickupEndAt: in6h,
        effectiveCutoffAt: in6h,
        rank: cId === "demo-org-charity-a" ? 1 : 2,
        offerVersion: 1,
        updatedAt: now,
      },
    );
  }

  // Pending safety report for admin moderation walkthrough (§20)
  batch.set(db.collection("reports").doc("demo-report-safety"), {
    reporterUid: "demo-consumer-a",
    resourceType: "LISTING",
    resourceId: "demo-listing-bakery",
    category: "FOOD_SAFETY",
    description: "Demo pending safety report for admin moderation testing.",
    evidenceIds: [],
    status: "OPEN",
    assignedAdmin: null,
    userFacingResolution: null,
    version: 1,
    createdAt: now,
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
