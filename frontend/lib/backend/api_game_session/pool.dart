part of '../api_game_session.dart';

/// The pool, your collection, the gacha, upgrades and gifts.
mixin _Pool on _ApiSessionBase {
  /// The pool, your collection and today of a running game.
  @override
  Future<void> _loadPool(ServerSession server) async {
    final (pool, collection, gacha, today, challengers, gifts, achievements) = await (
      _get('/servers/${server.code}/pool'),
      _get('/servers/${server.code}/collection'),
      _get('/servers/${server.code}/gacha'),
      _get('/servers/${server.code}/today'),
      _get('/servers/${server.code}/challengers'),
      _get('/servers/${server.code}/gifts'),
      _get('/servers/${server.code}/achievements'),
    ).wait;
    _pool = await Future.wait([
      for (final character in _characters(pool)) _loadCharacter(server, character),
    ]);
    _collection = [
      for (final owned in _readList(
        'character in collection',
        collection,
        api.OwnedCharacterResponse.fromJson,
        api.OwnedCharacterResponse.requiredKeys,
      ))
        // Challengers pulled before they left the pool are still yours.
        _applyOwned(OwnedCard(await _card(server, owned.character)), owned),
    ];
    await _setChallengers(server, challengers);
    _setGacha(gacha);
    await _setToday(server, today);
    await _loadTradingPostStatus(server);
    _gifts = _parseGifts(gifts);
    _setAchievements(server, achievements);
    // The app was closed mid-chain: that was leaving it.
    if (oneMoreAccepted) {
      await _abandonOneMore(server);
    } else if (rewardsHeld) {
      await _declineOneMore(server);
    }
  }

  @override
  List<Gift> get gifts => _gifts;

  @override
  Future<void> acceptGift(Gift gift) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/gifts/${gift.id}/accept');
    _gifts = _parseGifts(_items(json));
    _setGacha(await _gachaOf(json));
    notifyListeners();
  }

  @override
  void _setGacha(Object? json) => _applyGacha(
    _read('gacha response', json, api.GachaResponse.fromJson, api.GachaResponse.requiredKeys),
  );

  void _applyGacha(api.GachaResponse gacha) {
    _tickets = gacha.tickets;
    _stars = gacha.stars;
    _rateUp = {...gacha.rateUp};
    _arenaRateUp = {...gacha.arenaRateUp};
    _standardRateUp = gacha.standardRateUp;
    _standardRateUpPulled = gacha.standardRateUpPulled;
    _canChooseStandardRateUp = gacha.canChooseStandardRateUp;
    _gachaStatus = GachaStatus(
      totalPulls: gacha.totalPulls,
      pullsUntilLegend: gacha.pullsUntilLegend,
      beginnerPullsLeft: gacha.beginnerPullsLeft,
    );
  }

  @override
  List<CharacterCard> get pool => _pool;

  @override
  int get tickets => _tickets;

  @override
  int get stars => _stars;

  @override
  GachaStatus get gachaStatus => _gachaStatus;

  @override
  Set<String> get rateUp => _rateUp;

  @override
  Set<String> get arenaRateUp => _arenaRateUp;

  @override
  String? get standardRateUp => _standardRateUp;

  @override
  String? get standardRateUpPulled => _standardRateUpPulled;

  @override
  bool get canChooseStandardRateUp => _canChooseStandardRateUp;

  @override
  Future<void> chooseStandardRateUp(CharacterCard legend) async {
    final json = await _put('/servers/${server.code}/gacha/standard-rate-up', {
      'character_id': legend.id,
    });
    _setGacha(json);
    notifyListeners();
  }

  @override
  List<OwnedCard> get collection {
    // Sorted once per change of the collection, not on every read: screens
    // read it many times a build.
    if (!identical(_sortedFrom, _collection)) {
      _sortedFrom = _collection;
      _sortedCollection = List.unmodifiable(
        _collection.toList()..sort((a, b) {
          final byRarity = b.card.rarity.stars.compareTo(a.card.rarity.stars);
          return byRarity != 0 ? byRarity : a.card.subject.compareTo(b.card.subject);
        }),
      );
    }
    return _sortedCollection;
  }

  @override
  Future<List<PullOutcome>> pull(
    int count, {
    GachaBanner banner = GachaBanner.standard,
    bool topUp = false,
  }) async {
    final json = await _post('/servers/${server.code}/pulls', {
      'count': count,
      'banner': banner.name,
      if (topUp) 'top_up': true,
    });
    final pulled = _read(
      'pulls response',
      json,
      api.PullsResponse.fromJson,
      api.PullsResponse.requiredKeys,
    );
    final byId = {for (final card in _pool) card.id: card};
    final results = [
      for (final outcome in pulled.outcomes)
        PullOutcome(
          card:
              byId[outcome.character.id] ??
              (throw const FormatException('Unexpected pull outcome.')),
          isNew: outcome.isNew,
          copies: outcome.copies,
        ),
    ];
    for (final result in results) {
      final owned = _collection.where((o) => o.card.id == result.card.id).firstOrNull;
      if (owned == null) {
        _collection = [..._collection, OwnedCard(result.card)..copies = result.copies];
      } else {
        owned.copies = result.copies;
      }
    }
    _applyGacha(pulled.gacha);
    notifyListeners();
    // The reveal starts now; achievements catch up behind it.
    unawaited(
      _reloadAchievements(server).then(
        (_) => notifyListeners(),
        onError: (Object _) {
          // They load again with the next action or day.
        },
      ),
    );
    return results;
  }

  @override
  Future<void> unlockNextUpgrade(OwnedCard owned, {ElementKind? element}) async {
    final json = await _post('/servers/${server.code}/collection/${owned.card.id}/upgrades', {
      if (element != null) 'element': element.name,
    });
    _setOwned(owned, json);
    notifyListeners();
  }

  @override
  Future<void> changeElement(OwnedCard owned, ElementKind element) async {
    final json = await _put('/servers/${server.code}/collection/${owned.card.id}/element', {
      'element': element.name,
    });
    _setOwned(owned, json);
    notifyListeners();
  }

  @override
  Future<void> setEffectShown(OwnedCard owned, UpgradeEffect effect, {required bool shown}) async {
    final hidden = {...owned.hidden};
    shown ? hidden.remove(effect) : hidden.add(effect);
    final json = await _put('/servers/${server.code}/collection/${owned.card.id}/effects', {
      'hidden': [
        for (final e in UpgradeEffect.values)
          if (hidden.contains(e)) e.name,
      ],
    });
    _setOwned(owned, json);
    notifyListeners();
  }
}

List<Gift> _parseGifts(Object? json) => [
  for (final gift in _readList(
    'gift',
    json,
    api.GiftResponse.fromJson,
    api.GiftResponse.requiredKeys,
  ))
    Gift(
      id: gift.id,
      message: gift.message,
      pulls: gift.pulls,
      stars: gift.stars,
      sentAt: gift.sentAt,
    ),
];

/// Copies, upgrades, element and switched off effects of [owned] from the
/// API's collection entry.
OwnedCard _setOwned(OwnedCard owned, Object? json) => _applyOwned(
  owned,
  _read(
    'character in collection',
    json,
    api.OwnedCharacterResponse.fromJson,
    api.OwnedCharacterResponse.requiredKeys,
  ),
);

OwnedCard _applyOwned(OwnedCard owned, api.OwnedCharacterResponse entry) => owned
  ..copies = entry.copies
  ..unlocked.clear()
  ..unlocked.addAll(_effects(entry.upgrades))
  ..hidden.clear()
  ..hidden.addAll(_effects(entry.hidden))
  ..element = switch (entry.element) {
    final element? =>
      ElementKind.values.asNameMap()[element] ??
          (throw FormatException('Unknown element $element.')),
    null => null,
  };

Rarity _rarity(String name) =>
    Rarity.values.asNameMap()[name] ?? (throw FormatException('Unknown rarity $name.'));
