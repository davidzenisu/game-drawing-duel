part of '../api_game_session.dart';

/// The Trading Post. Its calls to arms and trades are for now only for
/// accounts that manage servers, while they're tried out, like the API.
mixin _TradingPost on _ApiSessionBase {
  @override
  TradingPostStatus? get tradingPost => _tradingPost;

  /// With the day, for the hub; none in speed mode.
  @override
  Future<void> _loadTradingPostStatus(ServerSession server) async {
    _tradingPost = !server.isSpeed
        ? _tradingPostStatusOf(
            server,
            _read(
              'Trading Post status',
              await _get('/servers/${server.code}/trading-post/status'),
              api.TradingPostStatus.fromJson,
              api.TradingPostStatus.requiredKeys,
            ),
          )
        : null;
  }

  @override
  Future<TradingPostCards> tradingPostCards() async => _tradingPostCards(
    server,
    _tradingPostResponse(await _get('/servers/${server.code}/trading-post')),
  );

  @override
  Future<TradingPostCards> openCardPack() async {
    final cards = await _tradingPostCards(
      server,
      _tradingPostResponse(await _post('/servers/${server.code}/trading-post/pack')),
    );
    _tradingPost = cards.status;
    notifyListeners();
    return cards;
  }

  @override
  Future<TradingPostCards> sendArmy(CallToArms call, List<TradingCard> army) async {
    final cards = await _tradingPostCards(
      server,
      _tradingPostResponse(
        await _post('/servers/${server.code}/trading-post/calls/${call.id}/army', {
          'card_ids': [for (final card in army) card.id],
        }),
      ),
    );
    // The hero joins your collection, like a pulled one.
    if (cards.recruited case final hero?) {
      final owned = _collection.where((o) => o.card.id == hero.id).firstOrNull;
      if (owned == null) {
        _collection = [
          ..._collection,
          OwnedCard(_pool.where((c) => c.id == hero.id).firstOrNull ?? hero),
        ];
      } else {
        owned.copies++;
      }
    }
    notifyListeners();
    unawaited(
      _reloadAchievements(server).then(
        (_) => notifyListeners(),
        onError: (Object _) {
          // They load again with the next action or day.
        },
      ),
    );
    return cards;
  }

  @override
  Future<List<AlbumEntry>> cardAlbum() async {
    final server = this.server;
    final album = _read(
      'card album',
      await _get('/servers/${server.code}/trading-post/album'),
      api.AlbumResponse.fromJson,
      api.AlbumResponse.requiredKeys,
    );
    return [for (final entry in album.entries) await _albumEntry(server, entry)];
  }

  @override
  Future<SleevedDay> sleeveDay(int day) async {
    final server = this.server;
    final sleeved = _read(
      'sleeved day',
      await _post('/servers/${server.code}/trading-post/sleeves/$day'),
      api.SleeveResponse.fromJson,
      api.SleeveResponse.requiredKeys,
    );
    // The stars it brought.
    _stars += sleeved.stars;
    notifyListeners();
    return SleevedDay(
      day: sleeved.day,
      stars: sleeved.stars,
      withdrawn: sleeved.withdrawn,
      album: [for (final entry in sleeved.album.entries) await _albumEntry(server, entry)],
    );
  }

  @override
  Future<List<AlbumEntry>> missingCards(CallToArms call) async {
    final server = this.server;
    final cards = _read(
      'missing cards',
      await _get('/servers/${server.code}/trading-post/calls/${call.id}/missing'),
      api.AlbumResponse.fromJson,
      api.AlbumResponse.requiredKeys,
    );
    return [for (final entry in cards.entries) await _albumEntry(server, entry)];
  }

  Future<AlbumEntry> _albumEntry(ServerSession server, api.AlbumEntryResponse entry) async =>
      AlbumEntry(
        season: entry.season,
        number: entry.number,
        id: entry.id,
        kind: AlbumKind.values.byName(entry.kind),
        day: entry.day,
        week: entry.week,
        title: entry.title,
        subject: _seat(server, entry.subjectPosition).name,
        artist: _seat(server, entry.artistPosition).name,
        theme: switch (entry.theme) {
          final name? => _theme(name),
          null => null,
        },
        copies: entry.copies,
        holders: entry.holders,
        card: switch (entry.character) {
          final character? => await _card(server, character),
          null => null,
        },
        role: switch (entry.role) {
          final role? => CardRole.values.byName(role),
          null => null,
        },
        stars: entry.stars,
        cardRarity: entry.kind == 'card' ? CardRarity.values.byName(entry.rarity) : null,
        rarity: entry.kind == 'card' ? null : Rarity.values.byName(entry.rarity),
        promptAuthor: switch (entry.promptAuthorPosition) {
          final position? => _seat(server, position).name,
          null => null,
        },
        defaultPrompt: entry.defaultPrompt,
        boostStars: entry.boostStars,
        arenaStars: entry.arenaStars,
        crown: switch (entry.crown) {
          final crown? => AlbumCrown.values.byName(crown),
          null => null,
        },
        crownPlace: entry.crownPlace,
        arena: _albumStanding(entry.arena),
        arenaMine: _albumStanding(entry.arenaMine),
        arenaTotal: entry.arenaTotal,
        arenaMineTotal: entry.arenaMineTotal,
        own: entry.own,
        sleeved: entry.sleeved,
      );

  @override
  Future<TradeBoard> trades() async =>
      _tradeBoard(server, await _get('/servers/${server.code}/trading-post/trades'));

  @override
  Future<TradeNeeds> tradeNeeds(AlbumEntry wanted) async {
    final response = _read(
      'trade needs',
      await _get('/servers/${server.code}/trading-post/needs/${wanted.id}'),
      api.TradeNeedsResponse.fromJson,
      api.TradeNeedsResponse.requiredKeys,
    );
    return TradeNeeds(holders: response.holders, missing: response.needs);
  }

  @override
  Future<TradeBoard> offerTrade(TradingCard offered, AlbumEntry wanted) async => _tradeBoard(
    server,
    await _post(
      '/servers/${server.code}/trading-post/trades',
      api.TradeRequest(cardId: offered.id, wantedId: wanted.id).toJson(),
    ),
  );

  @override
  Future<TradeBoard> answerTrade(Trade trade, TradeAnswer answer) async => _tradeBoard(
    server,
    await _post('/servers/${server.code}/trading-post/trades/${trade.id}/${answer.name}'),
  );

  @override
  Future<void> seeTrades(List<AcceptedTrade> trades) async {
    final server = this.server;
    _tradingPost = _tradingPostStatusOf(
      server,
      _read(
        'Trading Post status',
        await _post(
          '/servers/${server.code}/trading-post/trades/seen',
          api.SeenTradesRequest(tradeIds: [for (final t in trades) t.id]).toJson(),
        ),
        api.TradingPostStatus.fromJson,
        api.TradingPostStatus.requiredKeys,
      ),
    );
    notifyListeners();
  }

  /// The trades, with those you can accept and yours that were accepted
  /// for the notification board.
  Future<TradeBoard> _tradeBoard(ServerSession server, Object? json) async {
    final response = _read(
      'trades',
      json,
      api.TradesResponse.fromJson,
      api.TradesResponse.requiredKeys,
    );
    final board = TradeBoard(
      tradesLeft: response.tradesLeft,
      trades: [
        for (final trade in response.trades)
          Trade(
            id: trade.id,
            owner: _seat(server, trade.senderPosition),
            mine: trade.mine,
            offered: await _tradingCard(server, trade.offered),
            wanted: await _albumEntry(server, trade.wanted),
            status: TradeStatus.values.byName(trade.status),
            expiresAt: trade.expiresAt,
            canAccept: trade.canAccept,
            receiver: switch (trade.receiverPosition) {
              final position? => _seat(server, position),
              null => null,
            },
            received: switch (trade.received) {
              final card? => await _tradingCard(server, card),
              null => null,
            },
            answeredDay: trade.answeredDay,
          ),
      ],
      cards: [for (final card in response.cards) await _tradingCard(server, card)],
    );
    _tradingPost = _tradingPost?.withTrades(
      board.forYou.length,
      _acceptedTrades(server, response.accepted),
    );
    // The stars accepting a trade brought.
    _stars += response.stars;
    notifyListeners();
    return board;
  }

  Future<TradingPostCards> _tradingPostCards(
    ServerSession server,
    api.TradingPostResponse response,
  ) async {
    _tradingPost = _tradingPostStatusOf(server, response.status);
    return TradingPostCards(
      status: _tradingPost!,
      cards: [for (final card in response.cards) await _tradingCard(server, card)],
      opened: [for (final card in response.opened) await _tradingCard(server, card)],
      calls: [for (final call in response.calls) await _callToArms(server, call)],
      recruited: switch (response.recruited) {
        final hero? => await _card(server, hero),
        null => null,
      },
    );
  }

  Future<CallToArms> _callToArms(ServerSession server, api.CallToArmsResponse call) async =>
      CallToArms(
        id: call.id,
        hero: await _card(server, call.hero),
        heroStars: call.heroStars,
        week: call.week,
        size: call.size,
        target: call.target,
        wanted: [
          for (final wanted in call.wanted)
            WantedCard(
              card: await _card(server, wanted.character),
              role: CardRole.values.byName(wanted.role),
              stars: wanted.stars,
              rarity: CardRarity.values.byName(wanted.rarity),
              theme: _theme(wanted.theme),
            ),
        ],
        orders: [
          for (final order in call.orders)
            ArmyOrder(
              kind: ArmyOrderKind.byKey(order.kind),
              count: order.count,
              players: [for (final position in order.positions) _seat(server, position).name],
            ),
        ],
        owned: call.owned,
      );

  Future<TradingCard> _tradingCard(ServerSession server, api.TradingCardResponse card) async =>
      TradingCard(
        id: card.id,
        card: await _card(server, card.character),
        week: card.week,
        day: card.day,
        role: CardRole.values.byName(card.role),
        stars: card.stars,
        rarity: CardRarity.values.byName(card.rarity),
        theme: _theme(card.theme),
        season: card.season,
        number: card.number,
        boostStars: card.boostStars,
        arenaStars: card.arenaStars,
        sleeved: card.sleeved,
      );
}

api.TradingPostResponse _tradingPostResponse(Object? json) => _read(
  'Trading Post',
  json,
  api.TradingPostResponse.fromJson,
  api.TradingPostResponse.requiredKeys,
);

List<AcceptedTrade> _acceptedTrades(
  ServerSession server,
  List<api.AcceptedTradeResponse> trades,
) => [
  for (final t in trades)
    AcceptedTrade(id: t.id, receiver: _seat(server, t.receiverPosition), gave: t.gave, got: t.got),
];

TradingPostStatus? _tradingPostStatusOf(ServerSession server, api.TradingPostStatus? status) =>
    switch (status) {
      null => null,
      final status => TradingPostStatus(
        opensOn: status.opensOn,
        open: status.open,
        // Older servers only tell whether one is ready.
        packs: status.packReady ? (status.packs > 0 ? status.packs : 1) : 0,
        packWeek: status.packWeek,
        packWeeks: status.packWeeks,
        medalPacks: status.medalPacks,
        nextCallsWeek: status.nextCallsWeek,
        nextCallsOn: status.nextCallsOn,
        tradeOffers: status.tradeOffers,
        acceptedTrades: _acceptedTrades(server, status.acceptedTrades),
      ),
    };

ArenaStanding? _albumStanding(api.ArenaStanding? standing) => switch (standing) {
  null => null,
  final s => ArenaStanding(
    place: s.place,
    score: s.score.toDouble(),
    matchups: s.matchups,
    rating: s.rating.toDouble(),
    opponents: s.opponents?.toDouble(),
    qualified: s.qualified,
  ),
};
