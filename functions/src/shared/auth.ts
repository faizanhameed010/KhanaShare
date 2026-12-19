import { getFirestore } from "firebase-admin/firestore";
import type { CallableRequest } from "firebase-functions/v2/https";
import { fail } from "./errors";
import type { AdminCapability } from "./types";

export interface AuthContext {
  uid: string;
  token: Record<string, unknown>;
}

/**
 * Validates that the caller is authenticated.
 * In production (non-emulator), App Check should also be enforced on the function options.
 */
export function requireAuth(request: CallableRequest): AuthContext {
  if (!request.auth || !request.auth.uid) {
    fail("unauthenticated", "UNAUTHENTICATED", "Sign in required.");
  }
  return {
    uid: request.auth.uid,
    token: request.auth.token as Record<string, unknown>,
  };
}

/**
 * Reads `users/{uid}` in the current transaction and ensures the account is ACTIVE.
 */
export async function requireActiveUser(
  tx: FirebaseFirestore.Transaction,
  uid: string,
  options: { allowIncomplete?: boolean } = {},
): Promise<FirebaseFirestore.DocumentData> {
  const userSnap = await tx.get(getFirestore().collection("users").doc(uid));
  if (!userSnap.exists) {
    fail("failed-precondition", "NOT_VERIFIED", "User profile has not been bootstrapped.");
  }
  const data = userSnap.data()!;
  if (data.status !== "ACTIVE") {
    fail("permission-denied", "FORBIDDEN", "Account is suspended or pending deletion.");
  }
  if (data.profileCompleted === false && !options.allowIncomplete) {
    fail("failed-precondition", "NOT_VERIFIED", "Complete your profile before continuing.");
  }
  return data;
}

/**
 * Enforces BOTH a trusted Auth custom claim (`admin === true`) AND an active
 * `adminAccess/{uid}` record with the required capability (§02, §11, §17).
 */
export async function requireAdmin(
  tx: FirebaseFirestore.Transaction,
  auth: AuthContext,
  requiredCapability?: AdminCapability,
): Promise<string[]> {
  if (auth.token.admin !== true) {
    fail("permission-denied", "FORBIDDEN", "Administrator claim required.");
  }
  const accessSnap = await tx.get(getFirestore().collection("adminAccess").doc(auth.uid));
  if (!accessSnap.exists) {
    fail("permission-denied", "FORBIDDEN", "Administrator access record not found.");
  }
  const access = accessSnap.data()!;
  if (access.active !== true) {
    fail("permission-denied", "FORBIDDEN", "Administrator access is inactive.");
  }
  const capabilities = Array.isArray(access.capabilities)
    ? (access.capabilities as string[])
    : [];
  if (
    requiredCapability &&
    !capabilities.includes(requiredCapability) &&
    !capabilities.includes("SUPER_ADMIN")
  ) {
    fail(
      "permission-denied",
      "FORBIDDEN",
      `Requires ${requiredCapability} capability.`,
    );
  }
  return capabilities;
}

export function isEmulator(): boolean {
  return process.env.FUNCTIONS_EMULATOR === "true";
}

export function shouldEnforceAppCheck(): boolean {
  return !isEmulator() && process.env.ENFORCE_APP_CHECK === "true";
}
