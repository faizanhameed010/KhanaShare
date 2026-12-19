import { randomUUID } from "node:crypto";
import { initializeApp } from "firebase/app";
import { connectAuthEmulator, getAuth, signInWithCustomToken } from "firebase/auth";
import { connectFirestoreEmulator, doc, getDoc, getFirestore } from "firebase/firestore";
import { connectFunctionsEmulator, getFunctions, httpsCallable } from "firebase/functions";
import { getApps, initializeApp as initializeAdminApp } from "firebase-admin/app";
import { getAuth as getAdminAuth } from "firebase-admin/auth";
import { getFirestore as getAdminFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";

const projectId = "demo-khanashare";

function getAdmin() {
  if (getApps().length === 0) {
    initializeAdminApp({ projectId });
  }
  return { auth: getAdminAuth(), db: getAdminFirestore() };
}

async function createUserClient(uid: string, phone: string, isAdmin = false) {
  const { auth: adminAuth, db: adminDb } = getAdmin();
  try {
    await adminAuth.getUser(uid);
  } catch {
    await adminAuth.createUser({ uid, phoneNumber: phone });
  }
  if (isAdmin) {
    await adminAuth.setCustomUserClaims(uid, { admin: true });
    await adminDb.collection("adminAccess").doc(uid).set({
      active: true,
      capabilities: ["REVIEWER", "MODERATOR", "OPERATIONS", "SUPER_ADMIN"],
      grantedBy: "test",
      grantedAt: Timestamp.now(),
      schemaVersion: 1,
    });
  }
  const now = Timestamp.now();
  await adminDb.collection("users").doc(uid).set({
    displayName: uid,
    cityId: "islamabad",
    areaId: "f10",
    locale: "en",
    status: "ACTIVE",
    version: 1,
    createdAt: now,
    updatedAt: now,
  });

  const token = await adminAuth.createCustomToken(uid);
  const app = initializeApp({ apiKey: "demo", projectId }, `p6-${uid}-${randomUUID()}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const functions = getFunctions(app, "asia-south1");
  connectFunctionsEmulator(functions, "127.0.0.1", 5001);
  const firestore = getFirestore(app);
  connectFirestoreEmulator(firestore, "127.0.0.1", 8080);
  await signInWithCustomToken(auth, token);
  return { functions, firestore };
}

describe("Phase 6 integration — Moderation, suspension & safety recall (AT-04, AT-17, AT-21)", () => {
  beforeAll(async () => {
    const { db } = getAdmin();
    await db.collection("policies").doc("demo-v1").set({
      policyVersionId: "demo-v1",
      policyStatus: "ACTIVE",
      maxUnitsPerOrder: 5,
      defaultDateOnlyCutoffHourPkt: 18,
    });
    await db.collection("config").doc("activePolicy").set({ policyVersionId: "demo-v1" });
  });

  it("AT-04 & AT-17: suspends org, quarantines listing, cancels active order & notifies buyer", async () => {
    const { db } = getAdmin();
    const { functions: sellerFn } = await createUserClient("p6-seller", "+923005550001");
    const { functions: buyerFn, firestore: buyerFs } = await createUserClient(
      "p6-buyer",
      "+923005550002",
    );
    const { functions: adminFn } = await createUserClient("p6-admin", "+923005550099", true);

    await db.collection("organizations").doc("p6-org").set({
      type: "BAKERY",
      ownerUid: "p6-seller",
      displayName: "P6 Bakery",
      cityId: "islamabad",
      areaId: "f10",
      status: "ACTIVE",
      verifiedCategories: ["PREPARED"],
      version: 1,
    });
    await db.collection("memberships").doc("p6-org_p6-seller").set({
      orgId: "p6-org",
      uid: "p6-seller",
      memberRole: "OWNER",
      active: true,
    });

    const nowMs = Date.now();
    const created = (
      await httpsCallable(sellerFn, "createListing")({
        requestId: randomUUID(),
        orgId: "p6-org",
        type: "PREPARED",
        listingFields: {
          title: "P6 Recall Test Box",
          description: "Test food item",
          quantityTotal: 5,
          unitLabel: "box",
          priceOriginalPaisa: 50000,
          priceSalePaisa: 20000,
          pickupStartAt: new Date(nowMs + 1800_000).toISOString(),
          pickupEndAt: new Date(nowMs + 4 * 3600_000).toISOString(),
          safeHandoverAt: new Date(nowMs + 4 * 3600_000).toISOString(),
          safety: {
            preparedAt: new Date(nowMs - 600_000).toISOString(),
            storageType: "AMBIENT",
            storageDeclaration: "Cabinet",
            allergenStatus: "UNKNOWN",
            allergenList: [],
            packagingIntact: true,
            edibleSafeDeclaration: true,
          },
        },
      })
    ).data as { listingId: string; version: number };

    await httpsCallable(sellerFn, "publishListing")({
      requestId: randomUUID(),
      listingId: created.listingId,
      expectedVersion: created.version,
    });

    // Buyer reserves 1 unit
    const ord = (
      await httpsCallable(buyerFn, "reserveOrder")({
        requestId: randomUUID(),
        listingId: created.listingId,
        qty: 1,
        expectedVersion: 2,
        expectedPricePaisa: 20000,
      })
    ).data as { orderId: string };

    // AT-17: Admin quarantines listing -> removes publicListings, cancels order CANCELED_SAFETY, notifies buyer
    await httpsCallable(adminFn, "adminModerate")({
      requestId: randomUUID(),
      entityType: "LISTING",
      id: created.listingId,
      action: "QUARANTINE",
      reason: "Refrigeration failure reported",
    });

    const pubAfter = await getDoc(doc(buyerFs, "publicListings", created.listingId));
    expect(pubAfter.exists()).toBe(false);

    const ordAfter = await getDoc(doc(buyerFs, "orders", ord.orderId));
    expect(ordAfter.data()?.status).toBe("CANCELED_SAFETY");

    // New reservation fails
    await expect(
      httpsCallable(buyerFn, "reserveOrder")({
        requestId: randomUUID(),
        listingId: created.listingId,
        qty: 1,
        expectedVersion: 4,
        expectedPricePaisa: 20000,
      }),
    ).rejects.toThrow();

    // Buyer received SAFETY_RECALL notification
    const notifs = await db
      .collection("notifications")
      .doc("p6-buyer")
      .collection("items")
      .where("type", "==", "SAFETY_RECALL")
      .get();
    expect(notifs.empty).toBe(false);

    // AT-04: Admin suspends organization -> seller can no longer create/publish listings
    await httpsCallable(adminFn, "adminModerate")({
      requestId: randomUUID(),
      entityType: "ORGANIZATION",
      id: "p6-org",
      action: "SUSPEND",
      reason: "Repeated safety violations",
    });

    await expect(
      httpsCallable(sellerFn, "createListing")({
        requestId: randomUUID(),
        orgId: "p6-org",
        type: "PREPARED",
        listingFields: {
          title: "Blocked Box",
          description: "Should fail",
          quantityTotal: 2,
          unitLabel: "box",
          priceOriginalPaisa: 50000,
          priceSalePaisa: 20000,
          pickupStartAt: new Date(nowMs + 1800_000).toISOString(),
          pickupEndAt: new Date(nowMs + 4 * 3600_000).toISOString(),
          safeHandoverAt: new Date(nowMs + 4 * 3600_000).toISOString(),
          safety: {
            preparedAt: new Date(nowMs - 600_000).toISOString(),
            storageType: "AMBIENT",
            storageDeclaration: "Cabinet",
            allergenStatus: "UNKNOWN",
            allergenList: [],
            packagingIntact: true,
            edibleSafeDeclaration: true,
          },
        },
      }),
    ).rejects.toThrow();

    const stale = db.collection("donations").doc("p6-stale");
    const published = db.collection("publicDonations").doc(stale.id);
    await stale.set({
      status: "OPEN", version: 1, effectiveCutoffAt: Timestamp.now(),
      availableQty: 8, withdrawnQty: 2,
    });
    await published.set({ availableQty: 8 });
    const sweep = httpsCallable(adminFn, "runExpirySweepNow");
    await sweep({});
    await sweep({});
    expect((await published.get()).exists).toBe(false);
    expect((await stale.get()).data()).toMatchObject({
      status: "EXPIRED", availableQty: 0, withdrawnQty: 10, version: 2,
    });
  }, 30_000);
});
