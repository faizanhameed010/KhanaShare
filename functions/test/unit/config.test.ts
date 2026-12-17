import { describe, expect, it } from "vitest";
import firebaseConfig from "../../../firebase.json";

// Phase 0 guard: emulator ports stay aligned with the Flutter bootstrap
// (apps/mobile/lib/app/firebase_bootstrap.dart).
describe("emulator configuration", () => {
  it("uses the ports the mobile app connects to", () => {
    expect(firebaseConfig.emulators.auth.port).toBe(9099);
    expect(firebaseConfig.emulators.firestore.port).toBe(8080);
    expect(firebaseConfig.emulators.functions.port).toBe(5001);
    expect(firebaseConfig.emulators.storage.port).toBe(9199);
  });
});
