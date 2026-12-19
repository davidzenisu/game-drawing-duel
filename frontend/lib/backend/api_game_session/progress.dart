part of '../api_game_session.dart';

/// Progress and achievements: player stats, a player's week and progress,
/// achievements and challenger stars.
mixin _Progress on _ApiSessionBase {
  @override
  List<Achievement> get achievements => _achievements;

  @override
  void _setAchievements(ServerSession server, Object? json) {
    _achievements = [
      for (final achievement in _readList(
        'achievement',
        json,
        api.AchievementResponse.fromJson,
        api.AchievementResponse.requiredKeys,
      ))
        Achievement(
          key: achievement.key,
          kind: AchievementKind.values.byName(achievement.kind),
          goal: achievement.goal,
          progress: achievement.progress,
          stars: achievement.stars,
          collected: achievement.collected,
          player: switch (achievement.playerPosition) {
            final position? => _seat(server, position),
            null => null,
          },
          rarity: switch (achievement.rarity) {
            final rarity? => _rarity(rarity),
            null => null,
          },
        ),
    ];
  }

  /// Summoning and fighting move achievements on.
  @override
  Future<void> _reloadAchievements(ServerSession server) async =>
      _setAchievements(server, await _get('/servers/${server.code}/achievements'));

  @override
  Future<void> collectAchievement(Achievement achievement) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/achievements/${achievement.key}/collect');
    _setAchievements(server, _items(json));
    _setGacha(await _gachaOf(json));
    notifyListeners();
  }

  @override
  List<ChallengerRecord> get challengers => _challengers;

  @override
  Future<void> _setChallengers(ServerSession server, Object? json) async {
    _challengers = [
      for (final record in _readList(
        'challenger',
        json,
        api.ChallengerResponse.fromJson,
        api.ChallengerResponse.requiredKeys,
      ))
        ChallengerRecord(
          card: await _card(server, record.character),
          fights: record.fights,
          wins: record.wins,
          starsToCollect: record.starsToCollect,
          starsCollected: record.starsCollected,
        ),
    ];
  }

  @override
  Future<void> collectChallengerStars(ChallengerRecord challenger) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/challengers/${challenger.card.id}/stars');
    final (_, gacha) = await (_setChallengers(server, _items(json)), _gachaOf(json)).wait;
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  Future<PlayerStats?> playerStats(
    StatPeriod period, {
    bool refresh = false,
    bool reveal = false,
  }) async {
    final server = this.server;
    if (server.isSpeed) return null;
    return _ranking(
      _playerStatsKey(period, server),
      '/servers/${server.code}/player-stats?period=${period.key}',
      refresh: refresh,
      reveal: reveal,
      stillCurrent: switch (period) {
        // This week's for the day it was asked on.
        StatPeriod.week => (_, askedOn) => askedOn == day,
        // Last week's until the next week is over, like the week ranking.
        StatPeriod.lastWeek => (json, _) => _untilNextWeekIsOver(json),
      },
      read: (json) => json == null ? null : _playerStatsOf(server, period, json),
    );
  }

  PlayerStats _playerStatsOf(ServerSession server, StatPeriod period, Object json) {
    final stats = _read(
      'player stats',
      json,
      api.PlayerStatsResponse.fromJson,
      api.PlayerStatsResponse.requiredKeys,
    );
    return PlayerStats(
      period: period,
      fromDay: stats.fromDay,
      toDay: stats.toDay,
      trophyStars: stats.trophyStars,
      stats: [
        for (final stat in stats.stats)
          // A stat this version doesn't know yet is left out.
          if (PlayerStatKind.byKey(stat.key) case final kind?)
            PlayerStat(
              kind: kind,
              secret: stat.secret,
              players: [
                for (final placed in stat.players)
                  PlacedPlayer(
                    player: _seat(server, placed.playerPosition),
                    value: placed.value,
                    place: placed.place,
                    trophies: placed.trophies,
                  ),
              ],
            ),
      ],
      portrayed: [
        for (final entry in stats.portrayed)
          (_seat(server, entry.playerPosition), entry.challengers),
      ],
      boostBalance: _boostBalanceOf(stats.boostBalance),
      boostNextWeek: stats.boostNextWeek,
    );
  }

  @override
  Future<PlayerWeekDetails?> playerWeek(Player player, {bool refresh = false}) async {
    final server = this.server;
    if (server.isSpeed) return null;
    final position = _seatPosition(player);
    return _kept(
      // v2: with all of their fights, won or lost (0.74.0); the ones kept
      // before, their wins alone, are asked again.
      'player-week:v2:$position:${server.code}',
      '/servers/${server.code}/player-stats/last-week/$position',
      refresh: refresh,
      // Until the next week is over, like last week's stats.
      stillCurrent: (json, _) => _untilNextWeekIsOver(json),
      read: (json) async => json == null ? null : await _playerWeekOf(server, player, json),
    );
  }

  Future<PlayerWeekDetails> _playerWeekOf(ServerSession server, Player player, Object json) async {
    final week = _read(
      'player week',
      json,
      api.PlayerWeekResponse.fromJson,
      api.PlayerWeekResponse.requiredKeys,
    );
    return PlayerWeekDetails(
      player: player,
      fromDay: week.fromDay,
      toDay: week.toDay,
      fights: [for (final fight in week.fights) await _parseFight(server, fight)],
      hurries: [
        for (final hurry in week.hurries)
          ReceivedHurry(
            day: hurry.day,
            date: _date(hurry.date),
            sender: _seat(server, hurry.senderPosition),
          ),
      ],
    );
  }

  @override
  Future<Map<Rarity, Progress>> playerProgress(Player player) async {
    final progress = _read(
      'progress',
      await _get('/servers/${server.code}/seats/${_seatPosition(player)}/progress'),
      api.ProgressResponse.fromJson,
      api.ProgressResponse.requiredKeys,
    );
    final result = {for (final rarity in Rarity.values) rarity: Progress.empty};
    for (final entry in progress.rarities) {
      result[_rarity(entry.rarity.toJson())] = Progress(
        inPool: entry.inPool,
        collected: entry.collected,
        owned: entry.owned,
        maxed: entry.maxed,
        unlockedSteps: entry.unlockedSteps,
        steps: entry.steps,
        duplicatesToMax: entry.duplicatesToMax,
        spareDuplicates: entry.spareDuplicates,
      );
    }
    return result;
  }
}

String _playerStatsKey(StatPeriod period, ServerSession server) =>
    'player-stats:${period.key}:${server.code}';
