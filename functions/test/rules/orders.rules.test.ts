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
    await setDoc(doc(db, "users/buyer-1"), { status: "ACTIVE" });
    await setDoc(doc(db, "users/seller-1"), { status: "ACTIVE" });
    await setDoc(doc(db, "users/stranger-1"), { status: "ACTIVE" });
    await setDoc(doc(db, "memberships/org-1_seller-1"), {
      orgId: "org-1",
      uid: "seller-1",
      active: true,
    });
    await setDoc(doc(db, "orders/ord-1"), {
      buyerUid: "buyer-1",
      orgId: "org-1",
      status: "RESERVED",
    });
    await setDoc(doc(db, "pickupSecrets/ORDER_ord-1"), { verifierHash: "secret" });
    await setDoc(doc(db, "notifications/buyer-1/items/n-1"), { type: "ORDER_CONFIRMED" });
  });
});

describe("Firestore security rules — Phase 3 orders & secrets (AT-18)", () => {
  it("allows buyer and org member to read order, denies stranger and all writes", async () => {
    const buyer = testEnv.authenticatedContext("buyer-1").firestore();
    const seller = testEnv.authenticatedContext("seller-1").firestore();
    const stranger = testEnv.authenticatedContext("stranger-1").firestore();

    await assertSucceeds(getDoc(doc(buyer, "orders/ord-1")));
    await assertSucceeds(getDoc(doc(seller, "orders/ord-1")));
    await assertFails(getDoc(doc(stranger, "orders/ord-1")));

    await assertFails(setDoc(doc(buyer, "orders/ord-1"), { status: "COLLECTED" }));
    await assertFails(setDoc(doc(seller, "orders/ord-1"), { totalPaisa: 1 }));
  });

  it("denies all client access to pickupSecrets and scopes notifications to owner", async () => {
    const buyer = testEnv.authenticatedContext("buyer-1").firestore();
    const stranger = testEnv.authenticatedContext("stranger-1").firestore();

    await assertFails(getDoc(doc(buyer, "pickupSecrets/ORDER_ord-1")));
    await assertFails(setDoc(doc(buyer, "pickupSecrets/ORDER_ord-1"), { verifierHash: "x" }));

    await assertSucceeds(getDoc(doc(buyer, "notifications/buyer-1/items/n-1")));
    await assertFails(getDoc(doc(stranger, "notifications/buyer-1/items/n-1")));
    await assertFails(setDoc(doc(buyer, "notifications/buyer-1/items/n-2"), { type: "FAKE" }));
  });
});
