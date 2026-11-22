/// SEC-03: parses the `openssl x509 -enddate -noout` output into a
/// DateTime — the format `notAfter=Oct 15 12:34:56 2030 GMT` is not
/// ISO-8601 so DateTime.parse cannot handle it.
library;

const _months = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

DateTime? parseX509NotAfter(String output) {
  final m = RegExp(
    r'notAfter=(\w{3})\s+(\d{1,2})\s+(\d{2}):(\d{2}):(\d{2})\s+(\d{4})\s+GMT',
  ).firstMatch(output);
  if (m == null) return null;
  final month = _months[m.group(1)!];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(m.group(6)!),
    month,
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
  );
}
