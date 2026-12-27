part of '../api_game_session.dart';

/// The Arena, the week ranking and win rates.
mixin _Arena on _ApiSessionBase {
  @override
  List<WeeklyHero> get weeklyHeroes => _weeklyHeroes;

  @override
  ArenaStatus? get arena => _arena;

  @override
  List<ArenaWinner> get arenaWinners => _arenaWinners;

  /// A round of the Arena from the API, keeping today's Arena and your stars
  /// up to date.
  Future<ArenaRound> _setArenaRound(Object? json) async {
    final round = _read(
      'Arena round',
      json,
      api.ArenaResponse.fromJson,
      api.ArenaResponse.requiredKeys,
    );
    final server = this.server;
    final status = _arenaStatusOf(round.status);
    Future<(CharacterCard, CharacterCard)?> pair(List<api.CharacterResponse>? matchup) async =>
        switch (matchup) {
          null => null,
          [final first, final second] => (await _card(server, first), await _card(server, second)),
          _ => throw const FormatException('Unexpected Arena matchup.'),
        };
    final matchup = await pair(round.matchup);
    final next = await pair(round.nextMatchup);
    _arena = status;
    _stars = round.stars;
    notifyListeners();
    return ArenaRound(status: status, matchup: matchup, next: next);
  }

  @override
  Future<ArenaRound> arenaRound() async =>
      _setArenaRound(await _get('/servers/${server.code}/arena'));

  @override
  Future<ArenaRound> arenaVote(
    CharacterCard first,
    CharacterCard second, {
    CharacterCard? winner,
  }) async => _setArenaRound(
    await _post('/servers/${server.code}/arena/votes', {
      'challenger_ids': [first.id, second.id],
      'winner_id': winner?.id,
    }),
  );

  @override
  Future<ArenaRanking?> arenaRanking({
    bool refresh = false,
    bool reveal = false,
    bool mine = false,
    bool thisWeek = false,
  }) async {
    final server = this.server;
    if (server.isSpeed) return null;
    final path =
        '/servers/${server.code}/arena/ranking${mine ? '?mine=true${thisWeek ? '&this_week=true' : ''}' : ''}';
    Future<ArenaRanking?> read(Object? json) async =>
        json == null ? null : await _arenaRankingOf(server, json);
    return mine && thisWeek && !reveal
        // Your votes change it: always asked anew.
        ? read(await _get(path))
        : _ranking(
            // Its challengers carry your own standings since 0.67.0.
            'arena-ranking${mine ? '-mine' : ''}-v2:${server.code}',
            path,
            refresh: refresh,
            reveal: reveal,
            // Until the next Arena is decided, the day after its week of votes.
            stillCurrent: (json, _) => _untilNextWeekIsOver(json, 'ends_on'),
            read: read,
          );
  }

  Future<ArenaRanking> _arenaRankingOf(ServerSession server, Object json) async {
    final ranking = _read(
      'Arena ranking',
      json,
      api.ArenaRankingResponse.fromJson,
      api.ArenaRankingResponse.requiredKeys,
    );
    ArenaStanding? standing(api.ArenaStanding? standing) => switch (standing) {
      null => null,
      final standing => ArenaStanding(
        place: standing.place,
        rating: standing.rating.toDouble(),
        score: standing.score.toDouble(),
        matchups: standing.matchups,
        opponents: standing.opponents?.toDouble(),
        qualified: standing.qualified,
      ),
    };
    return ArenaRanking(
      week: ranking.week,
      endsOn: ranking.endsOn,
      mine: ranking.mine,
      minMatchups: ranking.minMatchups,
      challengers: [
        for (final entry in ranking.challengers)
          ArenaRanked(
            card: await _card(server, entry.character),
            place: entry.place,
            rating: entry.rating.toDouble(),
            score: entry.score.toDouble(),
            matchups: entry.matchups,
            opponents: entry.opponents?.toDouble(),
            winnerRarity: switch (entry.heroRarity) {
              final rarity? => _rarity(rarity),
              null => null,
            },
            qualified: entry.qualified,
            promptAuthor: switch (entry.promptAuthorPosition) {
              final position? => _seat(server, position),
              null => null,
            },
            defaultPrompt: entry.defaultPrompt,
            everyone: standing(entry.everyone),
            mine: standing(entry.mine),
            own: entry.own,
          ),
      ],
    );
  }

  /// A challenger of a week's ranking, with its details.
  @override
  Future<RankedChallenger> _rankedChallenger(
    ServerSession server,
    api.RankedChallenger entry,
  ) async => RankedChallenger(
    card: await _card(server, entry.character),
    stars: entry.stars,
    fights: entry.fights,
    wins: entry.wins,
    place: entry.place,
    artistBoostStars: entry.artistBoostStars,
    heroRarity: switch (entry.heroRarity) {
      final rarity? => _rarity(rarity),
      null => null,
    },
    promptAuthor: switch (entry.promptAuthorPosition) {
      final position? => _seat(server, position),
      null => null,
    },
    defaultPrompt: entry.defaultPrompt,
    boosts: [
      for (final boost in entry.boosts)
        ChallengerBoost(
          booster: _seat(server, boost.boosterPosition),
          stars: boost.stars,
          byChance: boost.byChance,
        ),
    ],
    foughtBy: [
      for (final fight in entry.foughtBy)
        ChallengerFight(
          player: _seat(server, fight.playerPosition),
          challengerWon: fight.challengerWon,
        ),
    ],
  );

  @override
  Future<WeekRanking?> weekRanking({bool refresh = false, bool reveal = false}) async {
    final server = this.server;
    return _ranking(
      'ranking:${server.code}',
      '/servers/${server.code}/ranking',
      refresh: refresh,
      reveal: reveal,
      stillCurrent: (json, _) => _stillCurrent(server, json),
      read: (json) async => json == null ? null : await _weekRankingOf(server, json),
    );
  }

  Future<WeekRanking> _weekRankingOf(ServerSession server, Object json) async {
    final ranking = _read(
      'ranking',
      json,
      api.RankingResponse.fromJson,
      api.RankingResponse.requiredKeys,
    );
    return WeekRanking(
      day: ranking.day,
      challengers: [
        for (final entry in ranking.challengers) await _rankedChallenger(server, entry),
      ],
    );
  }

  @override
  Future<WeekWinRates?> winRates({bool refresh = false}) async {
    final server = this.server;
    if (server.isSpeed) return null;
    return _kept(
      // v5: with their voters (0.54.0); the ones kept before are asked
      // again.
      'win-rates:v5:${server.code}',
      '/servers/${server.code}/win-rates',
      refresh: refresh,
      // They hold for the week after the one they count.
      stillCurrent: (json, _) => _untilNextWeekIsOver(json),
      read: (json) => _winRatesOf(server, json),
    );
  }

  @override
  List<int> get unseenRecaps => _unseenRecaps;

  @override
  Future<void> seenRecap(int season) async {
    if (!_unseenRecaps.contains(season)) return;
    final server = this.server;
    _setGacha(await _post('/servers/${server.code}/seasons/$season/recap/seen'));
    _unseenRecaps = [..._unseenRecaps]..remove(season);
    notifyListeners();
  }

  @override
  Future<SeasonRecap> seasonRecap(int season, {bool preview = false}) async {
    final server = this.server;
    final recap = _read(
      'season recap',
      await _get('/servers/${server.code}/seasons/$season/recap${preview ? '?preview=true' : ''}'),
      api.SeasonRecapResponse.fromJson,
      api.SeasonRecapResponse.requiredKeys,
    );
    Future<RecapFight?> fight(api.RecapFight? f) async => f == null
        ? null
        : RecapFight(
            card: await _card(server, f.character),
            stars: f.stars,
            yourStars: f.yourStars,
            day: f.day,
          );
    RecapPlayerTotal? total(api.RecapPlayerTotal? t) => t == null
        ? null
        : RecapPlayerTotal(player: _seat(server, t.position), value: t.value, messages: t.messages);
    final you = recap.you;
    return SeasonRecap(
      season: recap.season,
      players: [
        for (final p in recap.players)
          RecapPlayer(
            player: _seat(server, p.position),
            stats: [
              for (final s in p.stats)
                if (PlayerStatKind.byKey(s.stat) case final stat?)
                  RecapStat(stat: stat, value: s.value, trophies: s.trophies, champion: s.champion),
            ],
          ),
      ],
      you: RecapYou(
        drawings: [for (final c in you.drawings) await _card(server, c)],
        boostStars: you.boostStars,
        fan: total(you.fan),
        boostsGiven: you.boostsGiven,
        favourite: total(you.favourite),
        top: [
          for (final b in you.top)
            RecapBoosted(
              card: await _card(server, b.character),
              stars: b.stars,
              possible: b.possible,
            ),
        ],
        bestWin: await fight(you.bestWin),
        nemesis: await fight(you.nemesis),
        hurrier: total(you.hurrier),
      ),
    );
  }

  WeekWinRates _winRatesOf(ServerSession server, Object? json) {
    final rates = _read(
      'win rates',
      json,
      api.WinRatesResponse.fromJson,
      api.WinRatesResponse.requiredKeys,
    );
    return WeekWinRates(
      fromDay: rates.fromDay,
      toDay: rates.toDay,
      rates: [for (final rate in rates.winRates) _winRate(server, rate)],
    );
  }
}

ArenaStatus? _arenaStatusOf(api.ArenaStatus? arena) => switch (arena) {
  null => null,
  final arena => ArenaStatus(
    week: arena.week,
    endsOn: arena.endsOn,
    challengers: arena.challengers,
    votesToday: arena.votesToday,
    cap: arena.cap,
    pack: arena.pack,
    packStars: arena.packStars,
    rewarded: arena.rewarded,
  ),
};

WinRate _winRate(ServerSession server, api.WinRate rate) => WinRate(
  player: _seat(server, rate.playerPosition),
  against: _seat(server, rate.againstPosition),
  matchups: rate.matchups,
  wins: rate.wins,
  voters: rate.voters,
);
