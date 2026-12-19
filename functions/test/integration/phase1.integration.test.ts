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

async function createClientForUser(uid: string, phone: string, isAdmin = false) {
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
      capabilities: ["REVIEWER", "SUPER_ADMIN"],
      grantedBy: "test",
      grantedAt: Timestamp.now(),
      schemaVersion: 1,
    });
  }
  const token = await adminAuth.createCustomToken(uid);
  const app = initializeApp({ apiKey: "demo", projectId }, `client-${uid}-${randomUUID()}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const functions = getFunctions(app, "asia-south1");
  connectFunctionsEmulator(functions, "127.0.0.1", 5001);
  const firestore = getFirestore(app);
  connectFirestoreEmulator(firestore, "127.0.0.1", 8080);

  await signInWithCustomToken(auth, token);
  return { functions, firestore };
}

describe("Phase 1 integration — Identity & roles (AT-01, AT-02, AT-03)", () => {
  beforeAll(async () => {
    const { db } = getAdmin();
    await db.collection("cities").doc("islamabad").collection("areas").doc("f10").set({
      nameEn: "F-10",
      enabled: true,
    });
  });

  it("AT-01: bootstrapProfile is idempotent and returns same UID/profile", async () => {
    const { functions } = await createClientForUser("it-user-1", "+923001230001");
    const bootstrap = httpsCallable(functions, "bootstrapProfile");

    const first = (await bootstrap({ displayName: "Test User" })).data as Record<string, unknown>;
    const second = (await bootstrap({ displayName: "Different Name Ignored" })).data as Record<
      string,
      unknown
    >;

    expect(first.resourceId).toBe("it-user-1");
    expect(second.resourceId).toBe("it-user-1");
    expect((second.profile as Record<string, unknown>).displayName).toBe("Test User");
  });

  it("resumes onboarding, saves all four avatars and isolates private address data", async () => {
    const { db } = getAdmin();
    const uid = "it-avatar";
    const { functions } = await createClientForUser(uid, "+923001230007");
    const load = httpsCallable(functions, "bootstrapProfile");
    const update = httpsCallable(functions, "updateProfile");
    expect((await load({})).data).toMatchObject({ profile: { profileCompleted: false } });
    await expect(httpsCallable(functions, "prepareUpload")({
      requestId: randomUUID(), kind: "ORG_LICENSE", mimeType: "image/png", byteSize: 1200,
    })).rejects.toThrow(/complete your profile/i);
    await expect(update({ requestId: randomUUID(), avatarId: "unknown" })).rejects.toThrow();
    await expect(update({ requestId: randomUUID(), areaId: "f10" })).rejects.toThrow();
    await expect(update({ requestId: randomUUID(), cityId: "islamabad", areaId: "missing" })).rejects.toThrow();
    const address = "Private apartment 12";
    for (const avatarId of ["fox", "koala", "tiger", "panda"]) {
      await update({ requestId: randomUUID(), avatarId, address, displayName: "KhanaShare User",
        cityId: "islamabad", areaId: "f10", locale: "ur" });
      expect((await load({})).data).toMatchObject({
        profile: { profileCompleted: true, avatarId, address, locale: "ur" },
      });
    }
    expect((await db.collection("users").doc(uid).get()).get("address")).toBeUndefined();
    await update({ requestId: randomUUID(), address: "" });
    expect((await load({})).data).toMatchObject({ profile: { address: "" } });
    await httpsCallable(functions, "requestDeletion")({ requestId: randomUUID() });
    expect((await load({})).data).toMatchObject({ profile: { status: "DELETION_PENDING" } });
    await expect(update({ requestId: randomUUID(), avatarId: "fox" })).rejects.toThrow();
  }, 30000);

  it("AT-02 & AT-03: denies non-admin review and self-approval; approves org atomically", async () => {
    const { functions: userFn, firestore: userFs } = await createClientForUser(
      "it-applicant",
      "+923001230002",
    );
    const { functions: adminFn } = await createClientForUser(
      "it-admin",
      "+923001230099",
      true,
    );
    await httpsCallable(userFn, "bootstrapProfile")({ displayName: "Applicant", cityId: "islamabad", areaId: "f10" });
    await httpsCallable(adminFn, "bootstrapProfile")({ displayName: "Admin", cityId: "islamabad", areaId: "f10" });

    // Seed an evidence doc directly via admin SDK for integration test speed
    const { db } = getAdmin();
    await db.collection("evidence").doc("it-ev-1").set({
      ownerUid: "it-applicant",
      kind: "ORG_LICENSE",
      scanStatus: "VERIFIED",
      createdAt: Timestamp.now(),
    });

    const submit = httpsCallable(userFn, "submitApplication");
    const appRes = (
      await submit({
        requestId: randomUUID(),
        requestedOrgType: "RESTAURANT",
        submittedFields: {
          legalName: "It Restaurant Pvt Ltd",
          displayName: "It Restaurant",
          contactPerson: "Applicant",
          businessPhone: "03001230002",
          cityId: "islamabad",
          areaId: "f10",
          address: "Street 1, F-10",
          publicConsentAddress: true,
          openingHours: "10:00-22:00",
          description: "Integration test restaurant",
          agreedToRules: true,
        },
        evidenceIds: ["it-ev-1"],
      })
    ).data as { applicationId: string; version: number };

    // AT-02: ordinary consumer cannot call reviewApplication
    await expect(
      httpsCallable(userFn, "reviewApplication")({
        requestId: randomUUID(),
        applicationId: appRes.applicationId,
        decision: "APPROVE",
        reason: "Self approve attempt",
        expectedVersion: appRes.version,
      }),
    ).rejects.toThrow();

    // Admin approves application -> creates org + membership + publicOrganizations
    const approveRes = (
      await httpsCallable(adminFn, "reviewApplication")({
        requestId: randomUUID(),
        applicationId: appRes.applicationId,
        decision: "APPROVE",
        reason: "Verified in integration test",
        privateNotes: "Reviewer only",
        expectedVersion: appRes.version,
      })
    ).data as { status: string; approvedOrgId: string };

    const record = db.collection("applications").doc(appRes.applicationId);
    expect((await record.get()).get("privateNotes")).toBeUndefined();
    const notes = await record.collection("reviewNotes").get();
    expect(notes.size).toBe(1);
    await expect(getDoc(doc(userFs, notes.docs[0]!.ref.path))).rejects.toThrow();
    expect(approveRes.status).toBe("APPROVED");
    const orgSnap = await getDoc(doc(userFs, "organizations", approveRes.approvedOrgId));
    expect(orgSnap.exists()).toBe(true);
    expect(orgSnap.data()?.ownerUid).toBe("it-applicant");
  });
});
