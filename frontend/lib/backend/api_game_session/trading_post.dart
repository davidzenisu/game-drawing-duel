part of '../api_game_session.dart';

/// The Trading Post.
mixin _TradingPost on _ApiSessionBase {
  @override
  TradingPostStatus? get tradingPost => _tradingPost;

  @override
  Future<TradingPostCards> tradingPostCards() async =>
      _tradingPostCards(server, _tradingPostResponse(await _get('/servers/${server.code}/trading-post')));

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

  Future<TradingPostCards> _tradingPostCards(ServerSession server, api.TradingPostResponse response) async {
    _tradingPost = _tradingPostStatusOf(response.status);
    return TradingPostCards(
      status: _tradingPost!,
      cards: [for (final card in response.cards) await _tradingCard(server, card)],
      opened: [for (final card in response.opened) await _tradingCard(server, card)],
    );
  }

  Future<TradingCard> _tradingCard(ServerSession server, api.TradingCardResponse card) async => TradingCard(
    id: card.id,
    card: await _card(server, card.character),
    week: card.week,
    day: card.day,
    role: CardRole.values.byName(card.role),
    stars: card.stars,
    rarity: CardRarity.values.byName(card.rarity),
  );
}

api.TradingPostResponse _tradingPostResponse(Object? json) =>
    _read('Trading Post', json, api.TradingPostResponse.fromJson, api.TradingPostResponse.requiredKeys);

TradingPostStatus? _tradingPostStatusOf(api.TradingPostStatus? status) => switch (status) {
  null => null,
  final status => TradingPostStatus(opensOn: status.opensOn, open: status.open, packReady: status.packReady),
};
