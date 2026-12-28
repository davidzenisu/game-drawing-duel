import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;

import 'campaign.dart';
import 'daily_loop.dart';
import 'models.dart';
import 'themes.dart';

/// The Trading Post (`docs/concept/trading-post.md`): a week's challengers
/// become cards in the fourth week of their cycle, a week after their
/// campaign world opened. Every day brings a pack of [packSize] cards,
/// which waits [packsKept] days to be opened.
abstract final class TradingPost {
  /// The cards in the daily pack.
  static const packSize = 3;

  /// How many days a pack waits to be opened, the day it comes included:
  /// the packs of the last 5 days you haven't opened. Like the server's
  /// (`app.rules.CARD_PACKS_KEPT`).
  static const packsKept = 5;

  /// How likely a card with [stars] is to be drawn in a pack, against the
  /// others of its world: 1 / its stars, so the more stars, the rarer. Like
  /// the server's (`app.trading_post.card_weight`).
  static double cardWeight(int stars) => 1 / max(stars, 1);

  /// A pack's [packSize] cards out of [cards]: only the newest week's (by
  /// [weekOf]), the same one any number of times, each drawn with a weight
  /// of [cardWeight] of its stars (by [starsOf]). Like the server's
  /// (`app.trading_post.draw_pack`).
  static List<T> drawPack<T>(
    List<T> cards,
    int Function(T card) weekOf,
    int Function(T card) starsOf,
    Random rng,
  ) {
    final newest = cards.map(weekOf).reduce(max);
    final world = [
      for (final c in cards)
        if (weekOf(c) == newest) c,
    ];
    final weights = [for (final c in world) cardWeight(starsOf(c))];
    final total = weights.fold(0.0, (a, b) => a + b);
    T draw() {
      var left = rng.nextDouble() * total;
      for (final (i, c) in world.indexed) {
        left -= weights[i];
        if (left < 0) return c;
      }
      return world.last;
    }

    return [for (var i = 0; i < packSize; i++) draw()];
  }

  /// A week's cards come this many days after its Arena's last day.
  static const opensAfterArena = 8;

  /// Trades between players ([Trade]), one card for one: each player takes
  /// part in up to [tradesPerDay] a day (a trade counts the day it's put
  /// up, for the player who put it up, and the day it's accepted, for the
  /// one who accepts it); and a trade stays open [tradeHours] hours. Like
  /// the server's (`app.rules.TRADES_PER_DAY`, `TRADE_HOURS`).
  static const tradesPerDay = 3;
  static const tradeHours = 24;

  /// The stars for accepting another player's trade, for the one who accepts
  /// it. Like the server's (`app.rules.TRADE_ACCEPT_STARS`).
  static const tradeAcceptStars = 1;

  /// The stars for sleeving an album day's cards, once a day. Like the server's
  /// (`app.rules.SLEEVE_STARS`).
  static const sleeveStars = 3;
}

/// A card's rarity: its type, what its challenger was in its campaign
/// world ([CardRole]), from the commonest to the rarest. Like the server's
/// (`app.rules.CardRarity`).
enum CardRarity {
  dud('Dud'),
  enemy('Enemy'),
  boss('Boss');

  const CardRarity(this.label);

  final String label;

  static CardRarity ofRole(CardRole role) => switch (role) {
    CardRole.dud => dud,
    CardRole.enemy => enemy,
    CardRole.boss => boss,
  };
}

/// The colour of a card's star marker, by its stars in its world: black up
/// to [silver]'s, silver, gold, then orange silver from [orange]'s.
enum StarBand {
  black('Black', 0),
  silver('Silver', 6),
  gold('Gold', 10),
  orange('Orange silver', 15);

  const StarBand(this.label, this.from);

  final String label;

  /// The fewest stars of the band.
  final int from;

  static StarBand of(int stars) => values.lastWhere((band) => stars >= band.from);
}

/// What a card's challenger was in its campaign world.
enum CardRole {
  boss('Boss'),
  enemy('Enemy'),
  dud('Dud');

  const CardRole(this.label);

  final String label;
}

/// A card you own: a challenger as its campaign world froze it.
class TradingCard {
  const TradingCard({
    required this.id,
    required this.card,
    required this.week,
    required this.day,
    required this.role,
    required this.stars,
    required this.rarity,
    required this.theme,
    required this.season,
    required this.number,
    this.boostStars = 0,
    this.arenaStars = 0,
    this.sleeved = false,
  });

  final String id;
  final CharacterCard card;

  /// The last day of its challenger's week, and the day you got it.
  final int week;
  final int day;
  final CardRole role;

  /// Its challenger's own, boost and Arena stars in its world.
  final int stars;
  final CardRarity rarity;

  /// Its theme in its world, the one an army counts.
  final DailyTheme theme;

  /// Its number in the album ([AlbumEntry.label]).
  final int season;
  final int number;

  /// Its boost and Arena stars in its world, which colour its [stars].
  final int boostStars;
  final int arenaStars;

  /// Sleeved with its day's other cards ([GameSession.sleeveDay]): yours
  /// for good, it doesn't trade or go in an army.
  final bool sleeved;

  /// Its number in the album, like `#1-12`.
  String get label => '#$season-$number';

  /// The same card with its number in the album.
  TradingCard numbered(int season, int number) => copy(season: season, number: number);

  /// This card, with what's given changed.
  TradingCard copy({String? id, int? day, int? season, int? number, bool? sleeved}) => TradingCard(
    id: id ?? this.id,
    card: card,
    week: week,
    day: day ?? this.day,
    role: role,
    stars: stars,
    rarity: rarity,
    theme: theme,
    season: season ?? this.season,
    number: number ?? this.number,
    boostStars: boostStars,
    arenaStars: arenaStars,
    sleeved: sleeved ?? this.sleeved,
  );

  /// Its [stars] by where they come from, as its fights showed them.
  ChallengerStars get starParts => _starParts(boostStars, arenaStars);
}

ChallengerStars _starParts(int boostStars, int arenaStars) {
  final boost = min(boostStars, Campaign.maxStars - Stars.challengerBase);
  return ChallengerStars(
    boost: boost,
    arena: min(arenaStars, Campaign.maxStars - Stars.challengerBase - boost),
  );
}

/// The Trading Post today ([GameSession.tradingPost]).
class TradingPostStatus {
  const TradingPostStatus({
    required this.opensOn,
    required this.open,
    this.packs = 0,
    this.packWeek,
    this.packWeeks = const [],
    this.medalPacks = 0,
    this.nextCallsWeek,
    this.nextCallsOn,
    this.tradeOffers = 0,
    this.acceptedTrades = const [],
  });

  /// The day it opens (or opened): when the first week's cards come.
  final int opensOn;
  final bool open;

  /// The packs waiting to be opened: those of the last
  /// [TradingPost.packsKept] days you haven't opened, then the medal packs.
  final int packs;

  /// How many of [packs] are medal packs, the last ones: one for each
  /// campaign stage you earned all three medals of, of its world's cards,
  /// waiting until opened.
  final int medalPacks;

  /// A pack is there to open.
  bool get packReady => packs > 0;

  /// The week (its last day) whose cards today's pack holds: the newest one
  /// whose cards reached it ([TradingPost.drawPack]); null until it opens.
  final int? packWeek;

  /// The same for each pack waiting, oldest first: its own day's.
  final List<int> packWeeks;

  /// [packWeeks]' for the next pack to open, the oldest waiting; null
  /// without one.
  int? get nextPackWeek => packWeeks.firstOrNull;

  /// [packWeeks]' for the pack waiting at [index], oldest first; null
  /// if the server didn't tell.
  int? packWeekAt(int index) => index < packWeeks.length ? packWeeks[index] : null;

  /// The next week (its last day) whose calls to arms are to come, and the
  /// day they come: a week after its campaign world opened. Null without one.
  final int? nextCallsWeek;
  final int? nextCallsOn;

  /// Other players' open trades you can accept: you have the card they
  /// want ([Trade]).
  final int tradeOffers;

  /// Your trades that were accepted, until you've seen it
  /// ([GameSession.seeTrades]), the latest first.
  final List<AcceptedTrade> acceptedTrades;

  /// This, with [tradeOffers] offers waiting and [acceptedTrades] to see.
  TradingPostStatus withTrades(int tradeOffers, List<AcceptedTrade> acceptedTrades) =>
      TradingPostStatus(
        opensOn: opensOn,
        open: open,
        packs: packs,
        packWeek: packWeek,
        packWeeks: packWeeks,
        medalPacks: medalPacks,
        nextCallsWeek: nextCallsWeek,
        nextCallsOn: nextCallsOn,
        tradeOffers: tradeOffers,
        acceptedTrades: acceptedTrades,
      );

  @override
  bool operator ==(Object other) =>
      other is TradingPostStatus &&
      other.opensOn == opensOn &&
      other.open == open &&
      other.packs == packs &&
      other.packWeek == packWeek &&
      other.medalPacks == medalPacks &&
      other.nextCallsWeek == nextCallsWeek &&
      other.nextCallsOn == nextCallsOn &&
      other.tradeOffers == tradeOffers &&
      listEquals(other.acceptedTrades, acceptedTrades) &&
      other.packWeeks.length == packWeeks.length &&
      [for (final (i, week) in packWeeks.indexed) other.packWeeks[i] == week].every((same) => same);

  @override
  int get hashCode => Object.hash(
    opensOn,
    open,
    packs,
    packWeek,
    medalPacks,
    nextCallsWeek,
    nextCallsOn,
    tradeOffers,
    Object.hashAll(acceptedTrades),
    Object.hashAll(packWeeks),
  );
}

/// Where a trade between players stands.
enum TradeStatus {
  /// Waiting for someone to accept it.
  open('Open'),
  accepted('Accepted'),

  /// Taken back by the player who put it up.
  withdrawn('Withdrawn'),

  /// Nobody accepted it in time ([TradingPost.tradeHours]).
  expired('Expired'),

  /// Its card went into an army.
  cancelled('Cancelled: its card went into an army');

  const TradeStatus(this.label);

  final String label;
}

/// A trade a player put up (`docs/concept/trading-post.md`): one of their
/// cards ([offered]) for a copy of a card they want ([wanted]), for anyone
/// who has one to accept, one for one.
class Trade {
  const Trade({
    required this.id,
    required this.owner,
    required this.mine,
    required this.offered,
    required this.wanted,
    required this.status,
    required this.expiresAt,
    this.canAccept = false,
    this.receiver,
    this.received,
    this.answeredDay,
  });

  final String id;

  /// Who put it up, and whether it's you.
  final Player owner;
  final bool mine;

  /// The card put up, and the card wanted, as your album shows it (its
  /// drawing only if you have one).
  final TradingCard offered;
  final AlbumEntry wanted;
  final TradeStatus status;

  /// When it expires while open.
  final DateTime expiresAt;

  /// You can accept it: it's open, someone else's, and you have a copy of
  /// [wanted] to give (not up in a trade of yours).
  final bool canAccept;

  /// Once accepted: who accepted it and the card they gave; and the day it
  /// closed.
  final Player? receiver;
  final TradingCard? received;
  final int? answeredDay;

  bool get isOpen => status == TradeStatus.open;

  /// "Kim gives it for Pirate Toad", of the card put up.
  String get givesText => '${owner.name} gives it for ${canAccept ? 'your ' : ''}${wanted.title}';
}

/// A trade of yours someone accepted, which you haven't seen yet
/// ([TradingPostStatus.acceptedTrades]).
class AcceptedTrade {
  const AcceptedTrade({
    required this.id,
    required this.receiver,
    required this.gave,
    required this.got,
  });

  /// The trade's ([Trade.id]).
  final String id;

  /// Who accepted it.
  final Player receiver;

  /// The titles of the card you gave and the one you got for it.
  final String gave;
  final String got;

  @override
  bool operator ==(Object other) => other is AcceptedTrade && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Which of your cards the players who have a card you want could use
/// ([GameSession.tradeNeeds]): only how many, never who.
class TradeNeeds {
  const TradeNeeds({required this.holders, required this.missing});

  /// How many other players could give the wanted card in a trade now, as
  /// [AlbumEntry.holders].
  final int holders;

  /// How many of those don't have each of your cards, by its challenger.
  final Map<String, int> missing;

  /// "1/2", of your card of the challenger [id]; null when nobody has the
  /// wanted card, or it's unknown.
  String? shortOf(String id) => switch (missing[id]) {
    final n? when holders > 0 => '$n/$holders',
    _ => null,
  };

  /// "1/2 don't have this card", null like [shortOf].
  String? textOf(String id) => switch (shortOf(id)) {
    final short? => "$short don't have this card",
    null => null,
  };
}

/// The trades of your server ([GameSession.trades]).
class TradeBoard {
  const TradeBoard({required this.tradesLeft, required this.trades, required this.cards});

  /// The trades you may still take part in today.
  final int tradesLeft;

  /// Every open trade, and yours closed in the last few days, newest
  /// first.
  final List<Trade> trades;

  /// Your cards, to put one up.
  final List<TradingCard> cards;

  /// Other players' open trades you can accept.
  List<Trade> get forYou => [
    for (final t in trades)
      if (t.isOpen && !t.mine && t.canAccept) t,
  ];

  /// Other players' open trades you can't accept: you don't have the card
  /// they want.
  List<Trade> get others => [
    for (final t in trades)
      if (t.isOpen && !t.mine && !t.canAccept) t,
  ];

  /// Another player's open trade that gives the challenger [id], one you
  /// can accept first. Its card isn't in the [AlbumEntry.holders].
  Trade? giving(String id) =>
      [...forYou, ...others].where((t) => t.offered.card.id == id).firstOrNull;

  /// Your open trades.
  List<Trade> get yours => [
    for (final t in trades)
      if (t.isOpen && t.mine) t,
  ];

  /// Your trades closed lately.
  List<Trade> get lately => [
    for (final t in trades)
      if (!t.isOpen) t,
  ];

  /// Your cards up in your open trades, by id: they can't go in another.
  Set<String> get upForTrade => {for (final t in yours) t.offered.id};

  /// Whether [trade] can be put up again for another
  /// [TradingPost.tradeHours], with one of today's trades: yours, still
  /// open, or expired lately with its card still free to trade.
  bool canRenew(Trade trade) =>
      trade.mine &&
      switch (trade.status) {
        TradeStatus.open => true,
        TradeStatus.expired =>
          !upForTrade.contains(trade.offered.id) &&
              cards.any((c) => c.id == trade.offered.id && !c.sleeved),
        _ => false,
      };

  /// How many cards of the challenger [id] you have, those up for trade too.
  int copiesOf(String id) => cards.where((c) => c.card.id == id).length;
}

/// Your cards, the pack you just opened, and the calls to arms.
class TradingPostCards {
  const TradingPostCards({
    required this.status,
    required this.cards,
    this.opened = const [],
    this.calls = const [],
    this.recruited,
  });

  final TradingPostStatus status;

  /// Your cards, the latest pack's first.
  final List<TradingCard> cards;

  /// The pack you just opened, in its order; empty otherwise.
  final List<TradingCard> opened;

  /// The calls to arms, the newest week's first.
  final List<CallToArms> calls;

  /// The hero your army just recruited; null otherwise.
  final CharacterCard? recruited;

  /// The cards of [opened] (by [TradingCard.id]) you didn't have before
  /// the pack: none of your other cards is of their challenger, nor an
  /// earlier one of the pack.
  Set<String> get newlyOpened {
    final openedIds = {for (final card in opened) card.id};
    final had = {
      for (final card in cards)
        if (!openedIds.contains(card.id)) card.card.id,
    };
    final seen = <String>{};
    return {
      for (final card in opened)
        if (!had.contains(card.card.id) && seen.add(card.card.id)) card.id,
    };
  }
}

/// Raising an army (`docs/concept/trading-post.md`): the rules a crowned
/// hero's call to arms sets, by the stars it was crowned with, checked
/// against `shared/rules.json` like the server's.
abstract final class Army {
  /// The cards an army takes, one per theme (fewer while the cards have
  /// fewer themes, see [CallToArms.size]).
  static const sizes = {2: 5, 3: 6, 4: 7};

  /// Its star target: the size times its week's average card stars times
  /// this, rounded half up.
  static const targetFactors = {2: 1.0, 3: 1.1, 4: 1.2};

  /// The orders a call draws, and the different players or artists a
  /// "many faces" or "many hands" one asks for.
  static const orders = {2: 1, 3: 2, 4: 3};
  static const distinct = {2: 3, 3: 4, 4: 5};

  /// The wanted cards of a call.
  static const wanted = 2;

  /// A call's star target for [heroStars] and its week's card stars.
  static int target(int heroStars, List<int> weekStars, [int? size]) {
    final average = weekStars.reduce((a, b) => a + b) / weekStars.length;
    return ((size ?? sizes[heroStars]!) * average * targetFactors[heroStars]! + 0.5).floor();
  }

  /// An army of [pool]'s cards that meets [call], or null: a search
  /// through the strongest cards of each theme first, like the server's
  /// (`armies.solve`), which checks every call can be answered; here for
  /// the mockup's calls. Gives up after [budget] steps.
  static List<ArmyCard>? solve(CallToArms call, List<ArmyCard> pool, {int budget = 5000}) {
    final byId = {for (final c in pool) c.id: c};
    final wantedIds = [for (final w in call.wanted) w.card.id];
    if (!wantedIds.every(byId.containsKey)) return null;
    final fixed = [for (final id in wantedIds) byId[id]!];
    final taken = {for (final c in fixed) c.theme};
    final options = <String, List<ArmyCard>>{};
    for (final c in pool.toList()..sort((a, b) => b.stars.compareTo(a.stars))) {
      if (taken.contains(c.theme) || wantedIds.contains(c.id)) continue;
      final cards = options.putIfAbsent(c.theme, () => []);
      if (!cards.any(
        (o) =>
            o.subject == c.subject &&
            o.artist == c.artist &&
            (o.role == CardRole.boss) == (c.role == CardRole.boss),
      )) {
        cards.add(c);
      }
    }
    final themes = options.keys.toList()
      ..sort((a, b) => options[b]![0].stars.compareTo(options[a]![0].stars));
    var steps = 0;
    List<ArmyCard>? search(int i, List<ArmyCard> army, int stars) {
      if (++steps > budget) return null;
      final slots = call.size - army.length;
      if (slots == 0) return call.problems(army).isEmpty ? army : null;
      if (themes.length - i < slots) return null;
      final best = [for (final t in themes.skip(i)) options[t]![0].stars]
        ..sort((a, b) => b.compareTo(a));
      if (stars + best.take(slots).fold(0, (a, b) => a + b) < call.target) return null;
      for (final c in options[themes[i]]!) {
        final found = search(i + 1, [...army, c], stars + c.stars);
        if (found != null || steps > budget) return found;
      }
      return themes.length - i > slots ? search(i + 1, army, stars) : null;
    }

    return search(0, fixed, fixed.fold(0, (sum, c) => sum + c.stars));
  }
}

/// An extra condition of a call to arms, on the characters of the army.
enum ArmyOrderKind {
  manyFaces('many-faces', 'Many faces'),
  manyHands('many-hands', 'Many hands'),
  rival('rival', 'A rival'),
  settleTheScore('settle-the-score', 'Settle the score'),
  kin('kin', 'Kin'),
  artistsHand('artists-hand', "The artist's hand");

  const ArmyOrderKind(this.key, this.label);

  /// Its name in the API.
  final String key;
  final String label;

  static ArmyOrderKind byKey(String key) => values.firstWhere(
    (k) => k.key == key,
    orElse: () => throw FormatException('Unknown order $key.'),
  );
}

/// An order of a call: [count] for "many faces" and "many hands", else the
/// [players] it names (the rivals, the beaten ones, the hero's player or
/// its artist).
class ArmyOrder {
  const ArmyOrder({required this.kind, this.count = 0, this.players = const []});

  final ArmyOrderKind kind;
  final int count;
  final List<String> players;

  /// It counts different players or artists, rather than asking for a card.
  bool get _counts => kind == ArmyOrderKind.manyFaces || kind == ArmyOrderKind.manyHands;

  /// The one of [card] it looks at: the player it portrays or its artist.
  String _who(ArmyCard card) => switch (kind) {
    ArmyOrderKind.manyHands || ArmyOrderKind.artistsHand => card.artist,
    _ => card.subject,
  };

  int _different(List<ArmyCard> cards) => {for (final c in cards) _who(c)}.length;

  /// Whether [card] meets it on its own; never for "many faces" and "many
  /// hands", which take several.
  bool metBy(ArmyCard card) => !_counts && players.contains(_who(card));

  bool met(List<ArmyCard> cards) => _counts ? _different(cards) >= count : cards.any(metBy);

  /// Whether putting a card in an army gets it closer to meeting this:
  /// [army] before, [card] and the [others] it joins after (without the one
  /// it replaces).
  bool helpedBy(ArmyCard card, {required List<ArmyCard> others, required List<ArmyCard> army}) =>
      _counts ? _different([...others, card]) > _different(army) : metBy(card);

  /// What [card] brings to it next to the [others] of its army, e.g. "Kin"
  /// or "New face"; null for nothing.
  String? tagOf(ArmyCard card, {required List<ArmyCard> others}) {
    if (!_counts) return metBy(card) ? kind.label : null;
    if (others.any((c) => _who(c) == _who(card))) return null;
    return kind == ArmyOrderKind.manyFaces ? 'New face' : 'New artist';
  }

  /// How far [cards] got, e.g. "3 of 4 players"; null for an order a single
  /// card meets.
  String? progress(List<ArmyCard> cards) => switch (kind) {
    ArmyOrderKind.manyFaces => '${min(_different(cards), count)} of $count players',
    ArmyOrderKind.manyHands => '${min(_different(cards), count)} of $count artists',
    _ => null,
  };

  /// What it asks for: who counts, then why, with the player the hero
  /// portrays ([heroPlayer]) and its [week]'s number.
  String description({required String heroPlayer, required int week}) => switch (kind) {
    ArmyOrderKind.manyFaces => 'Cards portraying at least $count different players',
    ArmyOrderKind.manyHands => 'Cards drawn by at least $count different artists',
    ArmyOrderKind.rival =>
      "A portrait of ${_either(players)}. They beat $heroPlayer in week $week's Arena.",
    ArmyOrderKind.settleTheScore =>
      "A portrait of ${_either(players)}. $heroPlayer beat them in week $week's Arena.",
    ArmyOrderKind.kin => 'Another portrait of ${_either(players)}',
    ArmyOrderKind.artistsHand => 'A card drawn by ${_either(players)}',
  };
}

String _either(List<String> players) => switch (players) {
  [] => 'nobody',
  [final one] => one,
  [...final rest, final last] => '${rest.join(', ')} or $last',
};

/// A card as an army sees it: by its challenger ([id]), with who it
/// portrays and who drew it, and its [week].
class ArmyCard {
  const ArmyCard({
    required this.id,
    required this.theme,
    required this.role,
    required this.stars,
    required this.subject,
    required this.artist,
    this.week = 0,
  });

  ArmyCard.of(TradingCard card)
    : this(
        id: card.card.id,
        theme: card.theme.name,
        role: card.role,
        stars: card.stars,
        subject: card.card.subject,
        artist: card.card.artist,
        week: card.week,
      );

  /// A card of the album ([AlbumKind.card]), even one you don't have.
  ArmyCard.ofEntry(AlbumEntry entry)
    : this(
        id: entry.id,
        theme: entry.theme!.name,
        role: entry.role!,
        stars: entry.stars!,
        subject: entry.subject!,
        artist: entry.artist!,
        week: entry.week,
      );

  final String id;
  final String theme;
  final CardRole role;
  final int stars;
  final String subject;
  final String artist;

  /// The week of its challenger's world (its last day).
  final int week;
}

/// A rule an army must meet, as [CallToArms.problems] names the unmet ones
/// (an order's by its kind).
enum ArmyRule {
  size('size'),
  week('week'),
  themes('themes'),
  stars('stars'),
  boss('boss'),
  wanted('wanted');

  const ArmyRule(this.key);

  final String key;
}

/// A card a call to arms asks for by name: a challenger of the hero's
/// week.
class WantedCard {
  const WantedCard({
    required this.card,
    required this.role,
    required this.stars,
    required this.rarity,
    required this.theme,
  });

  final CharacterCard card;
  final CardRole role;
  final int stars;
  final CardRarity rarity;
  final DailyTheme theme;
}

/// A crowned hero's call to arms: the army it asks for, the same for every
/// player.
class CallToArms {
  const CallToArms({
    required this.id,
    required this.hero,
    required this.heroStars,
    required this.week,
    required this.size,
    required this.target,
    this.wanted = const [],
    this.orders = const [],
    this.owned = false,
  });

  final String id;
  final CharacterCard hero;

  /// The stars it was crowned with, and its week (its world's last day).
  final int heroStars;
  final int week;

  /// The cards the army takes, one per theme, and the stars they must add
  /// up to at least.
  final int size;
  final int target;
  final List<WantedCard> wanted;
  final List<ArmyOrder> orders;

  /// You have the hero already, other than by answering this call (calls
  /// you answered aren't listed): shown greyed out, no army can be sent.
  final bool owned;

  /// The rules [cards] don't meet as an army, in order: the size, the
  /// hero's [week]'s cards only, one per theme, the star target, a boss, the
  /// wanted cards, then each unmet order (by its kind's key). None: it can
  /// be sent.
  List<String> problems(List<ArmyCard> cards) => armyProblems(
    week: week,
    size: size,
    target: target,
    wanted: [for (final w in wanted) w.card.id],
    orders: orders,
    cards: cards,
  );
}

/// The rules [cards] don't meet as an army, see [CallToArms.problems].
List<String> armyProblems({
  int? week,
  required int size,
  required int target,
  required List<String> wanted,
  required List<ArmyOrder> orders,
  required List<ArmyCard> cards,
}) => [
  if (cards.length != size) ArmyRule.size.key,
  if (week != null && cards.any((c) => c.week != week)) ArmyRule.week.key,
  if ({for (final c in cards) c.theme}.length != cards.length) ArmyRule.themes.key,
  if (cards.fold(0, (sum, c) => sum + c.stars) < target) ArmyRule.stars.key,
  if (!cards.any((c) => c.role == CardRole.boss)) ArmyRule.boss.key,
  if (!wanted.every((id) => cards.any((c) => c.id == id))) ArmyRule.wanted.key,
  for (final o in orders)
    if (!o.met(cards)) o.kind.key,
];

/// What an album entry is: a card of the Trading Post, a crowned hero (a
/// weekly hero or an Arena winner) or a setup drawing. Only cards trade.
enum AlbumKind { card, hero, starter }

/// How a crowned hero was: one of its week's heroes, or one of its Arena's
/// winners.
enum AlbumCrown { week, arena }

/// An entry of the card album ([GameSession.cardAlbum]): every card of
/// every week that reached the Trading Post, its crowned heroes and the
/// setup drawings, each numbered by season (`#season-number`, season 0
/// holding the setup drawings). The ones you don't have show only their
/// number and name.
class AlbumEntry {
  const AlbumEntry({
    required this.season,
    required this.number,
    required this.id,
    required this.kind,
    required this.day,
    required this.week,
    required this.title,
    required this.copies,
    this.holders,
    this.subject,
    this.artist,
    this.theme,
    this.card,
    this.role,
    this.stars,
    this.cardRarity,
    this.rarity,
    this.promptAuthor,
    this.defaultPrompt = false,
    this.boostStars,
    this.arenaStars,
    this.crown,
    this.crownPlace,
    this.arena,
    this.arenaMine,
    this.arenaTotal,
    this.arenaMineTotal,
    this.own = false,
    this.sleeved = false,
  });

  final int season;
  final int number;

  /// Its challenger's, hero's or setup drawing's id, even before you have
  /// one: what a trade asks for ([GameSession.offerTrade]).
  final String id;
  final AlbumKind kind;

  /// The day it was fought (whose theme it has), and the last day of its
  /// week; 0 for a setup drawing.
  final int day;
  final int week;

  final String title;

  /// The player it depicts, and the one who drew it.
  final String? subject;
  final String? artist;
  final DailyTheme? theme;

  /// Your cards of it, or your copies of a hero or setup drawing.
  final int copies;

  /// How many other players could give one in a trade now; only for a card,
  /// and null when unknown.
  final int? holders;

  /// "2 players have it", as far as they could trade it now; null when
  /// unknown.
  String? get holdersText => switch (holders) {
    final n? => textOfHolders(n),
    null => null,
  };

  /// [holdersText] for [holders] players.
  static String textOfHolders(int holders) => switch (holders) {
    0 => 'Nobody has it to trade',
    1 => '1 player has it',
    final n => '$n players have it',
  };

  /// Its drawing, only when you have it.
  final CharacterCard? card;

  /// A card's role, stars and rarity in its world.
  final CardRole? role;
  final int? stars;
  final CardRarity? cardRarity;

  /// A hero's or setup drawing's rarity.
  final Rarity? rarity;

  // Its details, only once you have it.

  /// Who wrote its prompt; [defaultPrompt] when a premade title stood in.
  /// Null for a setup drawing, or when nobody did.
  final String? promptAuthor;
  final bool defaultPrompt;

  /// A card's boost and Arena stars in its world; null for the others.
  final int? boostStars;
  final int? arenaStars;

  /// How a hero was crowned, and its place there; null for the others.
  final AlbumCrown? crown;
  final int? crownPlace;

  /// Its standing in its week's decided Arena: everyone's, and yours by your
  /// votes (null for your own drawing). Both null for a weekly hero, which
  /// isn't in the Arena, and a setup drawing.
  final ArenaStanding? arena;
  final ArenaStanding? arenaMine;

  /// How many challengers each of those rankings holds, for "5 of 14";
  /// null with its standing.
  final int? arenaTotal;
  final int? arenaMineTotal;

  /// Whether you drew it.
  final bool own;

  /// A card you sleeved a copy of, or a hero crowned from a day you
  /// sleeved ([GameSession.sleeveDay]).
  final bool sleeved;

  bool get owned => copies > 0;

  /// Whether its details can be opened: only once you have it.
  bool get opens => owned && card != null;

  /// A card's stars by where they come from, as its fights showed them:
  /// past [Campaign.maxStars], its Arena stars give way first, then its
  /// boost stars. Null for the others.
  ChallengerStars? get starParts {
    final (boostStars, arenaStars) = (this.boostStars, this.arenaStars);
    if (boostStars == null || arenaStars == null) return null;
    return _starParts(boostStars, arenaStars);
  }

  /// Its number in the album, like `#1-12`.
  String get label => '#$season-$number';

  /// Whether its title contains [search], whatever the case and the spaces
  /// around it; any title does for an empty one.
  bool titleMatches(String search) => title.toLowerCase().contains(search.trim().toLowerCase());

  /// The same entry with [number].
  AlbumEntry withNumber(int number) => AlbumEntry(
    season: season,
    number: number,
    id: id,
    kind: kind,
    day: day,
    week: week,
    title: title,
    copies: copies,
    holders: holders,
    subject: subject,
    artist: artist,
    theme: theme,
    card: card,
    role: role,
    stars: stars,
    cardRarity: cardRarity,
    rarity: rarity,
    promptAuthor: promptAuthor,
    defaultPrompt: defaultPrompt,
    boostStars: boostStars,
    arenaStars: arenaStars,
    crown: crown,
    crownPlace: crownPlace,
    arena: arena,
    arenaMine: arenaMine,
    arenaTotal: arenaTotal,
    arenaMineTotal: arenaMineTotal,
    own: own,
    sleeved: sleeved,
  );
}

/// An album day you just sleeved ([GameSession.sleeveDay]): its stars,
/// the trades it withdrew (their card was your last copy), and the album.
class SleevedDay {
  const SleevedDay({
    required this.day,
    required this.stars,
    required this.withdrawn,
    required this.album,
  });

  final int day;
  final int stars;
  final int withdrawn;
  final List<AlbumEntry> album;
}

/// What the album is narrowed down to: the drawings of one player
/// ([subject]), the ones drawn by one ([artist]), or both at once; null for
/// anyone.
class AlbumFilter {
  const AlbumFilter({this.subject, this.artist});

  /// The players' names, like [AlbumEntry.subject] and [AlbumEntry.artist].
  final String? subject;
  final String? artist;

  bool get isEmpty => subject == null && artist == null;

  bool matches(AlbumEntry entry) =>
      (subject == null || entry.subject == subject) && (artist == null || entry.artist == artist);

  AlbumFilter withSubject(String? subject) => AlbumFilter(subject: subject, artist: artist);
  AlbumFilter withArtist(String? artist) => AlbumFilter(subject: subject, artist: artist);
}

/// A day of the album: season 0's setup drawings are one, day 0.
class AlbumDay {
  const AlbumDay({
    required this.season,
    required this.day,
    required this.week,
    required this.theme,
    required this.entries,
    List<AlbumEntry>? shown,
  }) : shown = shown ?? entries;

  final int season;
  final int day;
  final int week;
  final DailyTheme? theme;

  /// In the album's order, lowest-ranked first, the crowned heroes last.
  final List<AlbumEntry> entries;

  /// The [entries] the album's filter and search leave; all of them without
  /// either.
  /// Sleeving the day always goes by all its [entries].
  final List<AlbumEntry> shown;

  /// The album's [entries] by day, the newest first, or the oldest first
  /// if not [newestFirst]; each day's own order stays. Days without an
  /// entry that matches both [filter] and [search] (by its title) are left
  /// out.
  static List<AlbumDay> group(
    List<AlbumEntry> entries, {
    bool newestFirst = true,
    AlbumFilter filter = const AlbumFilter(),
    String search = '',
  }) {
    bool matches(AlbumEntry entry) => filter.matches(entry) && entry.titleMatches(search);
    final days = <(int, int), List<AlbumEntry>>{};
    for (final entry in entries) {
      days.putIfAbsent((entry.season, entry.day), () => []).add(entry);
    }
    final result = [
      for (final MapEntry(key: (season, day), value: of) in days.entries)
        if (of.any(matches))
          AlbumDay(
            season: season,
            day: day,
            week: of.first.week,
            theme: of.map((e) => e.theme).nonNulls.firstOrNull,
            entries: List.unmodifiable(of),
            shown: List.unmodifiable(of.where(matches)),
          ),
    ]..sort((a, b) => a.season != b.season ? a.season.compareTo(b.season) : a.day.compareTo(b.day));
    return newestFirst ? result.reversed.toList() : result;
  }

  // Sleeving it ([GameSession.sleeveDay]): once you have every one of its
  // cards and own every hero crowned from it, you can sleeve it, once, for
  // [TradingPost.sleeveStars] stars.

  /// Its cards, whether you have them or not, and its crowned heroes.
  Iterable<AlbumEntry> get cards => entries.where((e) => e.kind == AlbumKind.card);
  Iterable<AlbumEntry> get heroes => entries.where((e) => e.kind == AlbumKind.hero);

  /// You have every one of its cards and crowned heroes.
  bool get complete => cards.isNotEmpty && entries.every((e) => e.owned);

  /// You sleeved it.
  bool get sleeved => cards.any((c) => c.sleeved);

  /// You can sleeve it now.
  bool get sleevable => complete && !sleeved;

  /// How many of your trades on [board] sleeving it withdraws: one for each
  /// of its cards whose every copy you have is up in a trade.
  int tradesWithdrawn(TradeBoard board) {
    final ids = {for (final e in cards) e.id};
    final up = board.upForTrade;
    final copies = <String, List<TradingCard>>{};
    for (final card in board.cards) {
      if (ids.contains(card.card.id) && !card.sleeved) {
        copies.putIfAbsent(card.card.id, () => []).add(card);
      }
    }
    return copies.values.where((cs) => cs.every((c) => up.contains(c.id))).length;
  }
}
