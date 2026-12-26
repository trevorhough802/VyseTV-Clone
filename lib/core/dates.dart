const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Jul 16, 2010".
String formatDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// A date as metadata servers send it ("2010-07-16", or a full timestamp)
/// for people to read. Anything that isn't a full date (just a year, say)
/// is returned as it came.
String formatDateText(String raw) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
  if (m == null) return raw;
  // Only the calendar day matters, so no time zone shifts it.
  final d = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return formatDate(d);
}
