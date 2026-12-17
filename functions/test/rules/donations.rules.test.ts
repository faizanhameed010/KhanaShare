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
    await setDoc(doc(db, "users/donor-1"), { status: "ACTIVE" });
    await setDoc(doc(db, "users/consumer-1"), { status: "ACTIVE" });
    await setDoc(doc(db, "events/ev-1"), { ownerUid: "donor-1", orgId: null, privateVenue: "House 1" });
    await setDoc(doc(db, "donations/don-1"), { donorUid: "donor-1", orgId: null, mode: "DIRECT" });
    await setDoc(doc(db, "publicDonations/don-1"), { donationId: "don-1", title: "Free Pulao" });
    await setDoc(doc(db, "claimGuards/don-1_consumer-1"), { active: true });
    await setDoc(doc(db, "directClaims/claim-1"), {
      donationId: "don-1",
      claimantUid: "consumer-1",
      coordinatorUid: null,
    });
  });
});

describe("Firestore security rules — Phase 4 donations (AT-12, AT-18)", () => {
  it("allows public reads on publicDonations, denies private events/donations to other consumers", async () => {
    const consumer = testEnv.authenticatedContext("consumer-1").firestore();
    const donor = testEnv.authenticatedContext("donor-1").firestore();

    await assertSucceeds(getDoc(doc(consumer, "publicDonations/don-1")));
    await assertFails(setDoc(doc(consumer, "publicDonations/don-1"), { availableQty: 99 }));

    await assertSucceeds(getDoc(doc(donor, "events/ev-1")));
    await assertFails(getDoc(doc(consumer, "events/ev-1")));

    await assertSucceeds(getDoc(doc(donor, "donations/don-1")));
    await assertFails(getDoc(doc(consumer, "donations/don-1")));
  });

  it("denies claimGuards to clients and scopes directClaims", async () => {
    const consumer = testEnv.authenticatedContext("consumer-1").firestore();
    const donor = testEnv.authenticatedContext("donor-1").firestore();

    await assertFails(getDoc(doc(consumer, "claimGuards/don-1_consumer-1")));
    await assertSucceeds(getDoc(doc(consumer, "directClaims/claim-1")));
    await assertFails(getDoc(doc(donor, "directClaims/claim-1")));
  });
});
