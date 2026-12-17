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
    await setDoc(doc(db, "users/merchant-a"), { status: "ACTIVE" });
    await setDoc(doc(db, "users/consumer-b"), { status: "ACTIVE" });
    await setDoc(doc(db, "memberships/org-a_merchant-a"), {
      orgId: "org-a",
      uid: "merchant-a",
      active: true,
    });
    await setDoc(doc(db, "listings/list-1"), { orgId: "org-a", title: "Private Listing" });
    await setDoc(doc(db, "publicListings/list-1"), { listingId: "list-1", title: "Public Listing" });
  });
});

describe("Firestore security rules — Phase 2 catalog (AT-18)", () => {
  it("allows public reads on publicListings, denies client writes", async () => {
    const guest = testEnv.unauthenticatedContext().firestore();
    await assertSucceeds(getDoc(doc(guest, "publicListings/list-1")));
    await assertFails(setDoc(doc(guest, "publicListings/list-1"), { title: "Hacked" }));
  });

  it("restricts raw listings to org members and denies client writes", async () => {
    const merchant = testEnv.authenticatedContext("merchant-a").firestore();
    const other = testEnv.authenticatedContext("consumer-b").firestore();

    await assertSucceeds(getDoc(doc(merchant, "listings/list-1")));
    await assertFails(getDoc(doc(other, "listings/list-1")));
    await assertFails(setDoc(doc(merchant, "listings/list-1"), { availableQty: 999 }));
  });
});
