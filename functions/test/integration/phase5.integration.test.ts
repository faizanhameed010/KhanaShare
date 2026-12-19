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
  const app = initializeApp({ apiKey: "demo", projectId }, `p5-${uid}-${randomUUID()}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const functions = getFunctions(app, "asia-south1");
  connectFunctionsEmulator(functions, "127.0.0.1", 5001);
  const firestore = getFirestore(app);
  connectFirestoreEmulator(firestore, "127.0.0.1", 8080);
  await signInWithCustomToken(auth, token);
  return { functions, firestore };
}

describe("Phase 5 integration — Charity matching, split, capacity & distribution (AT-14, AT-15)", () => {
  beforeAll(async () => {
    const { db } = getAdmin();
    await db.collection("cities").doc("islamabad").collection("areas").doc("f10").set({
      nameEn: "F-10",
      enabled: true,
    });
  });

  it("AT-14 & AT-15: splits 150 portions across 2 charities (100+50), enforces capacity, pickup & distribution", async () => {
    const { db } = getAdmin();
    const { functions: hostFn } = await createUserClient("p5-host", "+923006660001");
    const { functions: charAFn, firestore: charAFs } = await createUserClient(
      "p5-char-a-user",
      "+923006660002",
    );
    const { functions: charBFn } = await createUserClient("p5-char-b-user", "+923006660003");
    const { functions: ineligFn } = await createUserClient("p5-char-c-user", "+923006660004");

    const now = Timestamp.now();
    // Seed 3 charity orgs: A (cap 100, f10), B (cap 80, f10), C (ineligible area g13)
    for (const c of [
      { id: "p5-char-a", uid: "p5-char-a-user", cap: 100, area: "f10" },
      { id: "p5-char-b", uid: "p5-char-b-user", cap: 80, area: "f10" },
      { id: "p5-char-c", uid: "p5-char-c-user", cap: 50, area: "g13" },
    ]) {
      await db.collection("organizations").doc(c.id).set({
        type: "CHARITY",
        ownerUid: c.uid,
        displayName: c.id,
        cityId: "islamabad",
        areaId: c.area,
        status: "ACTIVE",
        verifiedCategories: ["CHARITY_COLLECTION"],
      });
      await db.collection("memberships").doc(`${c.id}_${c.uid}`).set({
        orgId: c.id,
        uid: c.uid,
        memberRole: "OWNER",
        active: true,
      });
      await db.collection("charityProfiles").doc(c.id).set({
        enabled: true,
        serviceAreaIds: [c.area],
        foodCapabilities: ["PREPARED"],
        handlesChilled: true,
        capacityPerDay: c.cap,
        updatedAt: now,
      });
    }

    const settings = { orgId: "p5-char-a", fields: { maxPerPickup: 100, capacityPerDay: 100 } };
    await db.collection("memberships").doc("p5-char-a_p5-char-c-user").set({
      orgId: "p5-char-a", uid: "p5-char-c-user", memberRole: "STAFF", active: true,
    });
    await expect(httpsCallable(ineligFn, "updateCharityProfile")({
      requestId: randomUUID(), ...settings,
    })).rejects.toThrow(/managers/i);
    await db.collection("memberships").doc("p5-char-a_p5-char-c-user").delete();
    await httpsCallable(charAFn, "updateCharityProfile")({ requestId: randomUUID(), ...settings });

    // Seed an OPEN 150-portion CHARITY donation directly for Phase 5 test
    const donId = "p5-don-150";
    const in2h = new Date(Date.now() + 2 * 3600_000).toISOString();
    const in5h = Timestamp.fromMillis(Date.now() + 5 * 3600_000);
    await db.collection("events").doc("p5-ev-150").set({
      ownerUid: "p5-host",
      privateVenue: "Secret Hall 1, F-10",
      contact: { name: "Host" },
    });
    await db.collection("donations").doc(donId).set({
      eventId: "p5-ev-150",
      donorUid: "p5-host",
      mode: "CHARITY",
      offerOrgIds: ["p5-char-a", "p5-char-b"],
      cityId: "islamabad",
      areaId: "f10",
      designatedCollectionPoint: "Hall Gate 1",
      title: "150-Portion Charity Donation",
      foodType: "PREPARED",
      storageType: "AMBIENT_HOT",
      status: "OPEN",
      actualConfirmed: true,
      quantityTotal: 150,
      availableQty: 150,
      committedQty: 0,
      handedOverQty: 0,
      withdrawnQty: 0,
      pickupStartAt: now,
      pickupEndAt: in5h,
      safeHandoverAt: in5h,
      effectiveCutoffAt: in5h,
      version: 1,
      createdAt: now,
      updatedAt: now,
    });

    // AT-14: ineligible charity C cannot read private venue or allocate
    await expect(
      httpsCallable(ineligFn, "getPrivateHandoverDetails")({
        resourceType: "DONATION",
        id: donId,
      }),
    ).rejects.toThrow();
    await expect(
      httpsCallable(ineligFn, "acceptDonation")({
        requestId: randomUUID(),
        donationId: donId,
        charityOrgId: "p5-char-c",
        qty: 10,
        eta: in2h,
        expectedVersion: 1,
      }),
    ).rejects.toThrow();

    // Charity A accepts 100
    const allocARes = (
      await httpsCallable(charAFn, "acceptDonation")({
        requestId: randomUUID(),
        donationId: donId,
        charityOrgId: "p5-char-a",
        qty: 100,
        eta: in2h,
        expectedVersion: 1,
      })
    ).data as { allocationId: string };

    // Now Charity A can view private handover details
    const priv = (
      await httpsCallable(charAFn, "getPrivateHandoverDetails")({
        resourceType: "ALLOCATION",
        id: allocARes.allocationId,
      })
    ).data as { privateVenue: string };
    expect(priv.privateVenue).toBe("Secret Hall 1, F-10");

    // Charity B accepts remaining 50
    const offerB = db.collection("charityOffers").doc("p5-char-b").collection("items").doc(donId);
    expect((await offerB.get()).data()).toMatchObject({ availableQty: 50, offerVersion: 2 });
    const allocBRes = (
      await httpsCallable(charBFn, "acceptDonation")({
        requestId: randomUUID(),
        donationId: donId,
        charityOrgId: "p5-char-b",
        qty: 50,
        eta: in2h,
        expectedVersion: 2,
      })
    ).data as { allocationId: string };

    expect((await offerB.get()).exists).toBe(false);

    // Third attempt fails (0 remaining)
    await expect(
      httpsCallable(charBFn, "acceptDonation")({
        requestId: randomUUID(),
        donationId: donId,
        charityOrgId: "p5-char-b",
        qty: 10,
        eta: in2h,
        expectedVersion: 3,
      }),
    ).rejects.toThrow();

    // AT-15: Charity B cancels -> capacity & donation portions released once
    await httpsCallable(charBFn, "cancelAllocation")({
      requestId: randomUUID(),
      allocationId: allocBRes.allocationId,
      reason: "Vehicle unavailable",
      expectedVersion: 1,
    });
    expect((await offerB.get()).data()).toMatchObject({ availableQty: 50, offerVersion: 4 });
    const donAfterCancel = await db.collection("donations").doc(donId).get();
    expect(donAfterCancel.data()?.availableQty).toBe(50);

    // Charity A confirms pickup of 100 and records distribution (95 distributed, 5 discarded)
    await donAfterCancel.ref.update({ effectiveCutoffAt: Timestamp.now() });
    await expect(httpsCallable(hostFn, "confirmCharityPickup")({
      requestId: randomUUID(),
      allocationId: allocARes.allocationId,
      actualCollectedQty: 100,
      expectedVersion: 1,
    })).rejects.toThrow(/cutoff/i);
    await donAfterCancel.ref.update({ effectiveCutoffAt: donAfterCancel.get("effectiveCutoffAt") });
    await httpsCallable(hostFn, "confirmCharityPickup")({
      requestId: randomUUID(),
      allocationId: allocARes.allocationId,
      actualCollectedQty: 100,
      expectedVersion: 1,
    });
    await httpsCallable(charAFn, "recordDistribution")({
      requestId: randomUUID(),
      allocationId: allocARes.allocationId,
      distributedQty: 95,
      discardedQty: 5,
      coarseArea: "G-9 Sector",
      reason: "5 damaged in transit",
      expectedVersion: 2,
    });

    const allocASnap = await getDoc(doc(charAFs, "allocations", allocARes.allocationId));
    expect(allocASnap.data()?.status).toBe("PARTIALLY_DISTRIBUTED");
    expect(allocASnap.data()?.distributedQty).toBe(95);
    expect(allocASnap.data()?.discardedQty).toBe(5);
  }, 30_000);
});
