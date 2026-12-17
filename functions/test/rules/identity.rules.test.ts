import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { doc, getDoc, setDoc } from "firebase/firestore";
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";

let testEnv: RulesTestEnvironment;

beforeAll(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "demo-khanashare",
    firestore: {
      rules: readFileSync(resolve(__dirname, "../../../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
});

afterAll(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, "cities/islamabad/areas/f10"), {
      nameEn: "F-10",
      enabled: true,
    });
    await setDoc(doc(db, "users/user-a"), { status: "ACTIVE", displayName: "A" });
    await setDoc(doc(db, "users/user-b"), { status: "ACTIVE", displayName: "B" });
    await setDoc(doc(db, "users/suspended-u"), { status: "SUSPENDED", displayName: "S" });
    await setDoc(doc(db, "users/admin-u"), { status: "ACTIVE", displayName: "Admin" });
    await setDoc(doc(db, "adminAccess/admin-u"), {
      active: true,
      capabilities: ["REVIEWER"],
    });
    await setDoc(doc(db, "privateUsers/user-a"), { verifiedPhoneE164: "+923001110001" });
    await setDoc(doc(db, "organizations/org-1"), { displayName: "Org 1", ownerUid: "user-a" });
    await setDoc(doc(db, "memberships/org-1_user-a"), { orgId: "org-1", uid: "user-a", active: true });
    await setDoc(doc(db, "applications/app-1"), { applicantUid: "user-a", status: "SUBMITTED" });
    await setDoc(doc(db, "auditLogs/log-1"), { action: "TEST" });
  });
});

describe("Firestore security rules — Phase 1 (AT-02, AT-18)", () => {
  it("allows public reads on cities, denies all client writes", async () => {
    const guest = testEnv.unauthenticatedContext().firestore();
    await assertSucceeds(getDoc(doc(guest, "cities/islamabad/areas/f10")));
    await assertFails(setDoc(doc(guest, "cities/islamabad/areas/f10"), { enabled: false }));
  });

  it("denies direct client writes to users, adminAccess, auditLogs, applications", async () => {
    const userA = testEnv.authenticatedContext("user-a").firestore();
    await assertFails(setDoc(doc(userA, "users/user-a"), { status: "ACTIVE", role: "ADMIN" }));
    await assertFails(setDoc(doc(userA, "adminAccess/user-a"), { active: true }));
    await assertFails(setDoc(doc(userA, "auditLogs/fake"), { action: "FORGED" }));
    await assertFails(setDoc(doc(userA, "applications/app-2"), { applicantUid: "user-a" }));
  });

  it("enforces owner/member/admin isolation on private collections", async () => {
    const userA = testEnv.authenticatedContext("user-a").firestore();
    const userB = testEnv.authenticatedContext("user-b").firestore();
    const admin = testEnv.authenticatedContext("admin-u", { admin: true }).firestore();

    await assertSucceeds(getDoc(doc(userA, "privateUsers/user-a")));
    await assertFails(getDoc(doc(userB, "privateUsers/user-a")));

    await assertSucceeds(getDoc(doc(userA, "organizations/org-1")));
    await assertFails(getDoc(doc(userB, "organizations/org-1")));

    await assertSucceeds(getDoc(doc(userA, "applications/app-1")));
    await assertFails(getDoc(doc(userB, "applications/app-1")));

    await assertFails(getDoc(doc(userA, "auditLogs/log-1")));
    await assertSucceeds(getDoc(doc(admin, "auditLogs/log-1")));
  });

  it("blocks suspended users from reading private resources", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "privateUsers/suspended-u"), {
        verifiedPhoneE164: "+923001110099",
      });
    });
    const suspended = testEnv.authenticatedContext("suspended-u").firestore();
    await assertFails(getDoc(doc(suspended, "privateUsers/suspended-u")));
  });
});
