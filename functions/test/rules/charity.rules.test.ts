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
    await setDoc(doc(db, "users/charity-user"), { status: "ACTIVE" });
    await setDoc(doc(db, "users/other-user"), { status: "ACTIVE" });
    await setDoc(doc(db, "memberships/charity-a_charity-user"), {
      orgId: "charity-a",
      uid: "charity-user",
      active: true,
    });
    await setDoc(doc(db, "charityOffers/charity-a/items/don-1"), { donationId: "don-1" });
    await setDoc(doc(db, "allocations/alloc-1"), {
      donationId: "don-1",
      charityOrgId: "charity-a",
      donorUid: "donor-1",
    });
  });
});

describe("Firestore security rules — Phase 5 charity (AT-14, AT-18)", () => {
  it("scopes charityOffers and allocations to participating org/donor only", async () => {
    const charity = testEnv.authenticatedContext("charity-user").firestore();
    const other = testEnv.authenticatedContext("other-user").firestore();

    await assertSucceeds(getDoc(doc(charity, "charityOffers/charity-a/items/don-1")));
    await assertFails(getDoc(doc(other, "charityOffers/charity-a/items/don-1")));

    await assertSucceeds(getDoc(doc(charity, "allocations/alloc-1")));
    await assertFails(getDoc(doc(other, "allocations/alloc-1")));
    await assertFails(setDoc(doc(charity, "allocations/alloc-1"), { distributedQty: 999 }));
  });
});
