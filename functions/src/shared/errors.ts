import { HttpsError } from "firebase-functions/v2/https";

export type ErrorReason =
  | "INVALID_INPUT"
  | "UNAUTHENTICATED"
  | "NOT_VERIFIED"
  | "FORBIDDEN"
  | "NOT_FOUND"
  | "CONFLICT"
  | "INVALID_STATE"
  | "PRICE_CHANGED"
  | "STOCK_UNAVAILABLE"
  | "EXPIRED"
  | "UNSAFE"
  | "TOO_MANY_ATTEMPTS"
  | "OFFLINE_RETRY";

export function fail(
  code:
    | "invalid-argument"
    | "unauthenticated"
    | "permission-denied"
    | "not-found"
    | "already-exists"
    | "failed-precondition"
    | "aborted"
    | "resource-exhausted",
  reason: ErrorReason,
  message: string,
): never {
  throw new HttpsError(code, message, { reason });
}
