import 'models.dart';

/// What can be reported to the admins.
enum ReportKind {
  drawing('drawing'),
  message('message'),
  suggestion('suggestion'),
  comment('comment'),
  player('player');

  const ReportKind(this.label);

  final String label;
}

/// Something another player made or wrote, to report: by its [id], a
/// player by themselves ([player]).
class ReportTarget {
  const ReportTarget(this.kind, String this.id) : player = null;

  const ReportTarget.player(Player this.player) : kind = ReportKind.player, id = null;

  final ReportKind kind;
  final String? id;
  final Player? player;
}

/// A message a player sent you with a hurry on [day], lately.
class ReceivedMessage {
  const ReceivedMessage({
    required this.id,
    required this.by,
    required this.day,
    required this.text,
  });

  final String id;
  final Player by;
  final int day;
  final String text;
}

/// Reporting and blocking on the server you're on.
class Moderation {
  const Moderation({
    this.blocked = const {},
    this.messages = const [],
    this.canReview = false,
    this.openReports = 0,
  });

  /// The ids of the players you blocked: what they write is hidden from you.
  final Set<String> blocked;

  /// The messages you got lately, newest first.
  final List<ReceivedMessage> messages;

  /// Whether you decide about the server's reports, as its admin, and how
  /// many wait for you.
  final bool canReview;
  final int openReports;
}

/// Something players reported, with all its reports, for the admins.
class ReportedContent {
  const ReportedContent({
    required this.id,
    required this.serverCode,
    required this.kind,
    required this.contentId,
    required this.author,
    required this.text,
    required this.reports,
    required this.reasons,
    required this.reportedAt,
    this.decision,
  });

  final String id;
  final String serverCode;

  /// Null for a kind this version doesn't know.
  final ReportKind? kind;

  /// The character's id, for its drawing.
  final String contentId;

  /// Who made or wrote it.
  final String author;

  /// What it said when it was reported: a drawing's title, a player's name.
  final String text;

  /// How many players reported it, and what they said.
  final int reports;
  final List<String> reasons;
  final DateTime reportedAt;

  /// "removed" or "kept", once decided.
  final String? decision;

  bool get removed => decision == 'removed';
}
