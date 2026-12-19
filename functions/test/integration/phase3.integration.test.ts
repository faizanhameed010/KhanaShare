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

async function createUserClient(uid: string, phone: string) {
  const { auth: adminAuth, db: adminDb } = getAdmin();
  try {
    await adminAuth.getUser(uid);
  } catch {
    await adminAuth.createUser({ uid, phoneNumber: phone });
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
  const app = initializeApp({ apiKey: "demo", projectId }, `p3-${uid}-${randomUUID()}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const functions = getFunctions(app, "asia-south1");
  connectFunctionsEmulator(functions, "127.0.0.1", 5001);
  const firestore = getFirestore(app);
  connectFirestoreEmulator(firestore, "127.0.0.1", 8080);
  await signInWithCustomToken(auth, token);
  return { functions, firestore };
}

describe("Phase 3 integration — Orders & pickup (AT-05, AT-06, AT-09, AT-10, AT-11)", () => {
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

  it("handles atomic reserve, idempotency, price change, cancel, and single-use QR pickup", async () => {
    const { db } = getAdmin();
    const { functions: sellerFn } = await createUserClient("p3-seller", "+923008880001");
    const { functions: wrongSellerFn } = await createUserClient("p3-wrong-seller", "+923008880002");
    const { functions: buyer1Fn, firestore: buyer1Fs } = await createUserClient(
      "p3-buyer-1",
      "+923008880003",
    );
    const { functions: buyer2Fn } = await createUserClient("p3-buyer-2", "+923008880004");

    await db.collection("organizations").doc("p3-org-bakery").set({
      type: "BAKERY",
      ownerUid: "p3-seller",
      displayName: "P3 Bakery",
      cityId: "islamabad",
      areaId: "f10",
      status: "ACTIVE",
      verifiedCategories: ["PREPARED"],
    });
    await db.collection("memberships").doc("p3-org-bakery_p3-seller").set({
      orgId: "p3-org-bakery",
      uid: "p3-seller",
      memberRole: "OWNER",
      active: true,
    });

    const nowMs = Date.now();
    const created = (
      await httpsCallable(sellerFn, "createListing")({
        requestId: randomUUID(),
        orgId: "p3-org-bakery",
        type: "PREPARED",
        listingFields: {
          title: "P3 Pastry Box",
          description: "Fresh pastries",
          quantityTotal: 3,
          unitLabel: "box",
          priceOriginalPaisa: 100000,
          priceSalePaisa: 35000,
          pickupStartAt: new Date(nowMs + 1800_000).toISOString(),
          pickupEndAt: new Date(nowMs + 4 * 3600_000).toISOString(),
          safeHandoverAt: new Date(nowMs + 4 * 3600_000).toISOString(),
          safety: {
            preparedAt: new Date(nowMs - 600_000).toISOString(),
            storageType: "AMBIENT",
            storageDeclaration: "Clean cabinet",
            allergenStatus: "KNOWN",
            allergenList: ["Wheat"],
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

    // AT-06: idempotent replay returns same order; same key + different qty fails
    const reqId = randomUUID();
    const ord1 = (
      await httpsCallable(buyer1Fn, "reserveOrder")({
        requestId: reqId,
        listingId: created.listingId,
        qty: 2,
        expectedVersion: 2,
        expectedPricePaisa: 35000,
      })
    ).data as { orderId: string; totalPaisa: number };

    expect(ord1.totalPaisa).toBe(70000);
    const replay = (
      await httpsCallable(buyer1Fn, "reserveOrder")({
        requestId: reqId,
        listingId: created.listingId,
        qty: 2,
        expectedVersion: 2,
        expectedPricePaisa: 35000,
      })
    ).data as { orderId: string };
    expect(replay.orderId).toBe(ord1.orderId);

    await expect(
      httpsCallable(buyer1Fn, "reserveOrder")({
        requestId: reqId,
        listingId: created.listingId,
        qty: 1,
        expectedVersion: 2,
        expectedPricePaisa: 35000,
      }),
    ).rejects.toThrow();

    // AT-09: seller edits price -> existing order price unchanged, stale checkout rejected
    await httpsCallable(sellerFn, "updateListing")({
      requestId: randomUUID(),
      listingId: created.listingId,
      expectedVersion: 3,
      fields: { priceSalePaisa: 40000 },
    });
    const ordSnap = await getDoc(doc(buyer1Fs, "orders", ord1.orderId));
    expect(ordSnap.data()?.unitPricePaisa).toBe(35000);

    await expect(
      httpsCallable(buyer2Fn, "reserveOrder")({
        requestId: randomUUID(),
        listingId: created.listingId,
        qty: 1,
        expectedVersion: 3,
        expectedPricePaisa: 35000,
      }),
    ).rejects.toThrow(/price/i);

    // AT-05: 1 unit left -> two parallel buyers race with current version=4 & price=40000
    const results = await Promise.allSettled([
      httpsCallable(buyer1Fn, "reserveOrder")({
        requestId: randomUUID(),
        listingId: created.listingId,
        qty: 1,
        expectedVersion: 4,
        expectedPricePaisa: 40000,
      }),
      httpsCallable(buyer2Fn, "reserveOrder")({
        requestId: randomUUID(),
        listingId: created.listingId,
        qty: 1,
        expectedVersion: 4,
        expectedPricePaisa: 40000,
      }),
    ]);
    const fulfilled = results.filter((r) => r.status === "fulfilled");
    const rejected = results.filter((r) => r.status === "rejected");
    expect(fulfilled.length).toBe(1);
    expect(rejected.length).toBe(1);

    // AT-11: buyer1 issues pickup token for ord1; wrong seller & wrong code fail; valid pickup succeeds once
    const tokenRes = (
      await httpsCallable(buyer1Fn, "issuePickupToken")({
        requestId: randomUUID(),
        resourceType: "ORDER",
        resourceId: ord1.orderId,
      })
    ).data as { token: string; fallbackCode: string };

    await expect(
      httpsCallable(wrongSellerFn, "confirmPickup")({
        requestId: randomUUID(),
        resourceType: "ORDER",
        resourceId: ord1.orderId,
        token: tokenRes.token,
        cashConfirmed: true,
      }),
    ).rejects.toThrow();

    await expect(
      httpsCallable(sellerFn, "confirmPickup")({
        requestId: randomUUID(),
        resourceType: "ORDER",
        resourceId: ord1.orderId,
        token: "WRONG_CODE",
        cashConfirmed: true,
      }),
    ).rejects.toThrow();

    const verifier = await db.collection("pickupSecrets").doc(`ORDER_${ord1.orderId}`).get();
    expect(verifier.get("failedAttempts")).toBe(1);

    const collected = (
      await httpsCallable(sellerFn, "confirmPickup")({
        requestId: randomUUID(),
        resourceType: "ORDER",
        resourceId: ord1.orderId,
        token: tokenRes.fallbackCode,
        cashConfirmed: true,
      })
    ).data as { status: string; paymentStatus: string };
    expect(collected.status).toBe("COLLECTED");
    expect(collected.paymentStatus).toBe("CASH_RECORDED");

    // Replay with different requestId must fail because token is consumed & order is COLLECTED
    await expect(
      httpsCallable(sellerFn, "confirmPickup")({
        requestId: randomUUID(),
        resourceType: "ORDER",
        resourceId: ord1.orderId,
        token: tokenRes.token,
        cashConfirmed: true,
      }),
    ).rejects.toThrow();

    // AT-10: winner of the race cancels before pickup -> stock released back to available
    const raceWinnerOrderId = (
      (fulfilled[0] as PromiseFulfilledResult<{ data: { orderId: string } }>).value.data
    ).orderId;
    const winnerFn = results[0]?.status === "fulfilled" ? buyer1Fn : buyer2Fn;
    await httpsCallable(winnerFn, "cancelOrder")({
      requestId: randomUUID(),
      orderId: raceWinnerOrderId,
      reason: "Cannot make pickup window",
      expectedVersion: 1,
    });
    const listingAfterCancel = await db.collection("listings").doc(created.listingId).get();
    expect(listingAfterCancel.data()?.availableQty).toBe(1);
    expect(listingAfterCancel.data()?.collectedQty).toBe(2);
  }, 30_000);
});
