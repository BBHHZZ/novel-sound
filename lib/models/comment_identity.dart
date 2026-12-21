/// Book details may prefix a novel author's account with its namespace.
String _accountId(Object? value) {
  if (value is! String && value is! int) return '';
  final raw = value.toString().trim();
  final id = raw.startsWith('2_') ? raw.substring(2) : raw;
  return id == '0' || id == '-1' || id == 'null' ? '' : id;
}

String commentUserId(Map base, Map user) {
  final id = _accountId(base['user_id']);
  return id.isEmpty ? _accountId(user['user_id']) : id;
}

bool sameCommentAccount(String left, String right) {
  final id = _accountId(left);
  return id.isNotEmpty && id == _accountId(right);
}
