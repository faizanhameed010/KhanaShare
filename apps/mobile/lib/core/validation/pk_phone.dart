/// Client-side Pakistani mobile number normalization for UX (§03).
/// Server-side `normalizePkPhone` remains authoritative.
String? normalizePkMobile(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\s\-().]'), '');
  if (RegExp(r'^\+923\d{9}$').hasMatch(cleaned)) return cleaned;
  if (RegExp(r'^923\d{9}$').hasMatch(cleaned)) return '+$cleaned';
  if (RegExp(r'^03\d{9}$').hasMatch(cleaned)) {
    return '+92${cleaned.substring(1)}';
  }
  return null;
}

bool isValidPkMobile(String raw) => normalizePkMobile(raw) != null;
