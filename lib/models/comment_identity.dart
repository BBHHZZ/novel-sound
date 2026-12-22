/// Book details may prefix a novel author's account with its namespace.
String commentAccountId(Object? value) {
  if (value is! String && value is! int) return '';
  final raw = value.toString().trim();
  final id = raw.startsWith('2_') ? raw.substring(2) : raw;
  return id == '0' || id == '-1' || id == 'null' ? '' : id;
}

String commentUserId(Map base, Map user) {
  final id = commentAccountId(base['user_id']);
  return id.isEmpty ? commentAccountId(user['user_id']) : id;
}

bool sameCommentAccount(String left, String right) {
  final id = commentAccountId(left);
  return id.isNotEmpty && id == commentAccountId(right);
}
