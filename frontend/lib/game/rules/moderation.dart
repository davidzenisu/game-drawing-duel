/// Blocking on the server you're on.
class Moderation {
  const Moderation({this.blocked = const {}});

  /// The ids of the players you blocked: what they write is hidden from you.
  final Set<String> blocked;
}
