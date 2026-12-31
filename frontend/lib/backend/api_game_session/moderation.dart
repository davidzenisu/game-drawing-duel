part of '../api_game_session.dart';

/// Blocking players.
mixin _Moderating on _ApiSessionBase {
  @override
  Moderation get moderation => _moderation;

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
    );
    notifyListeners();
  }

  @override
  Future<void> setBlocked(Player player, {required bool blocked}) async {
    final path = '/servers/${server.code}/players/${_seatPosition(player)}/block';
    blocked ? await _put(path, const {}) : await _delete(path);
    await refreshModeration();
  }
}
