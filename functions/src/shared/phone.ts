import { fail } from "./errors";

/**
 * Normalizes Pakistani mobile numbers to E.164 (`+923XXXXXXXXX`).
 * Rejects malformed, landline, or non-PK inputs for the Pakistani MVP (§03).
 */
export function normalizePkPhone(raw: string): string {
  const cleaned = raw.replace(/[\s\-().]/g, "");
  if (/^\+923\d{9}$/.test(cleaned)) {
    return cleaned;
  }
  if (/^923\d{9}$/.test(cleaned)) {
    return `+${cleaned}`;
  }
  if (/^03\d{9}$/.test(cleaned)) {
    return `+92${cleaned.slice(1)}`;
  }
  fail(
    "invalid-argument",
    "INVALID_INPUT",
    "Enter a valid Pakistani mobile number (03XXXXXXXXX or +923XXXXXXXXX).",
  );
}

export function maskPhone(e164: string): string {
  if (e164.length < 7) return "***";
  return `${e164.slice(0, 5)}****${e164.slice(-2)}`;
}
