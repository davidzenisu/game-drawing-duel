part of '../api_game_session.dart';

/// The seasons' recaps.
mixin _Seasons on _ApiSessionBase {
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
            extraStars: f.extraStars,
            yourExtraStars: f.yourExtraStars,
            surrendered: f.surrendered,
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
      // Last, so they load after the drawings the recap waits for.
      others: [
        for (final id in recap.others)
          _characterSketch(id).then<Sketch?>((sketch) => sketch, onError: (Object _) => null),
      ],
    );
  }
}
