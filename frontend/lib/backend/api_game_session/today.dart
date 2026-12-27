part of '../api_game_session.dart';

/// Today: the daily loop, fights, one more fight, boosts, hurries and the
/// Addict streak.
mixin _Today on _ApiSessionBase {
  @override
  AddictStreak? get addictStreak => switch (_addictStreak) {
    (final code, final streak)
        when switch (phase) {
          GamePhase.lobby || GamePhase.setup || GamePhase.daily => code == server.code,
          _ => false,
        } =>
      streak,
    _ => null,
  };

  @override
  Future<void> refreshAddictStreak() async {
    final server = this.server;
    if (server.isSpeed) return;
    final streak = _read(
      'streak response',
      await _get('/servers/${server.code}/player-stats/streak'),
      api.StreakResponse.fromJson,
      api.StreakResponse.requiredKeys,
    );
    _addictStreak = (
      server.code,
      AddictStreak(
        current: streak.current,
        longest: streak.longest,
        startsOverOn: _date(streak.startsOverOn),
      ),
    );
    notifyListeners();
  }

  @override
  bool get promptsToday => _promptsToday;

  @override
  DateTime? get dayEndsAt => _dayEndsAt;

  @override
  bool get sessionOver => _sessionOver;

  @override
  DailyTheme get promptTheme => _promptTheme;

  @override
  String? get promptHint => _promptHint;

  @override
  Set<Player> get leastPicked => _leastPicked;

  /// A fight from the API, decided with the challenger's boost stars.
  @override
  Future<FightSetup> _parseFight(ServerSession server, api.FightResponse fight) async => FightSetup(
    id: fight.id,
    owner: _seat(server, fight.ownerPosition),
    challenger: await _card(server, fight.challenger),
    fighters: [
      for (final fighter in fight.fighters)
        FighterEntry(
          card: await _card(server, fighter.character),
          effects: _effects(fighter.upgrades),
          element: _element(fighter.element),
          extraStars: fighter.extraStars,
        ),
    ],
    day: fight.day,
    boostStars: fight.outcome.boostStars,
    challengerExtraStars: fight.outcome.challengerExtraStars,
    byChance: fight.byChance,
    surrendered: fight.surrendered,
    oneMore: fight.oneMore,
    held: fight.held,
    forfeited: fight.forfeited,
    storedVictoryStars: fight.outcome.victoryStars,
  );

  @override
  Future<void> _setToday(ServerSession server, Object? json, {Sketch? known}) async {
    _todayJson = null;
    await _applyToday(server, json, known: known);
    _todayJson = _todayKey(json);
  }

  Future<void> _applyToday(ServerSession server, Object? json, {Sketch? known}) async {
    final today = _read(
      'day response',
      json,
      api.TodayResponse.fromJson,
      api.TodayResponse.requiredKeys,
    );
    final day = _day = today.day;
    _dayTheme = _theme(today.theme);
    _dayEndsAt = today.endsAt;
    _sessionOver = server.isSpeed && day > SpeedMode.days.length;
    final you = server.players.firstWhere((p) => p.isYou);
    final prompt = today.prompt;
    _promptsToday = prompt != null;
    _yourPrompt = null;
    _promptHint = null;
    _leastPicked = {
      if (prompt != null)
        for (final position in prompt.leastPicked) _seat(server, position),
    };
    if (prompt != null) {
      _promptTheme = _theme(prompt.theme);
      _promptHint = prompt.hint;
      _yourPrompt = switch ((prompt.title, prompt.subjectPosition)) {
        (final title?, final subject?) => ChallengerPrompt(
          id: 'prompt-$day-${you.id}',
          author: you,
          subject: _seat(server, subject),
          theme: _promptTheme,
          title: title,
          day: day,
          hint: prompt.hint,
        ),
        _ => null,
      };
    }
    _promptToDraw = null;
    _yourChallenger = null;
    _challengerRetries = 0;
    _challengerRetryStars = null;
    if (today.toDraw case final toDraw?) {
      _promptToDraw = ChallengerPrompt(
        id: 'prompt-${day - 1}-${_seatId(toDraw.authorPosition)}',
        author: _seat(server, toDraw.authorPosition),
        subject: _seat(server, toDraw.subjectPosition),
        theme: _theme(toDraw.theme),
        title: toDraw.title,
        day: day - 1,
        hint: toDraw.hint,
        premade: toDraw.premade,
      );
      _challengerRetries = toDraw.retries;
      _challengerRetryStars = toDraw.retryStars;
      if (toDraw.challenger case final challenger?) {
        _yourChallenger = await _loadCharacter(server, challenger, known: known);
      }
    }
    _dayEnded = {for (final position in today.dayEnded) _seat(server, position).id};
    _fightChallenger = null;
    _yourFight = null;
    _oneMoreFights = const [];
    _oneMoreChallenger = null;
    _oneMoreAccepted = false;
    if (today.fight case final fight?) {
      _fightChallenger = await _card(server, fight.challenger);
      _yourFight = switch (fight.yours) {
        final yours? => await _parseFight(server, yours),
        null => null,
      };
      _oneMoreFights = [for (final f in fight.oneMoreFights) await _parseFight(server, f)];
      if (fight.oneMore case final offered?) _oneMoreChallenger = await _card(server, offered);
      _oneMoreAccepted = fight.oneMoreAccepted;
    }
    // Sent every day, with a fight or not.
    _restDays = {...today.restDays};
    _boostForfeited = today.boostForfeited;
    final boost = today.boost;
    _boostBalance = _boostBalanceOf(boost?.balance);
    _boostNextWeek = boost?.nextWeek ?? false;
    _boostTargets = [
      for (final target in boost?.targets ?? const <api.BoostTarget>[])
        BoostTarget(challenger: await _card(server, target.challenger), stars: target.stars),
    ];
    _hurrySentTo = switch (today.hurrySentTo) {
      final position? => _seat(server, position),
      null => null,
    };
    _hurryMessage = today.hurryMessage;
    _incomingHurries = [
      for (final hurry in today.incomingHurries)
        HurryPlan(
          by: _seat(server, hurry.byPosition).name,
          left: Duration(
            microseconds: (hurry.leftSeconds * Duration.microsecondsPerSecond).round(),
          ),
          message: hurry.message,
        ),
    ];
    _weeklyHeroes = [
      for (final hero in today.weeklyHeroes)
        WeeklyHero(
          card: await _card(server, hero.character),
          day: hero.day,
          stars: hero.stars,
          place: hero.place,
        ),
    ];
    _arena = _arenaStatusOf(today.arena);
    _unseenRecaps = [...today.unseenRecaps];
    _arenaWinners = [
      for (final winner in today.arenaHeroes)
        ArenaWinner(
          card: await _card(server, winner.character),
          week: winner.week,
          place: winner.place,
        ),
    ];
  }

  @override
  int get day => _day;

  @override
  DailyTheme get theme => _dayTheme;

  @override
  ChallengerPrompt? get yourPrompt => _yourPrompt;

  @override
  ChallengerPrompt? get promptToDraw => _promptToDraw;

  @override
  CharacterCard? get yourChallenger => _yourChallenger;

  @override
  int get challengerRetries => _challengerRetries;

  @override
  int? get challengerRetryStars => _challengerRetryStars;

  @override
  CharacterCard? get fightChallenger => _fightChallenger;

  @override
  FightSetup? get yourFight => _yourFight;

  @override
  List<FightSetup> get oneMoreFights => _oneMoreFights;

  @override
  CharacterCard? get oneMoreChallenger => _oneMoreChallenger;

  @override
  bool get oneMoreAccepted => _oneMoreAccepted;

  @override
  Map<String, int> get restDays => _restDays;

  @override
  List<BoostTarget> get boostTargets => _boostTargets;

  @override
  bool get boostForfeited => _boostForfeited;

  @override
  BoostBalance? get boostBalance => _boostBalance;

  @override
  bool get boostNextWeek => _boostNextWeek;

  @override
  List<HurryPlan> get incomingHurries => _incomingHurries;

  @override
  Player? get hurrySentTo => _hurrySentTo;

  @override
  String? get hurryMessage => _hurryMessage;

  /// Sends a step of the daily loop with the day it was made for ([day],
  /// today unless given), so the API never counts it for another one. If
  /// that day is over, moves on to the new day and throws [DayOver].
  Future<Object?> _sendFor(
    String step,
    Future<Object?> Function(String path) send, {
    int? day,
  }) async {
    try {
      return await send('/servers/${server.code}/today/$step?day=${day ?? _day}');
    } on ApiException catch (error) {
      if (error.statusCode != 412) rethrow;
      await _refreshDayQuietly();
      throw DayOver(error.message);
    }
  }

  /// [refreshDay], when something else already worked or failed: it tries
  /// again the next time the day refreshes.
  Future<void> _refreshDayQuietly() async {
    try {
      await refreshDay();
    } catch (_) {
      // Shows the old day a little longer.
    }
  }

  @override
  Future<void> submitPrompt(String title, Player subject) async {
    final json = await _sendFor(
      'prompt',
      (path) => _post(path, {'title': title.trim(), 'subject_position': _seatPosition(subject)}),
    );
    // The title earns stars: show them now, not with the next reward.
    final (_, gacha) = await (_setToday(server, json), _gachaOf(json)).wait;
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  /// The challenger joins the pool and earns a pull. Today's hurries count
  /// in your Hurry Crew now: this week's player stats are asked anew.
  Future<void> submitChallenger(Sketch sketch, {int? day}) async {
    final shown = _day;
    final json = await _sendFor(
      'challenger',
      (path) => _put(path, {'sketch': SketchJson.encode(sketch)}),
      day: day,
    );
    _localCache.remove(_playerStatsKey(StatPeriod.week, server));
    // Together rather than one after another.
    final (_, challengers, gacha) = await (
      _setToday(server, json, known: sketch),
      _get('/servers/${server.code}/challengers'),
      _gachaOf(json),
    ).wait;
    await _setChallengers(server, challengers);
    _setGacha(gacha);
    notifyListeners();
    // Sent just after midnight: the answer is the new day's, load the rest.
    if (_day != shown) await _refreshDayQuietly();
  }

  @override
  Future<void> retryChallenger({int? day}) async {
    final json = await _sendFor('challenger/retry', _post, day: day);
    final (_, gacha) = await (_setToday(server, json), _gachaOf(json)).wait;
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  Future<void> submitFighters(List<OwnedCard> fighters) async {
    final json = await _sendFor(
      'fighters',
      (path) => _put(path, {
        'character_ids': [for (final owned in fighters) owned.card.id],
      }),
    );
    // Together rather than one after another. A win earns a pull and stars.
    final (_, challengers, achievements, gacha) = await (
      _setToday(server, json),
      _get('/servers/${server.code}/challengers'),
      _get('/servers/${server.code}/achievements'),
      _gachaOf(json),
    ).wait;
    await _setChallengers(server, challengers);
    _setAchievements(server, achievements);
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  Future<void> fightOneMore(List<OwnedCard> fighters) async {
    final json = await _sendFor(
      'one-more',
      (path) => _put(path, {
        'character_ids': [for (final owned in fighters) owned.card.id],
      }),
    );
    final (_, challengers, achievements, gacha) = await (
      _setToday(server, json),
      _get('/servers/${server.code}/challengers'),
      _get('/servers/${server.code}/achievements'),
      _gachaOf(json),
    ).wait;
    await _setChallengers(server, challengers);
    _setAchievements(server, achievements);
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  Future<void> acceptOneMore() async {
    final json = await _post('/servers/${server.code}/today/one-more/accept');
    await _setToday(server, json);
    notifyListeners();
  }

  @override
  Future<void> abandonOneMore() async {
    if (!oneMoreAccepted) return;
    await _abandonOneMore(server);
    notifyListeners();
  }

  @override
  Future<void> _abandonOneMore(ServerSession server) async =>
      _setToday(server, await _post('/servers/${server.code}/today/one-more/abandon'));

  @override
  Future<void> declineOneMore() async {
    if (!rewardsHeld) return;
    await _declineOneMore(server);
    notifyListeners();
  }

  @override
  Future<void> _declineOneMore(ServerSession server) async {
    final json = await _post('/servers/${server.code}/today/one-more/decline');
    final (_, achievements, gacha) = await (
      _setToday(server, json),
      _get('/servers/${server.code}/achievements'),
      _gachaOf(json),
    ).wait;
    _setAchievements(server, achievements);
    _setGacha(gacha);
  }

  @override
  Future<void> surrender() async {
    final json = await _sendFor('surrender', _post);
    // The challenger's artist gets its stars; an unwinnable one earns a pull.
    final (_, challengers, achievements, gacha) = await (
      _setToday(server, json),
      _get('/servers/${server.code}/challengers'),
      _get('/servers/${server.code}/achievements'),
      _gachaOf(json),
    ).wait;
    await _setChallengers(server, challengers);
    _setAchievements(server, achievements);
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  Future<void> setBoosts(Map<String, int> stars) async {
    final json = await _sendFor(
      'boosts',
      (path) => _put(path, {
        'boosts': [
          for (final MapEntry(key: id, value: n) in stars.entries)
            {'challenger_id': id, 'stars': n},
        ],
      }),
    );
    final (_, challengers) = await (
      _setToday(server, json),
      _get('/servers/${server.code}/challengers'),
    ).wait;
    await _setChallengers(server, challengers);
    notifyListeners();
  }

  @override
  Future<List<FightDay>> fightDays({bool refresh = false}) {
    final server = this.server;
    return _kept(
      'fight-days:${server.code}',
      '/servers/${server.code}/fights',
      refresh: refresh,
      // Kept for the day: tomorrow, today's fights join them.
      stillCurrent: (_, askedOn) => askedOn == day,
      read: (json) => [
        for (final day in _readList(
          'fight day',
          json,
          api.FightDay.fromJson,
          api.FightDay.requiredKeys,
        ))
          FightDay(day: day.day, date: _date(day.date)),
      ],
    );
  }

  @override
  Future<List<FightSetup>> fightsOn(int day) {
    final server = this.server;
    return _kept(
      // v2: with the outcome's victory stars (#540); the ones kept before
      // are asked again.
      'fights:v2:${server.code}:$day',
      '/servers/${server.code}/fights/$day',
      refresh: false,
      // A past day's fights are over: kept for good.
      stillCurrent: (_, _) => true,
      read: (json) async => [for (final fight in _fights(json)) await _parseFight(server, fight)],
    );
  }

  @override
  Future<bool> sendHurry(Player target, {String? message}) async {
    final Object? json;
    final text = message?.trim() ?? '';
    try {
      json = await _post('/servers/${server.code}/today/hurry', {
        'target_position': _seatPosition(target),
        if (text.isNotEmpty) 'message': text,
      });
    } on ApiException catch (error) {
      if (error.statusCode == 409) return false;
      rethrow;
    }
    await _setToday(server, json);
    notifyListeners();
    return true;
  }

  @override
  bool get canAdvanceDay =>
      (_server?.isTest == true || _server?.isSpeed == true) && _server!.isAdmin;

  @override
  Future<void> advanceDay() async {
    await _post('/servers/${server.code}/days/next');
    await refreshDay();
  }

  @override
  bool get canEndDay => _server?.isTest == true || (_server?.isSpeed == true && !sessionOver);

  @override
  Set<String> get dayEnded => _dayEnded;

  @override
  Future<void> endDay() async {
    await _post('/servers/${server.code}/today/end');
    await refreshDay();
  }

  /// A new day brings new challengers to the pool, so everything reloads,
  /// and the other servers may be waiting on you too.
  @override
  Future<void> refreshDay() async {
    await _loadPool(server);
    notifyListeners();
    unawaited(_refreshMyServersQuietly());
  }

  /// One request a tick. The pool, the collection, the gacha, challengers,
  /// gifts and achievements only change with the day during a speed day.
  @override
  Future<void> pollDay() async {
    final server = this.server;
    final today = await _get('/servers/${server.code}/today');
    if (today case {'day': int day} when day != _day) return refreshDay();
    if (_todayKey(today) == _todayJson) return;
    await _setToday(server, today);
    notifyListeners();
  }
}

List<api.FightResponse> _fights(Object? json) =>
    _readList('fight', json, api.FightResponse.fromJson, api.FightResponse.requiredKeys);

/// Today as a poll sees it: without the pulls and stars actions add.
String _todayKey(Object? json) => jsonEncode(switch (json) {
  Map today => {...today}..remove('gacha'),
  _ => json,
});

/// A week's boost stars and why, from the API; null stays null.
BoostBalance? _boostBalanceOf(api.BoostBalanceResponse? balance) => switch (balance) {
  null => null,
  final balance => BoostBalance(
    fromDay: balance.fromDay,
    toDay: balance.toDay,
    fights: balance.fights,
    heroWins: balance.heroWins,
    minFights: balance.minFights,
    previousStars: balance.previousStars,
    step: balance.step,
    stars: balance.stars,
  ),
};
