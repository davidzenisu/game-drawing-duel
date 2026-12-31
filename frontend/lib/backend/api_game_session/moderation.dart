part of '../api_game_session.dart';

/// Reporting what others made or wrote, blocking players, and deciding about
/// reports.
mixin _Moderating on _ApiSessionBase {
  /// Where the ids of the removed drawings whose copies were replaced are
  /// kept, for all servers.
  static const _removedKey = 'removed-drawings';

  @override
  Moderation get moderation => _moderation;

  /// [refreshModeration], quietly, on a server just entered: the game goes
  /// on without it.
  @override
  Future<void> _loadModerationQuietly() async {
    try {
      await refreshModeration();
    } catch (_) {
      // It's loaded again when it's needed.
    }
  }

  @override
  Future<void> refreshModeration() async {
    final server = this.server;
    final loaded = _read(
      'moderation',
      await _get('/servers/${server.code}/moderation'),
      api.ModerationResponse.fromJson,
      api.ModerationResponse.requiredKeys,
    );
    // Left, or on another one by now.
    if (_server?.code != server.code) return;
    _moderation = Moderation(
      blocked: {for (final position in loaded.blockedPositions) _seatId(position)},
      messages: [
        for (final message in loaded.messages)
          ReceivedMessage(
            id: message.id,
            by: _seat(server, message.byPosition),
            day: message.day,
            text: message.text,
          ),
      ],
      canReview: loaded.canReview,
      openReports: loaded.openReports,
    );
    notifyListeners();
    await _dropRemoved(server, loaded.removedDrawings.toSet());
  }

  /// Replaces the copies this device kept of drawings an admin [removed]
  /// since it was last on [server] by their placeholders, with everything
  /// kept that may still show their titles.
  Future<void> _dropRemoved(ServerSession server, Set<String> removed) async {
    _removedDrawings.addAll({...?_localCache.read(_removedKey)?.split(',')});
    final fresh = removed.difference(_removedDrawings);
    if (fresh.isEmpty) return;
    final placeholders = await Future.wait([for (final id in fresh) _downloadSketch(id)]);
    for (final (i, id) in fresh.indexed) {
      _sketches[id] = SketchJson.decode(placeholders[i]);
      await _keep(id, placeholders[i]);
    }
    _removedDrawings.addAll(fresh);
    _localCache
      ..clear()
      ..write(_removedKey, _removedDrawings.join(','));
    if (_server?.code != server.code) return;
    _localCache.write(_lastServerKey, server.code);
    switch (_phase) {
      case GamePhase.setup || GamePhase.daily:
        await refreshServer();
      default:
        notifyListeners();
    }
  }

  @override
  Future<void> setBlocked(Player player, {required bool blocked}) async {
    final path = '/servers/${server.code}/players/${_seatPosition(player)}/block';
    blocked ? await _put(path, const {}) : await _delete(path);
    await refreshModeration();
  }

  @override
  Future<void> report(ReportTarget target, {String reason = ''}) async {
    await _post('/servers/${server.code}/reports', {
      'kind': target.kind.name,
      'content_id': ?target.id,
      if (target.player case final player?) 'position': _seatPosition(player),
      'reason': reason.trim(),
    });
  }

  /// The path of the reports: those of the server you're on, for its admin,
  /// or of all servers.
  String _reportsPath(bool everywhere) =>
      everywhere ? '/manage/reports' : '/servers/${server.code}/reports';

  @override
  Future<List<ReportedContent>> reports({bool everywhere = false}) async => [
    for (final content in _readList(
      'report',
      await _get(_reportsPath(everywhere)),
      api.ReportedContent.fromJson,
      api.ReportedContent.requiredKeys,
    ))
      ReportedContent(
        id: content.id,
        serverCode: content.serverCode,
        kind: ReportKind.values.asNameMap()[content.kind],
        contentId: content.contentId,
        author: content.author,
        text: content.text,
        reports: content.reports,
        reasons: content.reasons,
        reportedAt: content.reportedAt,
        decision: content.decision,
      ),
  ];

  @override
  Future<void> decideReport(
    ReportedContent content, {
    required bool remove,
    bool everywhere = false,
  }) async {
    await _put('${_reportsPath(everywhere)}/${content.id}/decision', {'remove': remove});
    // Not from the copy that was looked at to decide.
    if (remove && content.kind == ReportKind.drawing) {
      final id = content.contentId;
      _sketches.remove(id);
      if (everywhere) {
        unawaited(
          _getRetrying(
            '/manage/characters/$id/sketch',
          ).then((json) => _keep(id, json), onError: (_) {}),
        );
      }
    }
    if (_server != null) await _loadModerationQuietly();
  }

  @override
  Future<Sketch> reportedSketch(ReportedContent content, {bool everywhere = false}) async =>
      // As it is now, not a copy kept from before.
      SketchJson.decode(
        await _getRetrying('${everywhere ? '/manage' : ''}/characters/${content.contentId}/sketch'),
      );
}
