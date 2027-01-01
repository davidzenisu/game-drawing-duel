import 'dart:math';
import 'package:flutter/foundation.dart';

import '../game/game_session.dart';
import '../game/rules/achievements.dart';
import '../game/rules/campaign.dart';
import '../game/rules/christmas.dart';
import '../game/rules/content.dart';
import '../game/rules/content_csv.dart';
import '../game/rules/daily_loop.dart';
import '../game/rules/gacha.dart';
import '../game/rules/models.dart';
import '../game/rules/moderation.dart';
import '../game/rules/progress.dart';
import '../game/rules/season_recap.dart';
import '../game/rules/seasons.dart';
import '../game/rules/setup_plan.dart';
import '../game/rules/themes.dart';
import '../game/rules/trading_post.dart';
import '../game/rules/upgrades.dart';
import 'bot_artist.dart';
import 'demo_days.dart';

/// The mockup of the game for demos and PR previews: everything happens in
/// memory within a single session. Your friends are sample data
/// ([DemoDays]), not a simulation: only your own actions change the game,
/// under the shared rules (stars, gacha, upgrades).
class MockGameSession extends GameSession {
  /// [launchDate] fixes the calendar day of day 1, which sets the themes;
  /// by default it's the day the game launches.
  /// [bots] draws the friends' characters.
  MockGameSession({int? seed, this.launchDate, BotArtist? bots})
    : _random = Random(seed),
      _bots = bots ?? BotArtist(seed ?? DateTime.now().microsecondsSinceEpoch),
      _gacha = GachaMachine(random: Random(seed));

  final DateTime? launchDate;

  /// The canned days of the running game.
  DemoDays? _demo;
  DemoDays get _days => _demo!;

  /// The Monday a week ago when starting on day 8, two weeks ago on day 15,
  /// see [startOnDayEight] and [startOnDayFifteen].
  DateTime? _jumpLaunch;

  /// The first of the Christmas days you started, see [startChristmas].
  int? _christmasFrom;

  /// A few of the Christmas hints the API keeps in its database.
  static const _christmasHints = [
    ("a challenger who still hasn't bought a single present", 'Last-Minute Gift Hunter'),
    ('a challenger untangling the fairy lights', 'Untangler of the Fairy Lights'),
    ('a challenger who ate every cookie meant for Santa', 'The Cookie Plate Bandit'),
    ('a challenger wearing the ugliest Christmas sweater', 'Baron of the Itchy Sweater'),
    ('a challenger who wraps presents terribly', 'Sticky Tape Sorcerer'),
    ("a challenger hauling a tree that won't fit through the door", 'Bearer of the Oversized Tree'),
  ];

  /// A few of the prompt hints the API keeps in its database, per theme:
  /// each a description and the premade title that comes with it.
  static const _hints = {
    DailyTheme.forest: [
      ('a challenger lost on the way to work', 'Druid of the Delayed 7:42'),
      ('a challenger who walks the dog at dawn', 'Ranger of the Dog Park'),
    ],
    DailyTheme.beach: [
      ('a challenger doing laps at the public pool', 'Lifeguard of the Kiddie Pool'),
      ('a challenger planning a holiday in spreadsheets', 'Towel Warlord of Sunbed Row'),
    ],
    DailyTheme.volcano: [
      ('a challenger who can take the heat in the sauna', 'Lord of the Top Sauna Bench'),
      ('a challenger who burns dinner every night', 'Smoke Alarm Summoner'),
    ],
    DailyTheme.snow: [
      ("a challenger who can't decide on an ice cream flavour", 'Brain-Freeze Champion'),
      ('a challenger scraping ice off the windshield', 'Windshield Scraper Knight'),
    ],
    DailyTheme.jungle: [
      ('a challenger who gets lost in the club', 'Explorer of the Sticky Floor'),
      ('a challenger ruling the dance floor', 'Dancer in the Dry-Ice Mist'),
    ],
    DailyTheme.space: [
      ('a challenger lost in a furniture store maze', 'Navigator of the Showroom Maze'),
      ('a challenger fixing their washing machine', 'Astronaut of the Endless Spin'),
    ],
    DailyTheme.castle: [
      ('a challenger who rules from the couch', 'The Nap Emperor'),
      ('a challenger hosting Sunday brunch', 'Baron of the Brunch Table'),
    ],
    DailyTheme.sunken: [
      ('a challenger who forgot their umbrella', 'Umbrella-less Sea Wanderer'),
      ('a challenger splashing through puddles', 'Puddle Kraken'),
    ],
    DailyTheme.bazaar: [
      ('a challenger queueing at the supermarket', 'Sultan of the Express Lane'),
      ('a challenger hunting bargains at a flea market', 'Flea Market Treasure Hunter'),
    ],
    DailyTheme.swamp: [
      ('a challenger feeding their sourdough starter', 'Keeper of the Sourdough Beast'),
      ('a challenger stuck in a meeting that never ends', 'Sinker in the Meeting Bog'),
    ],
    DailyTheme.temple: [
      ('a challenger cramming for an exam', 'Scholar of the All-Nighter'),
      ('a challenger at the pub quiz', 'Oracle of the Pub Quiz'),
    ],
    DailyTheme.frontier: [
      ('a challenger arguing over splitting the bill', 'Duelist of the Split Bill'),
      ('a challenger chasing the last bus home', 'Rider of the Last Night Bus'),
    ],
    DailyTheme.sky: [
      ('a challenger who always wants the window seat', 'Claimant of the Window Seat'),
      ('a challenger flying a kite', 'Kite Lord of the Windy Hill'),
    ],
    DailyTheme.candy: [
      ('a challenger raiding the fridge at midnight', 'Midnight Snack Marauder'),
      ('a challenger licking the mixing bowl', 'Licker of the Mixing Bowl'),
    ],
  };

  /// A few of the starter prompts the API keeps in its database, per setup
  /// prompt type.
  static const _setupHints = {
    SetupPrompt.basic: ['Them by day', 'Them on their way to work', 'Them at their favourite spot'],
    SetupPrompt.alter: ['Them by night', 'Them on holiday', 'Them as a kid'],
    SetupPrompt.knight: [
      "What they'd defend at all costs",
      'Their loyal companion',
      'Their sworn rival',
    ],
    SetupPrompt.mage: [
      'Their hidden talent',
      'The spell they wish they could cast',
      'Their lucky charm',
    ],
    SetupPrompt.rogue: [
      'Their guilty pleasure',
      "What they'd steal if no one was looking",
      'Their worst habit',
    ],
    SetupPrompt.hero: ['Their proudest moment', 'Their biggest win', 'The time they were brave'],
    SetupPrompt.legend: [
      "How they'll be remembered",
      'Their statue in the town square',
      'Them as the final boss',
    ],
  };

  static const suggestedNames = [
    'Alex',
    'Sam',
    'Robin',
    'Kim',
    'Charlie',
    'Jo',
    'Mika',
    'Toni',
    'Lou',
    'Nico',
  ];

  final Random _random;
  final BotArtist _bots;
  GachaMachine _gacha;

  @override
  List<String> get suggestedPlayerNames => suggestedNames;

  @override
  GachaStatus get gachaStatus => _gacha.status;

  /// Like online: the latest finale's hero, and the setup legend portraying
  /// the same player (none for a finale that crowned more).
  @override
  Set<String> get rateUp => switch (_weeklyHeroes) {
    [final hero] => {
      hero.card.id,
      for (final card in _pool)
        if (card.day == 0 && card.rarity == Rarity.legend && card.subject == hero.card.subject)
          card.id,
    },
    final heroes => {for (final hero in heroes) hero.card.id},
  };

  @override
  bool get isMockup => true;

  @override
  String? get signInProblem => null;

  @override
  String? get loadProblem => null;

  /// The mockup has nothing to load.
  @override
  Future<void> retryLoading() async {}

  /// The mockup's signup screen offers a pretend social login instead.
  @override
  String get suggestedFirstName => '';

  /// The mockup starts at the signup, there is nothing to sign in to.
  @override
  Future<void> signIn() async {}

  @override
  Future<void> signOut() =>
      Future.error(UnsupportedError('The mockup has no account to sign out of.'));

  @override
  Future<void> deleteAccount() =>
      Future.error(UnsupportedError('The mockup has no account to delete.'));

  /// The mockup shows every intro once per session.
  final Set<String> _tutorialsSeen = {};

  @override
  Set<String> get tutorialsSeen => _tutorialsSeen;

  @override
  Future<void> markTutorialSeen(String key) async {
    if (_tutorialsSeen.add(key)) notifyListeners();
  }

  GamePhase _phase = GamePhase.signup;
  @override
  GamePhase get phase => _phase;

  Player? _you;
  @override
  Player get you => _you!;

  String? _accountName;
  @override
  String get accountName => _accountName!;

  @override
  Future<void> rename(String firstName) async {
    _accountName = firstName.trim();
    // Not on a server yet: you go by your account's name.
    if (_server == null) _you = Player(id: 'you', name: _accountName!, isYou: true);
    notifyListeners();
  }

  ServerSession? _server;
  @override
  ServerSession get server => _server!;

  List<DrawingAssignment> _assignments = const [];
  @override
  List<DrawingAssignment> get assignments => _assignments;
  final Map<String, CharacterCard> _setupDrawings = {};

  final List<CharacterCard> _pool = [];
  @override
  List<CharacterCard> get pool => List.unmodifiable(_pool);

  final Map<String, OwnedCard> _owned = {};

  int _tickets = 0;

  @override
  int get stars => _stars;
  int _stars = 0;
  @override
  int get tickets => _tickets;

  int _day = 0;
  @override
  int get day => _day;
  DailyTheme _theme = DailyTheme.forest;
  @override
  DailyTheme get theme => _theme;

  // Signup ------------------------------------------------------------------

  /// Never asked: the mockup has no account.
  @override
  Future<void> acceptTerms() async {}

  @override
  Future<void> signUp(String firstName) async {
    _accountName = firstName.trim();
    _you = Player(id: 'you', name: _accountName!, isYou: true);
    _setPhase(GamePhase.server);
  }

  /// Signs up, creates a regular server with five friends and jumps to day
  /// 8, the Monday of this week: last week's ranking, weekly heroes and win
  /// rates are in place.
  @override
  Future<void> startOnDayEight(String firstName) => _startOn(8, firstName);

  /// Like [startOnDayEight], two weeks on: the Monday of the third week, the
  /// first Arena decided and week 0's campaign world open.
  @override
  Future<void> startOnDayFifteen(String firstName) => _startOn(15, firstName);

  /// Like [startOnDayFifteen], a week on: the Monday of the fourth week, the
  /// second Arena decided, weeks 1 and 2's campaign worlds open, and the
  /// Trading Post open with week 0's cards and today's pack to open.
  @override
  Future<void> startOnDayTwentyTwo(String firstName) => _startOn(22, firstName);

  /// Like [startOnDayTwentyTwo], four weeks on: the Monday of week 7, season
  /// 2's first day, with season 2's themes.
  @override
  Future<void> startOnSeasonTwo(String firstName) => _startOn(50, firstName);

  /// Signs up, creates a regular server with five friends and plays it to
  /// [target], a Monday ([target] - 1 a multiple of 7).
  Future<void> _startOn(int target, String firstName) async {
    await signUp(firstName);
    await createServer(suggestedNames.where((name) => name != you.name).take(5).toList());
    server.joined.addAll(server.players.map((p) => p.id));
    await startSetup();
    for (final assignment in assignments) {
      await submitSetupDrawing(assignment, _bots.doodle(assignment.prompt.label), _bots.title());
    }
    final now = (launchDate ?? DateTime.now()).toUtc();
    final weeks = (target - 1) ~/ 7;
    _jumpLaunch = DateTime.utc(
      now.year,
      now.month,
      now.day - (now.weekday - DateTime.monday) - 7 * weeks,
      12,
    );
    await launch();
    while (day < target) {
      // Yesterday's challenger is drawn, so today's boosts are on.
      if (day == target - 1) await submitChallenger(_bots.doodle('challenger'));
      // Sunday's fighters, your rarest character and a basic one, rest on
      // Monday: one is back tomorrow, the other a few days later.
      if (day == target - 1 && fightChallenger != null && availableFighters.isNotEmpty) {
        // The rarest and the plainest of two players, as far apart as can be.
        final ready = availableFighters;
        var pair = [ready.first];
        var gap = -1;
        for (final rare in ready) {
          for (final plain in ready) {
            final apart = rare.card.rarity.stars - plain.card.rarity.stars;
            if (rare.card.subject != plain.card.subject && apart > gap) {
              (pair, gap) = ([rare, plain], apart);
            }
          }
        }
        await submitFighters(pair);
      }
      await advanceDay();
    }
  }

  // Server creation / join ----------------------------------------------------

  /// The phase of the server you're on while you look at creating or joining
  /// another one ([addServer]). The mockup plays one server at a time:
  /// creating or joining another one throws the one you're on away.
  GamePhase? _parkedPhase;

  @override
  List<ServerSummary> get myServers => [
    if (_server case final server?)
      ServerSummary(
        code: server.code,
        phase: switch (_parkedPhase ?? _phase) {
          GamePhase.lobby => ServerPhase.lobby,
          GamePhase.setup => ServerPhase.setup,
          _ => sessionOver ? ServerPhase.finished : ServerPhase.running,
        },
        playerCount: server.players.length,
        isSpeed: server.isSpeed,
        isTest: server.isTest,
      ),
  ];

  @override
  String? get returnServerCode => _parkedPhase == null ? null : _server?.code;

  @override
  Future<void> addServer() async {
    _parkedPhase = _phase;
    _setPhase(GamePhase.server);
  }

  @override
  Future<void> switchServer(String code) async {
    final back = _parkedPhase;
    if (back == null || code != _server?.code) {
      throw UnsupportedError('The mockup plays one server at a time.');
    }
    _parkedPhase = null;
    _setPhase(back);
  }

  /// Throws away the server you were on before creating or joining another.
  Future<void> _dropParked() async {
    if (_parkedPhase == null) return;
    _parkedPhase = null;
    await cancelServer();
  }

  /// Creates a server with a prepopulated roster; the creator is the admin.
  @override
  Future<void> createServer(
    List<String> otherNames, {
    String? yourName,
    bool isTest = false,
    bool speed = false,
  }) async {
    await _dropParked();
    final name = yourName?.trim() ?? '';
    _you = Player(id: 'you', name: name.isEmpty ? accountName : name, isYou: true);
    final players = [
      you,
      for (final (i, name) in otherNames.indexed) Player(id: 'p$i', name: name.trim()),
    ];
    _server = ServerSession(
      code: _newCode(),
      players: players,
      isAdmin: true,
      joined: {you.id},
      isTest: isTest,
      isSpeed: speed,
    );
    _setPhase(GamePhase.lobby);
  }

  /// Looks up a (simulated) server by its 6-digit code and returns its roster
  /// so the joining player can claim a seat.
  @override
  Future<ServerSession> previewServer(String code) async {
    final rng = Random(int.parse(code));
    final names = [...suggestedNames]..shuffle(rng);
    final count =
        SetupPlan.minPlayers + rng.nextInt(SetupPlan.maxPlayers - SetupPlan.minPlayers + 1);
    final roster = [for (var i = 0; i < count; i++) Player(id: 'p$i', name: names[i])];
    // The admin usually knows your name already.
    final seat = 1 + rng.nextInt(count - 1);
    roster[seat] = Player(id: 'p$seat', name: accountName);
    // Everyone listed before your seat is assumed to have joined already.
    final joined = {for (final p in roster.take(seat)) p.id};
    return ServerSession(code: code, players: roster, isAdmin: false, joined: joined);
  }

  @override
  Future<void> joinServer(ServerSession server, Player seat) async {
    if (server.joined.contains(seat.id)) throw StateError('This seat is taken');
    await _dropParked();
    _you = seat.copyWith(isYou: true);
    final players = [for (final p in server.players) p.id == seat.id ? you : p];
    _server = ServerSession(
      code: server.code,
      players: players,
      isAdmin: false,
      joined: {...server.joined, you.id},
    );
    _setPhase(GamePhase.lobby);
  }

  @override
  Duration get refreshInterval => const Duration(milliseconds: 900);

  /// The simulated friends join one at a time; when you joined someone
  /// else's server, its simulated admin starts once everyone is there.
  /// During the setup, they finish their drawings one at a time.
  @override
  Future<void> refreshServer() async {
    if (_phase == GamePhase.setup) return _finishNextBot();
    if (_phase != GamePhase.lobby) return;
    final next = server.players.where((p) => !server.joined.contains(p.id)).firstOrNull;
    if (next != null) {
      server.joined.add(next.id);
      notifyListeners();
    }
    if (!server.isAdmin && server.everyoneJoined) await startSetup();
  }

  /// Nobody else cancels in the mockup.
  @override
  String? get serverNotice => null;

  /// Throws away the whole game, as on the API.
  @override
  Future<void> cancelServer() async {
    _server = null;
    _demo = null;
    _jumpLaunch = null;
    _christmasFrom = null;
    _assignments = const [];
    _setupDrawings.clear();
    _pool.clear();
    _owned.clear();
    _tickets = 0;
    _stars = 0;
    _seenRecaps.clear();
    _day = 0;
    _theme = DailyTheme.forest;
    _gacha = GachaMachine(random: _random);
    _standardRateUp = null;
    _yourPrompts.clear();
    _yourChallengers.clear();
    _challengerRetries.clear();
    _yourFights.clear();
    _oneMore.clear();
    _accepted.clear();
    _collectedChallengers.clear();
    _collectedAchievements.clear();
    _yourBoosts.clear();
    _weeklyHeroes = const [];
    _arenaWinners = const [];
    _latestArena = null;
    _arenaVotes.clear();
    _arenaRewarded.clear();
    _crowned.clear();
    _campaignWorlds.clear();
    _campaignProgress.clear();
    _tradingCards.clear();
    _sleevedDays.clear();
    _openedPacks.clear();
    _openedMedalPacks.clear();
    _worldRanks.clear();
    _worldArenas.clear();
    _worldCrowns.clear();
    _sharedHeroId = null;
    _friendsShared.clear();
    _hurrySentTo = null;
    _hurryMessage = null;
    _setPhase(GamePhase.server);
  }

  String _newCode() => List.generate(6, (_) => _random.nextInt(10)).join();

  // Initial drawing setup -----------------------------------------------------

  @override
  Future<void> startSetup() async {
    _assignments = _assignmentsOf(you);
    _setPhase(GamePhase.setup);
  }

  /// The setup assignments of [artist], one of the [ServerSession.artists].
  List<DrawingAssignment> _assignmentsOf(Player artist) {
    final players = server.players;
    final index = players.indexWhere((p) => p.id == artist.id);
    final planned = server.isTest
        ? SetupPlan.testAssignmentsFor(players, index, _random)
        : server.isSpeed
        ? SetupPlan.speedAssignmentsFor(players, index)
        : SetupPlan.assignmentsFor(players, index);
    return [
      for (final a in planned)
        switch ([
          for (final h in _setupContent)
            if (h.prompt == a.prompt) h,
        ]) {
          final hints when hints.isNotEmpty => a.withHint(
            hints[_random.nextInt(hints.length)].text,
          ),
          _ => a,
        },
    ];
  }

  @override
  CharacterCard? setupDrawing(DrawingAssignment assignment) => _setupDrawings[assignment.id];

  @override
  Future<void> submitSetupDrawing(DrawingAssignment assignment, Sketch sketch, String title) async {
    _setupDrawings[assignment.id] = CharacterCard(
      id: assignment.id,
      subject: assignment.subject.name,
      title: title,
      rarity: assignment.prompt.rarity,
      prompt: assignment.prompt.label,
      artist: you.name,
      sketch: sketch,
    );
    notifyListeners();
  }

  void _finishNextBot() {
    final next = server.artists
        .where((p) => !p.isYou && !server.setupDone.contains(p.id))
        .firstOrNull;
    if (next == null) return;
    server.setupDone.add(next.id);
    notifyListeners();
  }

  /// The demo's own calendar: its days move on by hand, away from today's.
  @override
  DateTime dateOf(int day) => _days.dateOf(day);

  /// Fills the pool with your drawings and your friends' and starts day 1,
  /// on [launchDate] or today.
  @override
  Future<void> launch() async {
    _demo = DemoDays(
      players: server.players,
      launchedOn: (_jumpLaunch ?? launchDate ?? DateTime.now()).toUtc(),
      bots: _bots,
      speed: server.isSpeed,
    );
    server.setupDone.addAll(server.artists.map((p) => p.id));
    for (final artist in server.artists) {
      if (artist.isYou) continue;
      for (final assignment in _assignmentsOf(artist)) {
        _pool.add(
          CharacterCard(
            id: assignment.id,
            subject: assignment.subject.name,
            title: _bots.title(),
            rarity: assignment.prompt.rarity,
            prompt: assignment.prompt.label,
            artist: artist.name,
            sketch: _bots.doodle(assignment.prompt.label),
          ),
        );
      }
    }
    _pool.addAll(_setupDrawings.values);
    for (final card in _setupDrawings.values) {
      // In speed mode, artists own only their basic drawing.
      if (!server.isSpeed || card.rarity == Rarity.basic) _owned[card.id] = OwnedCard(card);
    }
    _tickets += GachaMachine.launchBonus;
    // A gift waits on the notification board, to try it.
    _gifts.add(
      Gift(
        id: 'demo-gift-welcome',
        message: 'Welcome to Drawing Duel! A few pulls on the house.',
        pulls: 3,
        sentAt: DateTime.now(),
      ),
    );
    _startDay();
    _setPhase(GamePhase.daily);
  }

  final List<Gift> _gifts = [];

  @override
  List<Gift> get gifts => List.unmodifiable(_gifts);

  @override
  Future<void> acceptGift(Gift gift) async {
    if (!_gifts.any((g) => g.id == gift.id)) return;
    _gifts.removeWhere((g) => g.id == gift.id);
    _tickets += gift.pulls;
    _stars += gift.stars;
    notifyListeners();
  }

  /// The feedback boards, by server code, kept for the whole session. A
  /// board starts with two of your friends' suggestions, one you can
  /// upvote, one they upvoted already and commented on.
  final Map<String, List<_MockSuggestion>> _boards = {};

  List<_MockSuggestion> get _board => _boardOf(server.code);

  /// Another server, which you're not on, to try a server admin's view of its
  /// feedback board ([boardServers]).
  static const _otherServer = GiftServer(
    code: 'DEMO',
    speed: false,
    launched: true,
    players: [
      (position: 0, name: 'Nora', joined: true),
      (position: 1, name: 'Ben', joined: true),
      (position: 2, name: 'Lia', joined: true),
      (position: 3, name: 'Theo', joined: true),
      (position: 4, name: 'Ida', joined: true),
    ],
  );

  @override
  Future<List<GiftServer>> boardServers() async => [...await giftServers(), _otherServer];

  List<_MockSuggestion> _boardOf(String code) => _boards.putIfAbsent(code, () {
    final friends = code == _otherServer.code
        ? [for (final p in _otherServer.players) p.name]
        : [
            for (final p in server.players)
              if (!p.isYou) p.name,
          ];
    final now = DateTime.now();
    return [
      _MockSuggestion(
        id: '$code-suggestion-1',
        kind: SuggestionKind.idea,
        title: 'A dark mode for the canvas',
        description:
            'Drawing at night on the bright cardboard hurts the eyes. A darker canvas would help.',
        author: friends.first,
        createdAt: now.subtract(const Duration(days: 2)),
        voters: {friends.last},
        comments: [
          _MockComment(
            id: '$code-comment-1',
            author: friends.last,
            text: 'Yes please! Maybe the colors could stay the same, just on a dark background.',
            createdAt: now.subtract(const Duration(days: 1)),
          ),
        ],
      ),
      _MockSuggestion(
        id: '$code-suggestion-2',
        kind: SuggestionKind.bug,
        title: 'Undo removes two strokes',
        description: 'Sometimes one tap on undo takes away the last two strokes instead of one.',
        author: friends.last,
        createdAt: now.subtract(const Duration(hours: 5)),
      )..status = SuggestionStatus.inProgress,
    ];
  });

  /// [suggestion] on its board.
  _MockSuggestion _find(Suggestion suggestion) =>
      _boardOf(suggestion.serverCode).firstWhere((s) => s.id == suggestion.id);

  Suggestion _suggestion(_MockSuggestion s, String serverCode) => Suggestion(
    id: s.id,
    serverCode: serverCode,
    kind: s.kind,
    title: s.title,
    description: s.description,
    author: s.author,
    createdAt: s.createdAt,
    votes: s.voters.length,
    voted: s.voters.contains(_yourName),
    yours: s.author == _yourName,
    // Like a server admin's, see [canManageServers].
    removable: s.author == _yourName || canManageServers,
    status: s.status,
    comments: s.comments.length,
  );

  SuggestionComment _comment(_MockComment c) => SuggestionComment(
    id: c.id,
    author: c.author,
    text: c.text,
    createdAt: c.createdAt,
    yours: c.author == _yourName,
    // Like a server admin's, see [canManageServers].
    removable: c.author == _yourName || canManageServers,
    byAdmin: c.byAdmin,
    reportable: c.author != _yourName,
  );

  /// The comments made in this session, numbered for their ids.
  int _commentsMade = 0;

  @override
  Future<List<SuggestionComment>> suggestionComments(Suggestion suggestion) async => [
    for (final c in _find(suggestion).comments) _comment(c),
  ];

  @override
  Future<SuggestionComment> commentOn(Suggestion suggestion, String text) async {
    final s = _find(suggestion);
    if (text.trim().isEmpty) throw ArgumentError('A comment needs some text.');
    if (!s.status.active) throw StateError('This suggestion takes no more comments.');
    final comment = _MockComment(
      id: '${s.id}-comment-${++_commentsMade}',
      author: _yourName,
      text: text.trim(),
      createdAt: DateTime.now(),
      byAdmin: canManageServers,
    );
    s.comments.add(comment);
    return _comment(comment);
  }

  @override
  Future<void> removeComment(Suggestion suggestion, SuggestionComment comment) async {
    final s = _find(suggestion);
    final c = s.comments.firstWhere((c) => c.id == comment.id);
    if (!_comment(c).removable) {
      throw ArgumentError('Only its author or a server admin can remove it.');
    }
    s.comments.remove(c);
  }

  /// Your name on the board: one per server, like the friends'.
  String get _yourName => server.players.firstWhere((p) => p.isYou).name;

  @override
  Future<List<Suggestion>> suggestions({String? serverCode}) async {
    final code = serverCode ?? server.code;
    final board = [..._boardOf(code)]
      ..sort((a, b) {
        final votes = b.voters.length.compareTo(a.voters.length);
        return votes != 0 ? votes : b.createdAt.compareTo(a.createdAt);
      });
    final hidden = {
      for (final p in server.players)
        if (_moderation.blocked.contains(p.id)) p.name,
    };
    return [
      for (final s in board)
        if (code != server.code || !hidden.contains(s.author)) _suggestion(s, code),
    ];
  }

  /// Who you blocked; the mockup has no admins to report to.
  Moderation _moderation = const Moderation();

  @override
  Moderation get moderation => _moderation;

  @override
  Future<void> refreshModeration() async {}

  @override
  Future<void> setBlocked(Player player, {required bool blocked}) async {
    _moderation = Moderation(
      blocked: blocked
          ? {..._moderation.blocked, player.id}
          : _moderation.blocked.difference({player.id}),
    );
    notifyListeners();
  }

  @override
  Future<void> report(ReportTarget target, {String reason = ''}) async {}

  @override
  Future<Suggestion> suggest({
    required SuggestionKind kind,
    required String title,
    required String description,
  }) async {
    if (title.trim().isEmpty || description.trim().isEmpty) {
      throw ArgumentError('A suggestion needs a title and a description.');
    }
    final suggestion = _MockSuggestion(
      id: '${server.code}-suggestion-${_board.length + 1}',
      kind: kind,
      title: title.trim(),
      description: description.trim(),
      author: _yourName,
      createdAt: DateTime.now(),
    );
    _board.add(suggestion);
    return _suggestion(suggestion, server.code);
  }

  @override
  Future<void> removeSuggestion(Suggestion suggestion) async {
    final s = _find(suggestion);
    if (!_suggestion(s, suggestion.serverCode).removable) {
      throw ArgumentError('Only its author or a server admin can remove it.');
    }
    _boardOf(suggestion.serverCode).remove(s);
  }

  @override
  Future<Suggestion> setSuggestionStatus(Suggestion suggestion, SuggestionStatus status) async {
    final s = _find(suggestion);
    if (!SuggestionStatus.settable.contains(status)) {
      throw ArgumentError('Done is up to its author.');
    }
    if (s.status == SuggestionStatus.done) throw StateError('This suggestion is done already.');
    s.status = status;
    return _suggestion(s, suggestion.serverCode);
  }

  /// Like the backend: done, and its author gets a pull as a gift.
  @override
  Future<Suggestion> confirmFixed(Suggestion suggestion) async {
    final s = _find(suggestion);
    if (!_suggestion(s, suggestion.serverCode).confirmable) {
      throw StateError("This suggestion isn't yours in review.");
    }
    s.status = SuggestionStatus.done;
    _gifts.add(
      Gift(
        id: 'gift-fixed-${s.id}',
        message: '${s.title} has been fixed. Thank you for reporting it.',
        pulls: 1,
        sentAt: DateTime.now(),
      ),
    );
    notifyListeners();
    return _suggestion(s, suggestion.serverCode);
  }

  @override
  Future<Suggestion> voteOn(Suggestion suggestion, {required bool up}) async {
    final s = _find(suggestion);
    if (up && s.author == _yourName) throw ArgumentError("You can't upvote your own suggestion.");
    up ? s.voters.add(_yourName) : s.voters.remove(_yourName);
    return _suggestion(s, suggestion.serverCode);
  }

  /// The mockup has no accounts, so you can try the gift form: it lists
  /// this server, and a gift that reaches you lands on your board. Tests can
  /// make you a regular player.
  @override
  bool get canManageServers => admin;

  @visibleForTesting
  bool admin = true;

  @override
  Future<List<GiftServer>> giftServers() async => [
    if (_server case final server?)
      GiftServer(
        code: server.code,
        speed: server.isSpeed,
        launched: phase == GamePhase.daily,
        players: [
          for (final (i, p) in server.players.indexed)
            (position: i, name: p.name, joined: server.joined.contains(p.id)),
        ],
      ),
  ];

  /// The setup drawings, then each day's challengers up to today: the
  /// friends' and yours, if you drew one.
  @override
  Future<List<AdminDrawing>> serverDrawings(String serverCode) async {
    if (serverCode != _server?.code) throw ArgumentError('No server with this code.');
    return [for (final card in _allDrawings) _adminDrawing(card)];
  }

  List<CharacterCard> get _allDrawings {
    final seen = <String>{};
    return [
      for (final card in _pool)
        if (card.day == 0 && seen.add(card.id)) card,
      for (var day = 1; day <= _day; day++)
        if (_drawnOn(day)) ...[
          for (var slot = 0; slot < DemoDays.slots; slot++)
            if (_challenger(day, slot) case final card when seen.add(card.id)) card,
          if (_yourChallengers[day] case final card? when seen.add(card.id)) card,
        ],
    ];
  }

  AdminDrawing _adminDrawing(CharacterCard card) => AdminDrawing(
    id: card.id,
    day: card.day == 0 ? null : card.day,
    date: card.day == 0 ? null : (server.isSpeed ? _days.dateOf(1) : _days.dateOf(card.day)),
    artist: card.artist,
    subject: card.subject,
    title: card.title,
    rarity: card.rarity,
  );

  /// The mockup's drawings with what it knows of them: no boosts, fights or
  /// heroes, which it doesn't keep per drawing.
  @override
  Future<DrawingExport> drawingExport(String serverCode) async {
    final drawings = await serverDrawings(serverCode);
    final players = [
      for (final (i, p) in server.players.indexed) {'position': i, 'name': p.name},
    ];
    Map<String, Object?> player(String name) =>
        players.firstWhere((p) => p['name'] == name, orElse: () => {'position': -1, 'name': name});
    final cards = {for (final card in _allDrawings) card.id: card};
    String date(DateTime? date) => date == null ? '' : date.toIso8601String().substring(0, 10);
    return DrawingExport({
      'code': server.code,
      'mode': server.isSpeed ? 'speed' : 'regular',
      'is_test': false,
      'created_at': _days.dateOf(1).toIso8601String(),
      'launched_at': _days.dateOf(1).toIso8601String(),
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'players': players,
      'trophies': const <Object?>[],
      'drawings': [
        for (final d in drawings)
          {
            'id': d.id,
            'title': d.title,
            'rarity': d.rarity.name,
            'prompt': d.day == null
                ? SetupPrompt.values
                      .firstWhere(
                        (p) => p.label == cards[d.id]!.prompt,
                        orElse: () => SetupPrompt.basic,
                      )
                      .name
                : 'challenger',
            'day': d.day,
            'date': d.date == null ? null : date(d.date),
            'created_at': (d.date ?? _days.dateOf(1)).toIso8601String(),
            'artist': player(d.artist),
            'subject': player(d.subject),
            'theme': cards[d.id]!.theme?.name,
            'hint': null,
            'prompt_author': switch (cards[d.id]!.promptAuthor) {
              final String name => player(name),
              _ => null,
            },
            'premade_prompt': d.day != null && cards[d.id]!.promptAuthor == null,
            'boosts': const <Object?>[],
            'weekly_hero': null,
            'arena_votes': const <Object?>[],
            'arena_hero': null,
          },
      ],
    });
  }

  @override
  Future<Sketch> drawingSketch(String id) async => _allDrawings
      .firstWhere((c) => c.id == id, orElse: () => throw ArgumentError('No such drawing.'))
      .sketch;

  @override
  Future<int> sendGift({
    required String message,
    required int pulls,
    int stars = 0,
    String? serverCode,
    List<int>? positions,
  }) async {
    final server = _server;
    if (server == null) throw StateError('No server to send it to.');
    if (serverCode != null && serverCode != server.code) {
      throw ArgumentError('No server with this code.');
    }
    final recipients = positions ?? [for (var i = 0; i < server.players.length; i++) i];
    if (recipients.isEmpty) throw ArgumentError('Pick at least one player.');
    if (recipients.contains(server.players.indexWhere((p) => p.isYou))) {
      _gifts.add(
        Gift(
          id: 'gift-${_gifts.length}-${DateTime.now().microsecondsSinceEpoch}',
          message: message,
          pulls: pulls,
          stars: stars,
          sentAt: DateTime.now(),
        ),
      );
      notifyListeners();
    }
    return recipients.length;
  }

  // Daily routine ---------------------------------------------------------------

  /// What you did, by day: your prompts, challengers, boosts and fights.
  final Map<int, ChallengerPrompt> _yourPrompts = {};
  final Map<int, CharacterCard> _yourChallengers = {};
  final Map<int, Map<String, int>> _yourBoosts = {};
  final Map<int, FightSetup> _yourFights = {};

  @override
  DailyTheme get promptTheme => _days.themeOf(_day + 3);

  /// The description of today's prompt: one of the theme's hints in use, or
  /// of the Christmas ones on the days you started.
  @override
  String? get promptHint {
    final hints = _hintsOn(promptTheme, _day);
    return hints.isEmpty ? null : hints[_day % hints.length].text;
  }

  @override
  ChallengerPrompt? get yourPrompt => _yourPrompts[_day];

  /// Like online, from the demo's prompts of the week's days before today:
  /// the friends' ones drawn the day after (yours in slot 0 when you wrote
  /// one) and the one you were given to draw.
  @override
  Set<Player> get leastPicked {
    if (server.isSpeed || _day <= _days.weekStart(_day)) return {};
    final players = server.players;
    final picks = _weekPicks(_day);
    return {
      for (final i in StarRewards.leastPickedOf(picks))
        if (!players[i].isYou) players[i],
    };
  }

  /// How often the demo's prompts of [day]'s week before [day] picked each
  /// player, by roster position: the friends' ones drawn the day after and
  /// the one you were given to draw.
  List<int> _weekPicks(int day) {
    final players = server.players;
    final picks = List.filled(players.length, 0);
    void pick(String name) {
      final i = players.indexWhere((p) => p.name == name);
      if (i >= 0) picks[i]++;
    }

    for (var d = max(_days.weekStart(day), 1); d < day; d++) {
      if (!_promptsOn(d)) continue;
      for (var slot = 0; slot < DemoDays.slots; slot++) {
        pick(_challenger(d + 1, slot).subject);
      }
      pick(_days.promptToDraw(d + 1).subject.name);
    }
    return picks;
  }

  /// Like online, the person of the premade prompt standing in for yours
  /// when you wrote none yesterday: the friend that day's other prompts
  /// (the friends' challengers drawn today) portray least, then the week
  /// before (not in speed mode), then the first from a day's offset.
  Player get _premadeSubject {
    final players = server.players;
    final friends = _days.friends;
    final portrayed = {for (final f in friends) f.name: 0};
    for (var slot = 0; slot < DemoDays.slots; slot++) {
      final subject = _challenger(_day, slot).subject;
      if (portrayed.containsKey(subject)) portrayed[subject] = portrayed[subject]! + 1;
    }
    final week = server.isSpeed ? List.filled(players.length, 0) : _weekPicks(_day - 1);
    int weekOf(Player p) => week[players.indexWhere((q) => q.name == p.name)];
    final order = [for (var i = 0; i < friends.length; i++) friends[(_day + i) % friends.length]];
    return order.reduce((best, f) {
      final (a, b) = (portrayed[f.name]!, portrayed[best.name]!);
      if (a != b) return a < b ? f : best;
      return weekOf(f) + a < weekOf(best) + b ? f : best;
    });
  }

  bool _promptsOn(int day) => day >= 1 && (!server.isSpeed || day <= SpeedMode.lastPromptDay);

  /// Friends drew challengers on the days after one with prompts.
  bool _drawnOn(int day) => _promptsOn(day - 1);

  /// Like online, with the question the friend answered: the description
  /// that comes with the canned title. If you wrote no title yesterday, you
  /// draw the premade one standing in for yours: the title of the hint you
  /// got, of the friend nobody picked that day yet (`_premadeSubject`).
  @override
  ChallengerPrompt? get promptToDraw {
    if (!_drawnOn(_day) || sessionOver) return null;
    if (_yourPrompts[_day - 1] == null) {
      final theme = _days.themeOf(_day + 2);
      final hints = _hintsOn(theme, _day - 1);
      final hint = hints.isEmpty ? null : hints[(_day - 1) % hints.length].entry;
      return ChallengerPrompt(
        id: 'prompt${_day - 1}-${you.id}',
        author: you,
        subject: _premadeSubject,
        theme: theme,
        title: hint?.premadeTitle ?? 'The Mystery Challenger',
        day: _day - 1,
        hint: hint?.text,
        premade: true,
      );
    }
    final prompt = _days.promptToDraw(_day);
    final hint = [
      for (final hints in _hints.values)
        for (final (text, premadeTitle) in hints)
          if (premadeTitle == prompt.title) text,
    ].firstOrNull;
    return ChallengerPrompt(
      id: prompt.id,
      author: prompt.author,
      subject: prompt.subject,
      theme: prompt.theme,
      title: prompt.title,
      day: prompt.day,
      hint: hint,
    );
  }

  @override
  CharacterCard? get yourChallenger => _yourChallengers[_day];

  /// A friend's challenger drawn on [day], see [DemoDays.challenger].
  CharacterCard _challenger(int day, int slot) =>
      _days.challenger(day, slot, yourPrompt: _yourPrompts[day - 1]);

  /// The fourth of the challengers drawn two days ago.
  @override
  CharacterCard? get fightChallenger =>
      _drawnOn(_day - 2) && !sessionOver ? _challenger(_day - 2, DemoDays.slots - 1) : null;

  @override
  FightSetup? get yourFight => _yourFights[_day];

  /// Your One more fights, by day, in order.
  final Map<int, List<FightSetup>> _oneMore = {};

  @override
  List<FightSetup> get oneMoreFights => _oneMore[_day] ?? const [];

  /// Like online: while today's fights are all held wins, one of the
  /// friends' challengers of two days ago you haven't fought today.
  @override
  CharacterCard? get oneMoreChallenger {
    final fought = [?yourFight, ...oneMoreFights];
    if (server.isSpeed ||
        fought.isEmpty ||
        fought.length > FightSetup.maxOneMore ||
        !fought.every((f) => f.held)) {
      return null;
    }
    final ids = {for (final f in fought) f.challenger.id};
    for (var slot = 0; slot < DemoDays.slots; slot++) {
      final challenger = _challenger(_day - 2, slot);
      if (!ids.contains(challenger.id)) return challenger;
    }
    return null;
  }

  /// Your fights of [day]: your own, then your One more fights.
  List<FightSetup> _chainOn(int day) => [?_yourFights[day], ...?_oneMore[day]];

  /// Like online: your characters that rest after a fight, with the days
  /// they still rest; today's fighters rest from tomorrow on.
  @override
  Map<String, int> get restDays {
    final left = <String, int>{};
    for (final day in _yourFights.keys) {
      if (day > _day) continue;
      for (final fighter in _chainOn(day).expand((f) => f.fighters)) {
        final days = day + fighter.card.rarity.restDays + 1 - _day;
        if (days > (left[fighter.card.id] ?? 0)) left[fighter.card.id] = days;
      }
    }
    return left;
  }

  // Game content -----------------------------------------------------------------

  /// Like online, kept for the whole session: used from the day after it was
  /// added on, and retired ones until the end of the day they were retired.
  final List<_MockContent> _content = [
    for (final MapEntry(:key, :value) in _hints.entries)
      for (final (text, premadeTitle) in value)
        _MockContent(pool: HintPool.of(key), text: text, premadeTitle: premadeTitle, addedOn: 0),
    for (final (text, premadeTitle) in _christmasHints)
      _MockContent(pool: HintPool.christmas, text: text, premadeTitle: premadeTitle, addedOn: 0),
  ];
  int _nextContent = 1;

  /// The starter prompts in use, like online kept for the whole session:
  /// given out from the next setup on.
  final List<SetupHintEntry> _setupContent = [
    for (final MapEntry(:key, :value) in _setupHints.entries)
      for (final text in value)
        SetupHintEntry(
          id: 'setup-${key.name}-$text',
          prompt: key,
          text: text,
          createdAt: DateTime.now(),
        ),
  ];

  /// The hints used on [day] for challengers of [theme]: on a Christmas day
  /// the Christmas ones, if there are any.
  List<_MockContent> _hintsOn(DailyTheme theme, int day) {
    List<_MockContent> usedOf(HintPool pool) => [
      for (final c in _content)
        if (c.pool == pool && c.addedOn < day && (c.retiredOn == null || c.retiredOn! >= day)) c,
    ];
    final christmas = isChristmas(day) ? usedOf(HintPool.christmas) : const <_MockContent>[];
    return christmas.isNotEmpty ? christmas : usedOf(HintPool.of(theme));
  }

  /// The mockup has no accounts, so you can try the content screen.
  @override
  bool get canEditContent => true;

  @override
  Future<List<ContentEntry>> contentEntries(HintPool pool) async => [
    for (final c in _content)
      if (c.pool == pool && c.retiredOn == null) c.entry,
  ];

  @override
  Future<ContentAddResult> addContent(HintPool pool, List<HintDraft> hints) async {
    final drafts = [for (final h in hints) (h.text.trim(), h.premadeTitle.trim())];
    if (drafts.any((d) => d.$1.isEmpty || d.$2.isEmpty)) {
      throw ArgumentError("A description and its premade title can't be empty.");
    }
    if (drafts.any((d) => d.$2.length > CharacterCard.maxTitleLength)) {
      throw ArgumentError(
        'A premade title has at most ${CharacterCard.maxTitleLength} characters.',
      );
    }
    final known = {
      for (final c in _content)
        if (c.pool == pool && c.retiredOn == null) c.text.toLowerCase(),
    };
    final added = <ContentEntry>[];
    final skipped = <String>[];
    for (final (text, premadeTitle) in drafts) {
      if (!known.add(text.toLowerCase())) {
        skipped.add(text);
        continue;
      }
      final content = _MockContent(
        pool: pool,
        text: text,
        premadeTitle: premadeTitle,
        addedOn: _day,
        id: 'content-${_nextContent++}',
      );
      _content.add(content);
      added.add(content.entry);
    }
    return ContentAddResult(added: added, skipped: skipped);
  }

  /// Like online: checks every row first, so a batch is added whole or not
  /// at all.
  @override
  Future<ContentAddResult> addContentBatch(List<ThemedHintDraft> hints) async {
    final drafts = [for (final h in hints) (h.pool, h.text.trim(), h.premadeTitle.trim())];
    if (drafts.isEmpty || drafts.length > ContentCsv.maxRows) {
      throw ArgumentError('A batch has 1 to ${ContentCsv.maxRows} hints.');
    }
    if (drafts.any((d) => d.$2.isEmpty || d.$3.isEmpty)) {
      throw ArgumentError("A description and its premade title can't be empty.");
    }
    if (drafts.any((d) => d.$3.length > CharacterCard.maxTitleLength)) {
      throw ArgumentError(
        'A premade title has at most ${CharacterCard.maxTitleLength} characters.',
      );
    }
    if ({for (final d in drafts) (d.$1, d.$2.toLowerCase())}.length < drafts.length) {
      throw ArgumentError('A description comes twice for the same theme.');
    }
    final added = <ContentEntry>[];
    final skipped = <String>[];
    for (final (pool, text, premadeTitle) in drafts) {
      final result = await addContent(pool, [HintDraft(text: text, premadeTitle: premadeTitle)]);
      added.addAll(result.added);
      skipped.addAll(result.skipped);
    }
    return ContentAddResult(added: added, skipped: skipped);
  }

  @override
  Future<void> retireContent(ContentEntry entry) async {
    final content = _content
        .where((c) => c.entry.id == entry.id && c.retiredOn == null)
        .firstOrNull;
    if (content == null) throw StateError('No such hint.');
    content.retiredOn = _day;
  }

  @override
  Future<List<SetupHintEntry>> setupHints(SetupPrompt prompt) async => [
    for (final h in _setupContent)
      if (h.prompt == prompt) h,
  ];

  @override
  Future<SetupHintAddResult> addSetupHints(SetupPrompt prompt, List<String> texts) async {
    final trimmed = [for (final t in texts) t.trim()];
    if (trimmed.any((t) => t.isEmpty)) throw ArgumentError("A starter prompt can't be empty.");
    final known = {
      for (final h in _setupContent)
        if (h.prompt == prompt) h.text.toLowerCase(),
    };
    final added = <SetupHintEntry>[];
    final skipped = <String>[];
    for (final text in trimmed) {
      if (!known.add(text.toLowerCase())) {
        skipped.add(text);
        continue;
      }
      final entry = SetupHintEntry(
        id: 'setup-${_nextContent++}',
        prompt: prompt,
        text: text,
        createdAt: DateTime.now(),
      );
      _setupContent.add(entry);
      added.add(entry);
    }
    return SetupHintAddResult(added: added, skipped: skipped);
  }

  /// Like online: checks every row first, so a batch is added whole or not
  /// at all.
  @override
  Future<SetupHintAddResult> addSetupHintsBatch(List<SetupHintDraft> hints) async {
    final drafts = [for (final h in hints) (h.prompt, h.text.trim())];
    if (drafts.isEmpty || drafts.length > ContentCsv.maxRows) {
      throw ArgumentError('A batch has 1 to ${ContentCsv.maxRows} starter prompts.');
    }
    if (drafts.any((d) => d.$2.isEmpty)) throw ArgumentError("A starter prompt can't be empty.");
    if ({for (final d in drafts) (d.$1, d.$2.toLowerCase())}.length < drafts.length) {
      throw ArgumentError('A starter prompt comes twice for the same type.');
    }
    final added = <SetupHintEntry>[];
    final skipped = <String>[];
    for (final (prompt, text) in drafts) {
      final result = await addSetupHints(prompt, [text]);
      added.addAll(result.added);
      skipped.addAll(result.skipped);
    }
    return SetupHintAddResult(added: added, skipped: skipped);
  }

  @override
  Future<void> retireSetupHint(SetupHintEntry entry) async {
    if (!_setupContent.any((h) => h.id == entry.id)) throw StateError('No such starter prompt.');
    _setupContent.removeWhere((h) => h.id == entry.id);
  }

  /// The first three of yesterday's challengers, unless you skipped
  /// yesterday's drawing.
  @override
  List<BoostTarget> get boostTargets => [
    if (_drawnOn(_day - 1) && !sessionOver && !boostForfeited)
      for (var slot = 0; slot < Boost.challengers; slot++)
        BoostTarget(
          challenger: _challenger(_day - 1, slot),
          stars: _yourBoosts[_day]?[_challenger(_day - 1, slot).id] ?? 0,
        ),
  ];

  /// Like online: skipping yesterday's drawing costs today's boosts.
  @override
  bool get boostForfeited =>
      _drawnOn(_day - 1) && !sessionOver && _yourChallengers[_day - 1] == null;

  /// Step 3: gives today's challengers to boost these stars, replacing the
  /// ones you gave today.
  @override
  Future<void> setBoosts(Map<String, int> stars) async {
    if (boostForfeited) throw StateError("You didn't draw yesterday, so you can't boost today.");
    final targets = {for (final t in boostTargets) t.challenger.id};
    if (targets.isEmpty) throw StateError('No challengers to boost today.');
    if (!targets.containsAll(stars.keys)) {
      throw ArgumentError("You can't boost that challenger today.");
    }
    if (stars.values.any((n) => n < 0 || n > boostStars)) {
      throw ArgumentError('A challenger takes up to $boostStars of your stars.');
    }
    if (stars.values.fold(0, (a, b) => a + b) > boostStars) {
      throw ArgumentError('You have $boostStars stars to give.');
    }
    _yourBoosts[_day] = {
      for (final MapEntry(key: id, value: n) in stars.entries)
        if (n > 0) id: n,
    };
    notifyListeners();
  }

  /// Whether the demo challengers drawn on [day] win their fight: one day in
  /// four (days 2, 6, 10…), so the heroes win about three fights in four and
  /// the boost balance gives +1 ★ a week (see [boostBalance]).
  static bool challengerWins(int day) => day % 4 == 2;

  /// Like online: the week before's fights balance the boost stars of the
  /// week today's boosted challengers are fought in, on Sunday next week's.
  @override
  BoostBalance? get boostBalance => _boostBalance(_day + 1);

  @override
  bool get boostNextWeek => !server.isSpeed && _days.weekStart(_day + 1) > _days.weekStart(_day);

  /// The boost balance of [day]'s week, every week since the first stacking
  /// up: the fights of a week from Monday to Saturday are those of the
  /// challengers drawn two days before each of those days ([weekRanking]).
  /// None in the first week and in speed mode.
  BoostBalance? _boostBalance(int day) {
    if (server.isSpeed) return null;
    final week = _days.weekStart(day);
    BoostBalance? balance;
    var stars = Boost.stars;
    for (var start = _days.weekStart(1); start < week; start += 7) {
      final ranked = _ranked(start - 2, start + 3);
      final fights = ranked.fold(0, (n, c) => n + c.fights);
      final heroWins = ranked.fold(0, (n, c) => n + c.fights - c.wins);
      final step = WeeklyBoost.step(heroWins, fights);
      balance = BoostBalance(
        fromDay: start,
        toDay: start + 5,
        fights: fights,
        heroWins: heroWins,
        previousStars: stars,
        step: step,
        stars: WeeklyBoost.stars(stars, step),
      );
      stars = balance.stars;
    }
    return balance;
  }

  /// A challenger's boost stars: the friends' plus yours.
  int _boostStars(CharacterCard challenger) =>
      _days.friendsBoostStars(challenger) +
      _yourBoosts.values.fold(0, (sum, given) => sum + (given[challenger.id] ?? 0));

  // The finale -----------------------------------------------------------------

  List<WeeklyHero> _weeklyHeroes = const [];

  @override
  List<WeeklyHero> get weeklyHeroes => _weeklyHeroes;

  /// The rarities the finales crowned challengers with, by id.
  final Map<String, Rarity> _crowned = {};

  /// [card] with the rarity a finale crowned it with, if one did.
  CharacterCard _asCrowned(CharacterCard card) => switch (_crowned[card.id]) {
    final rarity? => CharacterCard(
      id: card.id,
      subject: card.subject,
      title: card.title,
      rarity: rarity,
      prompt: card.prompt,
      artist: card.artist,
      sketch: card.sketch,
      day: card.day,
      theme: card.theme,
    ),
    null => card,
  };

  /// Who wrote [c]'s prompt in the demo: the player before its artist, a
  /// premade title now and then.
  (Player, bool) _promptOf(CharacterCard c) {
    final players = server.players;
    final artist = players.indexWhere((p) => p.name == c.artist).clamp(0, players.length - 1);
    return (players[(artist + players.length - 1) % players.length], (c.day + artist) % 4 == 0);
  }

  /// A challenger in the ranking, with demo details: its prompt by the
  /// player before its artist (premade now and then), the friends' boost
  /// stars from two of them (the second's spread by chance), yours, and
  /// one fight, won when drawn on a [challengerWins] day, against the player
  /// after its artist.
  RankedChallenger _rankedEntry(CharacterCard c) {
    final players = server.players;
    final artist = players.indexWhere((p) => p.name == c.artist).clamp(0, players.length - 1);
    Player at(int offset) => players[(artist + offset) % players.length];
    final boosters = [
      for (var offset = 2; offset < players.length; offset++)
        if (!at(offset).isYou) at(offset),
    ];
    final yours = _yourBoosts.values.fold(0, (sum, given) => sum + (given[c.id] ?? 0));
    final friends = _days.friendsBoostStars(c);
    // Up to a day's boost stars from each, the first their own.
    final boosts = [
      if (yours > 0) ChallengerBoost(booster: you, stars: yours),
      for (final (i, booster) in boosters.indexed)
        if (min(Boost.stars, friends - i * Boost.stars) case final stars when stars > 0)
          ChallengerBoost(booster: booster, stars: stars, byChance: i > 0),
    ];
    final won = challengerWins(c.day);
    return RankedChallenger(
      card: _asCrowned(c),
      stars: Stars.ofChallenger(_boostStars(c)),
      fights: 1,
      wins: won ? 1 : 0,
      promptAuthor: _promptOf(c).$1,
      defaultPrompt: _promptOf(c).$2,
      boosts: boosts,
      foughtBy: [ChallengerFight(player: at(1), challengerWon: won)],
    );
  }

  /// The challengers drawn from [from] to [to], the friends' and yours,
  /// ranked like online ([Finale.order]), with their places. Each had one
  /// fight: the [challengerWins] days' ones won it.
  List<RankedChallenger> _ranked(int from, int to) {
    final entries = [
      for (var day = from; day <= to; day++)
        if (_drawnOn(day)) ...[
          for (var slot = 0; slot < DemoDays.slots; slot++) _challenger(day, slot),
          ?_yourChallengers[day],
        ],
    ].map(_rankedEntry).toList();
    final byArtist = <String, int>{};
    for (final r in entries) {
      byArtist[r.card.artist] = (byArtist[r.card.artist] ?? 0) + r.boostStars;
    }
    final withArtists = [
      for (final r in entries) r.at(1, artistBoostStars: byArtist[r.card.artist]),
    ];
    final order = Finale.order([for (final r in withArtists) r.rankedBy]);
    return [for (final (place, i) in order.indexed) withArtists[i].at(place + 1)];
  }

  /// The week that ends on [lastDay]: its challengers, the ones fought that
  /// week (drawn two days before), its top ones crowned weekly heroes.
  WeekRanking _week(int lastDay) => WeekRanking(
    day: lastDay,
    challengers: [
      for (final (i, r) in _ranked(lastDay - 8, lastDay - 2).indexed)
        i < Finale.maxHeroes ? r.at(i + 1, heroRarity: Finale.rarities[i]) : r,
    ],
  );

  /// The latest finished week's ranking: the challengers fought that week,
  /// drawn two days before.
  /// A speed session ranks all of its challengers once it's over.
  /// Revealed, this week's so far (a speed session's while it runs).
  @override
  Future<WeekRanking?> weekRanking({bool refresh = false, bool reveal = false}) async {
    if (server.isSpeed) {
      final lastDay = SpeedMode.days.length;
      return sessionOver || reveal
          ? WeekRanking(day: lastDay, challengers: _ranked(1, min(lastDay, _day)))
          : null;
    }
    if (reveal) {
      final lastDay = _days.weekStart(_day) + 6;
      return WeekRanking(day: lastDay, challengers: _ranked(lastDay - 8, min(lastDay - 2, _day)));
    }
    final lastDay = _days.weekStart(_day) - 1;
    if (lastDay < 7) return null;
    return _week(lastDay);
  }

  // The Arena -------------------------------------------------------------------

  /// Your Arena votes: (day, first id, second id, winner id or null).
  final List<(int, String, String, String?)> _arenaVotes = [];

  List<ArenaWinner> _arenaWinners = const [];

  /// The latest decided Arena, like online: crowned the Monday after its
  /// week of votes.
  ArenaRanking? _latestArena;

  @override
  List<ArenaWinner> get arenaWinners => _arenaWinners;

  /// Like online: the latest Arena's winners.
  @override
  Set<String> get arenaRateUp => {for (final winner in _arenaWinners) winner.card.id};

  /// The starter legend you chose to rate up on the standard banner: like
  /// online, once, rated up until you own it, which only a pull brings, as
  /// you chose it among the ones you didn't own.
  String? _standardRateUp;

  @override
  String? get standardRateUp => _owned.containsKey(_standardRateUp) ? null : _standardRateUp;

  @override
  String? get standardRateUpPulled => _owned.containsKey(_standardRateUp) ? _standardRateUp : null;

  @override
  bool get canChooseStandardRateUp => !server.isSpeed && _standardRateUp == null;

  @override
  Future<void> chooseStandardRateUp(CharacterCard legend) async {
    if (!canChooseStandardRateUp) throw StateError('You already chose your rate-up.');
    if (!starterLegends.any((card) => card.id == legend.id)) {
      throw StateError('Only a starter legend you don\'t own yet can be rated up.');
    }
    _standardRateUp = legend.id;
    notifyListeners();
  }

  /// The Arena open on [day]: the last day of the week before; none in the
  /// first week, after a week that left too few challengers and in speed
  /// mode.
  int? _arenaWeek(int day) {
    if (server.isSpeed) return null;
    final week = _days.weekStart(day) - 1;
    return week >= 7 && _arenaChallengers(week).length >= Arena.minChallengers ? week : null;
  }

  /// The Arena of [week]'s challengers: the week's, but its weekly heroes,
  /// in the order of its ranking.
  List<CharacterCard> _arenaChallengers(int week) => [
    for (final (i, r) in _ranked(week - 8, week - 2).indexed)
      if (i >= Finale.maxHeroes) r.card,
  ];

  String _pairKey(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  /// Every pair you can vote on in the Arena of [week]: none with a drawing
  /// of yours.
  List<(CharacterCard, CharacterCard)> _arenaPairs(int week) {
    final theirs = [
      for (final c in _arenaChallengers(week))
        if (c.artist != you.name) c,
    ];
    return [
      for (var i = 0; i < theirs.length; i++)
        for (var j = i + 1; j < theirs.length; j++) (theirs[i], theirs[j]),
    ];
  }

  ({
    ArenaStatus status,
    (CharacterCard, CharacterCard)? matchup,
    (CharacterCard, CharacterCard)? next,
  })?
  _arenaState() {
    final week = _arenaWeek(_day);
    if (week == null) return null;
    final pairs = _arenaPairs(week);
    final keys = {for (final (a, b) in pairs) _pairKey(a.id, b.id)};
    final mine = [
      for (final vote in _arenaVotes)
        if (keys.contains(_pairKey(vote.$2, vote.$3))) vote,
    ];
    final cap = Arena.cap(
      pairs.length - mine.where((v) => v.$1 < _day).length,
      week + 7 - _day + 1,
    );
    final today = mine.where((v) => v.$1 == _day).length;
    final status = ArenaStatus(
      week: week,
      endsOn: week + 7,
      challengers: _arenaChallengers(week).length,
      votesToday: today,
      cap: cap,
      pack: min(Arena.pack, cap),
      rewarded: _arenaRewarded.contains(_day),
    );
    if (today >= cap) return (status: status, matchup: null, next: null);
    // The fewest votes of yours first, like online's fewest votes.
    final counts = <String, int>{};
    for (final (_, a, b, _) in mine) {
      counts[a] = (counts[a] ?? 0) + 1;
      counts[b] = (counts[b] ?? 0) + 1;
    }
    final voted = {for (final (_, a, b, _) in mine) _pairKey(a, b)};
    final left = [
      for (final pair in pairs)
        if (!voted.contains(_pairKey(pair.$1.id, pair.$2.id))) pair,
    ];
    if (left.isEmpty) return (status: status, matchup: null, next: null);
    int votes((CharacterCard, CharacterCard) p) => (counts[p.$1.id] ?? 0) + (counts[p.$2.id] ?? 0);
    (CharacterCard, CharacterCard) pick() {
      final best = left.reduce((best, p) => votes(p) < votes(best) ? p : best);
      left.remove(best);
      // As if it were voted on.
      counts[best.$1.id] = (counts[best.$1.id] ?? 0) + 1;
      counts[best.$2.id] = (counts[best.$2.id] ?? 0) + 1;
      return (mine.length + _day + left.length).isEven ? best : (best.$2, best.$1);
    }

    final matchup = pick();
    final next = left.isEmpty || today + 1 >= cap ? null : pick();
    return (status: status, matchup: matchup, next: next);
  }

  /// The days your pack earned its stars on.
  final Set<int> _arenaRewarded = {};

  @override
  ArenaStatus? get arena => _arenaState()?.status;

  @override
  Future<ArenaRound> arenaRound() async {
    final state = _arenaState();
    return ArenaRound(status: state?.status, matchup: state?.matchup, next: state?.next);
  }

  @override
  Future<ArenaRound> arenaVote(
    CharacterCard first,
    CharacterCard second, {
    CharacterCard? winner,
  }) async {
    final state = _arenaState();
    if (state == null) throw StateError("The Arena isn't open.");
    if (!state.status.canVote) throw StateError("That's all for today.");
    if (_arenaVotes.any((v) => _pairKey(v.$2, v.$3) == _pairKey(first.id, second.id))) {
      throw StateError('You voted on this matchup already.');
    }
    _arenaVotes.add((_day, first.id, second.id, winner?.id));
    if (!state.status.rewarded && state.status.votesToday + 1 >= state.status.pack) {
      _arenaRewarded.add(_day);
      _stars += Arena.packStars;
    }
    notifyListeners();
    return arenaRound();
  }

  /// The Arena of [week], decided: the friends' votes are made up, but the
  /// same every time, and yours count too. Like online, only challengers
  /// with [Arena.minMatchups] matchups are ranked and crowned.
  ArenaRanking _decideArena(int week) {
    final entries = _arenaChallengers(week);
    final scores = <String, double>{};
    final matchups = <String, int>{};
    for (final c in entries) {
      // Three to eight made-up matchups each, so a few fall short of the
      // minimum, won by a hash of its id.
      final hash = c.id.hashCode.abs();
      matchups[c.id] = 3 + hash % 6;
      scores[c.id] = min(matchups[c.id]!, hash ~/ 6 % 7).toDouble();
    }
    for (final (_, a, b, winner) in _arenaVotes) {
      if (!scores.containsKey(a) || !scores.containsKey(b)) continue;
      matchups[a] = matchups[a]! + 1;
      matchups[b] = matchups[b]! + 1;
      scores[a] = scores[a]! + (winner == null ? 0.5 : (winner == a ? 1 : 0));
      scores[b] = scores[b]! + (winner == null ? 0.5 : (winner == b ? 1 : 0));
    }
    double share(CharacterCard c) => scores[c.id]! / matchups[c.id]!;
    // A made-up rating like the backend's, as if every matchup was against
    // an average drawing (strength 1), with its one draw against it too.
    double rating(CharacterCard c) =>
        (scores[c.id]! + 0.5) / (matchups[c.id]! - scores[c.id]! + 0.5);
    // How strong its opponents were: made up like its own record (the
    // average share of the others, nudged by a hash), with your votes'
    // opponents counted in for real.
    final average = entries.isEmpty
        ? 0.5
        : entries.map(share).reduce((a, b) => a + b) / entries.length;
    final opponents = {
      for (final c in entries)
        c.id: (average + (c.id.hashCode.abs() % 21 - 10) / 100).clamp(0.0, 1.0),
    };
    bool qualified(CharacterCard c) => matchups[c.id]! >= Arena.minMatchups;
    final order = [...entries.indexed]
      ..sort((x, y) {
        if (qualified(x.$2) != qualified(y.$2)) return qualified(x.$2) ? -1 : 1;
        final byRating = rating(y.$2).compareTo(rating(x.$2));
        return byRating != 0 ? byRating : x.$1.compareTo(y.$1);
      });
    return ArenaRanking(
      week: week,
      endsOn: week + 7,
      challengers: [
        for (final (place, (_, c)) in order.indexed)
          ArenaRanked(
            card: c,
            place: place + 1,
            score: scores[c.id]!,
            matchups: matchups[c.id]!,
            rating: rating(c),
            opponents: opponents[c.id],
            winnerRarity: place < Arena.maxWinners && qualified(c) ? Arena.rarities[place] : null,
            qualified: qualified(c),
            promptAuthor: _promptOf(c).$1,
            defaultPrompt: _promptOf(c).$2,
          ),
      ],
    );
  }

  /// Your own ranking of the Arena of [week], from your votes alone, as the
  /// backend's: every challenger you voted on ranked, by a made-up rating
  /// like [_decideArena]'s, then the others; your drawings left out.
  List<ArenaRanked> _myArena(int week, {Map<String, ArenaStanding> everyone = const {}}) {
    final entries = [
      for (final c in _arenaChallengers(week))
        if (c.artist != you.name) c,
    ];
    final scores = {for (final c in entries) c.id: 0.0};
    final matchups = {for (final c in entries) c.id: 0};
    for (final (day, a, b, winner) in _arenaVotes) {
      if (day <= week || day > week + 7 || !scores.containsKey(a) || !scores.containsKey(b)) {
        continue;
      }
      matchups[a] = matchups[a]! + 1;
      matchups[b] = matchups[b]! + 1;
      scores[a] = scores[a]! + (winner == null ? 0.5 : (winner == a ? 1 : 0));
      scores[b] = scores[b]! + (winner == null ? 0.5 : (winner == b ? 1 : 0));
    }
    double rating(CharacterCard c) =>
        (scores[c.id]! + 0.5) / (matchups[c.id]! - scores[c.id]! + 0.5);
    bool voted(CharacterCard c) => matchups[c.id]! > 0;
    final order = [...entries.indexed]
      ..sort((x, y) {
        if (voted(x.$2) != voted(y.$2)) return voted(x.$2) ? -1 : 1;
        final byRating = rating(y.$2).compareTo(rating(x.$2));
        return byRating != 0 ? byRating : x.$1.compareTo(y.$1);
      });
    return [
      for (final (place, (_, c)) in order.indexed)
        ArenaRanked(
          card: c,
          place: place + 1,
          score: scores[c.id]!,
          matchups: matchups[c.id]!,
          rating: rating(c),
          qualified: voted(c),
          winnerRarity: _latestArena?.week == week ? _crowned[c.id] : null,
          promptAuthor: _promptOf(c).$1,
          defaultPrompt: _promptOf(c).$2,
          everyone: everyone[c.id],
        ),
    ];
  }

  /// Everyone's ranking [arena], each challenger with its standing in your
  /// own ([ArenaRanked.mine]), without winners if [crowned] is false.
  ArenaRanking _withMine(ArenaRanking arena, {bool crowned = true}) {
    final mine = {for (final r in _myArena(arena.week)) r.card.id: r};
    return ArenaRanking(
      week: arena.week,
      endsOn: arena.endsOn,
      challengers: [
        for (final c in arena.challengers)
          ArenaRanked(
            card: c.card,
            place: c.place,
            score: c.score,
            matchups: c.matchups,
            rating: c.rating,
            opponents: c.opponents,
            qualified: c.qualified,
            winnerRarity: crowned ? c.winnerRarity : null,
            promptAuthor: c.promptAuthor,
            defaultPrompt: c.defaultPrompt,
            mine: mine[c.card.id],
            own: c.card.artist == you.name,
          ),
      ],
    );
  }

  @override
  Future<ArenaRanking?> arenaRanking({
    bool refresh = false,
    bool reveal = false,
    bool mine = false,
    bool thisWeek = false,
  }) async {
    if (server.isSpeed) return null;
    final ArenaRanking? everyone;
    if (reveal || thisWeek) {
      // The Arena open today, as if decided now, without winners: secret
      // unless revealed.
      final week = _arenaWeek(_day);
      if (week == null) return null;
      everyone = _withMine(_decideArena(week), crowned: false);
      if (!mine) return everyone;
      return ArenaRanking(
        week: week,
        endsOn: week + 7,
        minMatchups: 1,
        mine: true,
        challengers: _myArena(week, everyone: reveal ? _standings(everyone) : const {}),
      );
    }
    everyone = switch (_latestArena) {
      final arena? => _withMine(arena),
      null => null,
    };
    if (everyone == null || !mine) return everyone;
    return ArenaRanking(
      week: everyone.week,
      endsOn: everyone.endsOn,
      minMatchups: 1,
      mine: true,
      challengers: _myArena(everyone.week, everyone: _standings(everyone)),
    );
  }

  /// Every challenger's standing in [arena], by its id.
  static Map<String, ArenaStanding> _standings(ArenaRanking arena) => {
    for (final c in arena.challengers)
      c.card.id: ArenaStanding(
        place: c.place,
        score: c.score,
        matchups: c.matchups,
        rating: c.rating,
        opponents: c.opponents,
        qualified: c.qualified,
      ),
  };

  @override
  Future<PlayerStats?> playerStats(
    StatPeriod period, {
    bool refresh = false,
    bool reveal = false,
  }) async => _playerStats(period, reveal: reveal);

  /// [season]'s recap, like online once the next season started, made up
  /// but the same for a season: your challengers of its weeks (your own
  /// where you drew one, made-up ones on the days the demo skipped),
  /// boosted like the demo's, your best win and your nemesis among the
  /// demo's challengers, a friend who hurried you with a few messages, and
  /// made-up season totals (you lead the Addict streak, as if you never
  /// missed a day).
  /// The seasons whose recap you closed, for its pulls.
  final _seenRecaps = <int>{};

  @override
  List<int> get unseenRecaps => [
    for (final season in recapSeasons)
      if (!_seenRecaps.contains(season)) season,
  ];

  @override
  Future<void> seenRecap(int season) async {
    if (!unseenRecaps.contains(season)) return;
    _seenRecaps.add(season);
    _tickets += Seasons.recapPulls;
    notifyListeners();
  }

  @override
  Future<SeasonRecap> seasonRecap(int season, {bool preview = false}) async {
    final started = season >= 1 && season <= seasonOf(day);
    if (preview ? !started : !recapSeasons.contains(season)) {
      throw StateError("Season $season's recap opens when season ${season + 1} starts.");
    }
    final first = seasonStart(season);
    // A preview of the season going on: its numbers up to today.
    final last = min(seasonStart(season + 1) - 1, day);
    final friends = [
      for (final p in server.players)
        if (!p.isYou) p,
    ];
    // Drawn two days before their fights.
    final drawings = _recapDrawings.putIfAbsent((season, last), () {
      final artist = BotArtist(season * 7919);
      return [
        for (var day = max(1, first - 2); day <= last - 2; day++)
          ?(_yourChallengers[day] ?? (day % 9 == 4 ? null : _madeUpDrawing(artist, day, friends))),
      ];
    });
    // The friends' too, who skip a day now and then.
    final others = _recapOthers.putIfAbsent((season, last), () {
      final artist = BotArtist(season * 104729);
      return [
        for (var day = max(1, first - 2); day <= last - 2; day++)
          for (var i = 0; i < friends.length; i++)
            if ((day * 7 + i) % 11 != 4) Future.value(artist.doodle('challenger')),
      ];
    });
    // Each friend but the one fighting it boosts it: up to all their stars.
    // Its three boosters, each giving it all of their day's stars.
    final possible = Boost.challengers * Boost.stars;
    // Few get close to the most.
    int starsOf(CharacterCard c) {
      final roll = (c.day * 7919 + season * 31) % 97;
      return roll * roll * possible ~/ (96 * 96);
    }

    final fans = <Player, int>{};
    for (final c in drawings) {
      for (var i = 0; i < starsOf(c); i++) {
        final fan = friends[(c.day + i * i) % friends.length];
        fans[fan] = (fans[fan] ?? 0) + 1;
      }
    }
    final fan = fans.entries.isEmpty
        ? null
        : fans.entries.reduce((a, b) => b.value > a.value ? b : a);
    // You give all of your stars every day, the most to one friend.
    final given = <Player, int>{};
    for (var day = max(1, first - 1); friends.isNotEmpty && day <= last - 1; day++) {
      for (var i = 0; i < Boost.stars; i++) {
        final friend = friends[(day * 5 + i * (season + 1) + (i == 0 ? 0 : day)) % friends.length];
        given[friend] = (given[friend] ?? 0) + 1;
      }
    }
    final favourite = given.entries.isEmpty
        ? null
        : given.entries.reduce((a, b) => b.value > a.value ? b : a);
    // Every challenger here could have got as many: by share is by stars,
    // the earliest drawn first on a tie.
    final top = [...drawings.where((c) => starsOf(c) > 0)]
      ..sort((a, b) {
        final byStars = starsOf(b).compareTo(starsOf(a));
        return byStars != 0 ? byStars : a.day.compareTo(b.day);
      });
    final fought = _ranked(first - 2, last - 2).where((r) => r.card.artist != you.name);
    RecapFight? strongest(bool won) {
      final mine = fought.where((r) => challengerWins(r.card.day) != won);
      if (mine.isEmpty) return null;
      final r = mine.reduce((a, b) => b.stars > a.stars ? b : a);
      // Wins drawn on odd days are won at even stars by a win rate extra
      // star; fights drawn on even days were given up.
      final odd = r.card.day.isOdd;
      return RecapFight(
        card: _asCrowned(r.card),
        stars: r.stars,
        yourStars: won
            ? r.stars + (odd ? 1 : 1 + r.card.day % 3)
            : odd
            ? max(0, r.stars - 1 - r.card.day % 3)
            : 0,
        day: r.card.day + 2,
        yourExtraStars: won && odd ? 1 : 0,
        surrendered: !won && !odd,
      );
    }

    final hurrier = friends.isEmpty ? null : friends[season % friends.length];
    int roll(int seed, int below) => Random(seed).nextInt(max(below, 1));
    final days = last - first + 1;
    final values = {
      for (final kind in PlayerStatKind.values)
        kind: [
          for (final (i, player) in server.players.indexed)
            switch (kind) {
              PlayerStatKind.busyStreak =>
                player.isYou
                    ? min(days, StarRewards.addictRoundWeeks * 7)
                    : roll(season * 1009 + i * 31 + 3, min(days, 20)),
              PlayerStatKind.mostBoosted ||
              PlayerStatKind.mostPrompted => roll(season * 1009 + i * 31 + kind.index, days * 3),
              _ => roll(season * 1009 + i * 31 + kind.index, days),
            },
        ],
    };
    final weeks = Seasons.lastWeek(season) - Seasons.firstWeek(season) + 1;
    return SeasonRecap(
      season: season,
      players: [
        for (final (i, player) in server.players.indexed)
          RecapPlayer(
            player: player,
            stats: [
              for (final kind in PlayerStatKind.values)
                RecapStat(
                  stat: kind,
                  value: values[kind]![i],
                  trophies: kind == PlayerStatKind.busyStreak
                      ? (player.isYou ? weeks : 0)
                      : roll(season * 7 + i * 13 + kind.index, 3),
                  champion: values[kind]![i] > 0 && values[kind]![i] == values[kind]!.reduce(max),
                ),
            ],
          ),
      ],
      you: RecapYou(
        drawings: drawings,
        boostStars: drawings.fold(0, (sum, c) => sum + starsOf(c)),
        fan: fan == null ? null : RecapPlayerTotal(player: fan.key, value: fan.value),
        boostsGiven: given.values.fold(0, (sum, n) => sum + n),
        favourite: favourite == null
            ? null
            : RecapPlayerTotal(player: favourite.key, value: favourite.value),
        top: [
          for (final c in top.take(3)) RecapBoosted(card: c, stars: starsOf(c), possible: possible),
        ],
        bestWin: strongest(true),
        nemesis: strongest(false),
        hurrier: hurrier == null
            ? null
            : RecapPlayerTotal(
                player: hurrier,
                value: 6 + season * 3,
                messages: const [
                  'Tick tock, Picasso!',
                  'Less shading, more drawing 😤',
                  'My challenger is waiting...',
                  'Hurry up, the Arena needs you!',
                  'Is that a masterpiece or a doodle?',
                ],
              ),
      ),
      others: others,
    );
  }

  /// The friends' challengers of each season's recap, like yours
  /// ([_recapDrawings]).
  final Map<(int, int), List<Future<Sketch?>>> _recapOthers = {};

  /// Your challengers of each season's recap (up to its last day, or today
  /// for a preview), made once.
  final Map<(int, int), List<CharacterCard>> _recapDrawings = {};

  /// A challenger you could have drawn on [day], for the recap.
  CharacterCard _madeUpDrawing(BotArtist artist, int day, List<Player> friends) {
    final theme = themeOfDay(day + 2);
    return CharacterCard(
      id: 'recap-$day',
      subject: friends.isEmpty ? you.name : friends[day % friends.length].name,
      title: artist.title(),
      rarity: Rarity.basic,
      prompt: 'Challenger: ${theme.label}',
      artist: you.name,
      sketch: artist.doodle('challenger'),
      day: day,
      theme: theme,
    );
  }

  /// The first day of [day]'s Addict round, like online.
  int _addictRoundStart(int day) =>
      addictRoundStart(day, weekStart: _days.weekStart(day), launchWeekStart: _days.weekStart(1));

  /// Like the made-up player stats: you never missed a step, so your
  /// streak is every day of this round so far, today included, and your
  /// longest the whole round before, if it was longer.
  @override
  AddictStreak? get addictStreak {
    if (phase != GamePhase.daily || server.isSpeed || _day < 1) return null;
    final start = _addictRoundStart(_day);
    final current = _day - start + 1;
    final before = start > 1 ? start - _addictRoundStart(start - 1) : 0;
    const roundDays = StarRewards.addictRoundWeeks * 7;
    // The first round's start may be before day 1: count from its Monday.
    final next = _days.weekStart(start) + roundDays;
    return AddictStreak(
      current: current,
      longest: max(current, before),
      startsOverOn: _days.dateOf(next),
    );
  }

  /// Made-up player stats: at random, but the same for a period and day;
  /// last week's Giant Slayer, Grand Artist, Hurry Crew and Prompt Engineer
  /// add up to what's behind them ([playerWeek], [weekRanking]), like
  /// online. Last week's once the first week is over, as the week ranking; this
  /// week's boosts (Grand Artist, Prompt Engineer) are secret, unless
  /// [reveal]ed. You lead the Addict streak, as if you never missed a day
  /// (of its round, as it starts over every few weeks), so every week over
  /// brings you its trophy to try.
  PlayerStats? _playerStats(StatPeriod period, {bool reveal = false}) {
    if (server.isSpeed) return null;
    final weekStart = _days.weekStart(_day);
    final (from, to) = switch (period) {
      StatPeriod.week => (max(weekStart, 1), _day),
      StatPeriod.lastWeek => (max(weekStart - 7, 1), weekStart - 1),
    };
    if (period == StatPeriod.lastWeek && to < 7) return null;
    final portrayed = switch (period) {
      StatPeriod.week => _ranked(weekStart - 2, min(weekStart + 4, _day)),
      StatPeriod.lastWeek => _ranked(weekStart - 9, weekStart - 3),
    };
    final weeksOver = max(0, (weekStart - 1) ~/ 7);
    int roll(int seed, int below) => Random(seed).nextInt(below);
    // Last week's add up to what's behind them, like online.
    final weeks = period == StatPeriod.lastWeek
        ? [for (final player in server.players) _playerWeek(player)!]
        : null;
    int boosted(bool Function(RankedChallenger c) by) =>
        portrayed.where(by).fold(0, (sum, c) => sum + c.boostStars);
    int value(PlayerStatKind kind, int i) => switch (kind) {
      PlayerStatKind.mostWins when weeks != null => weeks[i].countedFights.length,
      PlayerStatKind.mostHurried when weeks != null => weeks[i].hurries.length,
      PlayerStatKind.mostBoosted when weeks != null => boosted(
        (c) => c.card.artist == server.players[i].name,
      ),
      PlayerStatKind.mostPrompted when weeks != null => boosted(
        (c) => !c.defaultPrompt && c.promptAuthor?.id == server.players[i].id,
      ),
      PlayerStatKind.mostWins => roll(to * 1009 + i * 31 + 1, to - from + 2),
      PlayerStatKind.mostBoosted => roll(to * 1009 + i * 31 + 2, 4 * (to - from + 1) + 1),
      // Of this round only, like online.
      PlayerStatKind.busyStreak =>
        server.players[i].isYou
            ? to - _addictRoundStart(to) + 1
            : roll(to * 1009 + i * 31 + 3, to - _addictRoundStart(to) + 1),
      PlayerStatKind.mostHurried => roll(to * 1009 + i * 31 + 4, to - from + 2),
      PlayerStatKind.mostPrompted => roll(to * 1009 + i * 31 + 5, 4 * (to - from + 1) + 1),
    };
    int trophies(PlayerStatKind kind, int i) => kind == PlayerStatKind.busyStreak
        ? (server.players[i].isYou ? weeksOver : 0)
        : roll(i * 7 + kind.index, weeksOver + 1);
    return PlayerStats(
      period: period,
      fromDay: from,
      toDay: to,
      trophyStars: StarRewards.weekStat,
      stats: [
        for (final kind in PlayerStatKind.values)
          if (period == StatPeriod.week && kind.secretThisWeek && !reveal)
            PlayerStat(
              kind: kind,
              secret: true,
              players: [
                for (final (i, player) in server.players.indexed)
                  PlacedPlayer(
                    player: player,
                    value: null,
                    place: null,
                    trophies: trophies(kind, i),
                  ),
              ],
            )
          else
            PlayerStat.rank(kind, [
              for (final (i, player) in server.players.indexed)
                (player, value(kind, i), trophies(kind, i)),
            ]),
      ],
      portrayed: [
        // The challengers fought that week, drawn two days before, so far.
        for (final player in server.players)
          (player, portrayed.where((c) => c.card.subject == player.name).length),
      ],
      // Like online: the boost stars given today, on Sunday next week's.
      boostBalance: period == StatPeriod.week ? boostBalance : null,
      boostNextWeek: period == StatPeriod.week && boostNextWeek,
    );
  }

  @override
  Future<Map<Rarity, Progress>> playerProgress(Player player) async {
    if (player.isYou) return Progress.byRarity(_pool, collection);
    // Made-up collections: at random, but the same for a player and day,
    // about as far along as yours.
    final index = server.players.indexWhere((p) => p.id == player.id);
    final rng = Random(_day * 1009 + index * 31 + 7);
    final share = (_owned.length / max(_pool.length, 1) + rng.nextDouble() * 0.4 - 0.2).clamp(
      0.1,
      1.0,
    );
    final owned = [
      for (final card in _pool)
        if (rng.nextDouble() < share)
          () {
            final o = OwnedCard(card)..copies = 1 + rng.nextInt(_day + 2);
            for (final (i, effect) in o.path.indexed) {
              if (o.upgradePoints < o.costs[i]) break;
              o.unlocked.add(effect);
            }
            return o;
          }(),
    ];
    return Progress.byRarity(_pool, owned);
  }

  @override
  Future<WeekWinRates?> winRates({bool refresh = false}) async =>
      server.isSpeed ? null : _days.winRates(_day, you);

  // The campaign ---------------------------------------------------------------

  /// The worlds generated so far, by the last day of their week: frozen
  /// once generated, like online.
  final Map<int, CampaignWorld> _campaignWorlds = {};

  /// Your progress, by world (its week) and stage number.
  final Map<int, Map<int, StageProgress>> _campaignProgress = {};

  @override
  bool get hasCampaign => !server.isSpeed;

  /// A world is generated once the Arena of its challengers is decided,
  /// the Monday a week after their week is over (week 0's on day 15), with
  /// [arena]'s ratings and winners; its win rates are the sample table, like
  /// the win rates that Arena gives; its first winner presents it. A stage
  /// for each day its week had
  /// fights (the challengers drawn two days before): fewer in the first
  /// week, whose first fights are on day 4.
  CampaignWorld _generateWorld(ArenaRanking arena) {
    final week = arena.week;
    final ranking = _week(week);
    final world = Campaign.generate(
      id: 'world-$week',
      week: week,
      number: weekOf(week),
      challengers: ranking.challengers,
      crowned: {
        for (final h in ranking.heroes) h.card.id,
        for (final w in arena.winners) w.card.id,
      },
      ratings: {
        for (final c in arena.challengers)
          if (c.qualified) c.card.id: c.rating,
      },
      winRates: WeekWinRates(
        fromDay: week + 1,
        toDay: week + 7,
        rates: _days.winRates(week + 15, you).rates,
      ),
      seed: week,
      presenter: arena.winners.firstOrNull?.card,
      themes: [
        for (var day = max(week - 6, 1); day <= week; day++)
          if (_drawnOn(day - 2)) _days.themeOf(day),
      ],
    );
    return _withDuds(world);
  }

  /// [world] with a dud in each stage that has none ([DemoDays.dud]): a
  /// challenger drawn for its theme that no fight of the world uses, with a
  /// few stars.
  CampaignWorld _withDuds(CampaignWorld world) {
    final fought = {
      for (final stage in world.stages)
        for (final fight in stage.fights)
          for (final foe in fight.foes) foe.card.id,
    };
    int drawnOn(DailyTheme theme) {
      for (var day = max(world.week - 6, 1); day <= world.week; day++) {
        if (_days.themeOf(day) == theme) return day - 2;
      }
      return world.week - 2;
    }

    return CampaignWorld(
      id: world.id,
      week: world.week,
      number: world.number,
      name: world.name,
      winRates: world.winRates,
      presenter: world.presenter,
      stages: [
        for (final stage in world.stages)
          if (stage.gallery.any((c) => !fought.contains(c.card.id)))
            stage
          else
            CampaignStage(
              number: stage.number,
              theme: stage.theme,
              name: stage.name,
              fights: stage.fights,
              gallery: [
                ...stage.gallery,
                () {
                  final day = drawnOn(stage.theme);
                  return RankedChallenger(
                    card: _days.dud(day),
                    stars: Stars.challengerBase + day % 3,
                    fights: 0,
                    wins: 0,
                  );
                }(),
              ],
              twist: stage.twist,
              heroPar: stage.heroPar,
              ability: stage.ability,
            ),
      ],
    );
  }

  CampaignWorld _world(int week) =>
      _campaignWorlds[week]!.withProgress(Map.unmodifiable(_campaignProgress[week] ?? const {}));

  @override
  Future<List<CampaignWorld>> campaignWorlds() async {
    if (server.isSpeed) return const [];
    return [
      for (final week in _campaignWorlds.keys.toList()..sort((a, b) => b.compareTo(a)))
        _world(week),
    ];
  }

  // The Trading Post -----------------------------------------------------------

  /// Your cards, the latest pack's first.
  final List<TradingCard> _tradingCards = [];

  /// The album days you sleeved ([sleeveDay]).
  final Set<int> _sleevedDays = {};

  /// The days whose packs you opened, used up in an army or not.
  final Set<int> _openedPacks = {};

  /// The medal packs you opened, as (week, stage).
  final Set<(int, int)> _openedMedalPacks = {};

  /// The day a week's cards reach the Trading Post: a week after its world.
  static int _cardsOn(int week) => week + 7 + TradingPost.opensAfterArena;

  /// The oldest week whose world is open but whose calls to arms aren't
  /// yet: they come with its cards at the Trading Post ([_cardsOn]).
  int? get _nextCallsWeek => [
    for (final world in _campaignWorlds.values)
      if (_cardsOn(world.week) > _day) world.week,
  ].fold<int?>(null, (oldest, week) => oldest == null ? week : min(oldest, week));

  /// Whether week [week]'s challengers are cards by today: from the day its
  /// world opens (the day after its Arena), once the Trading Post is open.
  /// Only medal packs hold them before they reach the Trading Post. Like the
  /// server's.
  bool _hasCards(int week) => _day >= _tradingPostOpensOn && week + 8 <= _day;

  /// The day the first week's cards come: a week after its world opens
  /// (day 22 for a game launched on a Monday).
  int get _tradingPostOpensOn {
    // This week's Monday, then the launch week's, as in [weekOf].
    final monday = _day - theme.weekday;
    return _cardsOn(monday - ((monday + 5) ~/ 7) * 7 + 6);
  }

  /// Every card a pack can hold: each challenger of the worlds that reached
  /// the Trading Post, with its role and stars there.
  @visibleForTesting
  List<TradingCard> get cardPool => _cardPool();

  /// Every card there is by today ([_hasCards]): the packs' weeks' and the
  /// campaign's newest, whose cards only medal packs hold.
  @visibleForTesting
  List<TradingCard> get cardsOut => [
    for (final world in _campaignWorlds.values)
      if (_hasCards(world.week)) ..._worldCards(world),
  ];

  List<TradingCard> _cardPool([int? day]) => [
    for (final world in _campaignWorlds.values)
      if (_cardsOn(world.week) <= (day ?? _day)) ..._worldCards(world),
  ];

  /// The newest week whose cards reached the Trading Post by [day]: the one
  /// whose cards its pack holds.
  int? _packWeekOn(int day) => [
    for (final world in _campaignWorlds.values)
      if (_cardsOn(world.week) <= day) world.week,
  ].fold<int?>(null, (newest, week) => newest == null ? week : max(newest, week));

  /// The days whose packs wait for you, oldest first: those of the last
  /// [TradingPost.packsKept] days, today included, you haven't opened,
  /// from the first one with cards on. Like the server's.
  List<int> get _waitingPacks => [
    for (var day = max(_tradingPostOpensOn, _day - TradingPost.packsKept + 1); day <= _day; day++)
      if (!_openedPacks.contains(day) && _cardPool(day).isNotEmpty) day,
  ];

  /// The medal packs waiting for you, as (week, stage), oldest world
  /// first: one for each stage you earned all three medals of, from the
  /// day its world opens ([_hasCards]), until you open it. Like the
  /// server's.
  List<(int, int)> get _medalPacks => [
    for (final week in _campaignProgress.keys.toList()..sort())
      if (_campaignWorlds.containsKey(week) && _hasCards(week))
        for (final stage in _campaignProgress[week]!.keys.toList()..sort())
          if (_campaignProgress[week]![stage]!.medals.length == CampaignMedal.values.length &&
              !_openedMedalPacks.contains((week, stage)))
            (week, stage),
  ];

  /// Gives you the hero [id], as if pulled in a summons.
  @visibleForTesting
  void ownHero(String id) {
    _owned.putIfAbsent(id, () => OwnedCard(_pool.firstWhere((c) => c.id == id)));
    notifyListeners();
  }

  /// Earns all three medals of [stage] of week [week]'s world, as if it was
  /// cleared that way.
  @visibleForTesting
  void earnAllMedals(int week, int stage) {
    _campaignProgress.putIfAbsent(week, () => {})[stage] = StageProgress(
      cleared: true,
      medals: CampaignMedal.values.toSet(),
    );
    notifyListeners();
  }

  List<TradingCard> _worldCards(CampaignWorld world) {
    final roles = <String, CardRole>{};
    final stars = <String, int>{};
    final cards = <String, CharacterCard>{};
    for (final stage in world.stages) {
      for (final fight in stage.fights) {
        for (final foe in fight.foes) {
          cards[foe.card.id] = foe.card;
          stars[foe.card.id] = foe.stars;
          if (roles[foe.card.id] != CardRole.boss) roles[foe.card.id] = CardRole.enemy;
        }
      }
      if (stage.fights.isNotEmpty) roles[stage.boss.lead.card.id] = CardRole.boss;
    }
    for (final stage in world.stages) {
      for (final dud in stage.gallery) {
        if (cards.containsKey(dud.card.id)) continue;
        cards[dud.card.id] = dud.card;
        stars[dud.card.id] = dud.stars;
        roles[dud.card.id] = CardRole.dud;
      }
    }
    final parts = _worldStarParts(world);
    return [
      for (final id in cards.keys)
        TradingCard(
          id: id,
          card: cards[id]!,
          week: world.week,
          day: _day,
          role: roles[id]!,
          stars: stars[id]!,
          rarity: CardRarity.ofRole(roles[id]!),
          theme: cards[id]!.scenery,
          // Numbered by the album ([_numbered]).
          season: 0,
          number: 0,
          boostStars: parts[id]?.$1 ?? 0,
          arenaStars: parts[id]?.$2 ?? 0,
        ),
    ];
  }

  @override
  TradingPostStatus? get tradingPost => server.isSpeed
      ? null
      : TradingPostStatus(
          opensOn: _tradingPostOpensOn,
          open: _day >= _tradingPostOpensOn,
          packs: _waitingPacks.length + _medalPacks.length,
          packWeek: _packWeekOn(_day),
          packWeeks: [
            for (final day in _waitingPacks) ?_packWeekOn(day),
            for (final (week, _) in _medalPacks) week,
          ],
          medalPacks: _medalPacks.length,
          nextCallsWeek: _nextCallsWeek,
          nextCallsOn: switch (_nextCallsWeek) {
            final week? => _cardsOn(week),
            null => null,
          },
          // Like online, only for those who may trade.
          tradeOffers: _tradeOffers,
          acceptedTrades: _acceptedTrades,
        );

  TradingPostCards _tradingPostCards([
    List<TradingCard> opened = const [],
    CharacterCard? recruited,
  ]) {
    final numbers = _album().$2;
    List<TradingCard> numbered(List<TradingCard> cards) => [
      for (final c in cards)
        switch (numbers[c.card.id]) {
          (final season, final number) => c.numbered(season, number),
          null => c,
        },
    ];
    return TradingPostCards(
      status: tradingPost!,
      cards: List.unmodifiable(numbered(_tradingCards)),
      opened: numbered(opened),
      calls: _callsToArms(),
      recruited: recruited,
    );
  }

  /// The heroes each world's week crowned, by character id, with the stars
  /// they were crowned with.
  final Map<int, Map<String, int>> _worldHeroes = {};

  /// Each world's challengers and heroes ranked for the album, by week;
  /// unrated ones aren't in it.
  final Map<int, Map<String, (int, double)>> _worldRanks = {};

  /// Each world's decided Arena, and how its heroes were crowned, by week.
  final Map<int, ArenaRanking> _worldArenas = {};
  final Map<int, Map<String, (AlbumCrown, int)>> _worldCrowns = {};

  /// A world's challengers' boost and Arena stars, by id.
  Map<String, (int, int)> _worldStarParts(CampaignWorld world) {
    final parts = <String, (int, int)>{};
    for (final stage in world.stages) {
      for (final fight in stage.fights) {
        for (final foe in fight.foes) {
          parts[foe.card.id] = (foe.entry.stars - Stars.challengerBase, foe.arenaStars);
        }
      }
    }
    for (final stage in world.stages) {
      for (final dud in stage.gallery) {
        parts.putIfAbsent(dud.card.id, () => (dud.stars - Stars.challengerBase, 0));
      }
    }
    return parts;
  }

  /// Like online, see `backend/app/album.py`.
  @override
  Future<List<AlbumEntry>> cardAlbum() async {
    if (server.isSpeed) throw UnsupportedError('This game has no Trading Post.');
    // For who else has a card.
    _openFriendPacks();
    _expireTrades();
    return _album().$1;
  }

  @override
  Future<List<AlbumEntry>> missingCards(CallToArms call) async => [
    for (final e in await cardAlbum())
      if (e.kind == AlbumKind.card && e.week == call.week && !_free(e.id)) e,
  ];

  /// Whether you have a card of the challenger [id] that isn't sleeved.
  bool _free(String id) => _tradingCards.any((c) => c.card.id == id && !c.sleeved);

  /// The album, and its cards' numbers (season and number) by challenger.
  (List<AlbumEntry>, Map<String, (int, int)>) _album() {
    final cardNumbers = <String, (int, int)>{};
    final positions = {for (final (i, p) in server.players.indexed) p.name: i};
    final setup =
        {
          for (final card in _pool)
            if (card.day == 0) card.id: card,
        }.values.toList()..sort(
          (a, b) => (positions[a.artist] ?? 0) != (positions[b.artist] ?? 0)
              ? (positions[a.artist] ?? 0).compareTo(positions[b.artist] ?? 0)
              : a.rarity.index.compareTo(b.rarity.index),
        );
    int copies(String id) => _owned[id]?.copies ?? 0;
    final album = [
      for (final (i, card) in setup.indexed)
        AlbumEntry(
          season: 0,
          number: i + 1,
          id: card.id,
          kind: AlbumKind.starter,
          day: 0,
          week: 0,
          title: card.title,
          subject: card.subject,
          artist: card.artist,
          copies: copies(card.id),
          card: copies(card.id) > 0 ? card : null,
          rarity: card.rarity,
        ),
    ];
    final numbers = <int, int>{};
    final weeks = [
      for (final world in _campaignWorlds.values)
        if (_hasCards(world.week)) world.week,
    ]..sort();
    for (final week in weeks) {
      final season = Seasons.of(weekOf(week));
      final ranks = _worldRanks[week] ?? const {};
      final parts = _worldStarParts(_campaignWorlds[week]!);
      final arena = {
        for (final c in _worldArenas[week]?.challengers ?? const <ArenaRanked>[]) c.card.id: c,
      };
      final mine = {for (final c in _myArena(week)) c.card.id: c};
      final crowns = _worldCrowns[week] ?? const {};
      final entries = <(int, (int, double), int, AlbumEntry, String?)>[];
      for (final card in _worldCards(_campaignWorlds[week]!)) {
        final held = _tradingCards.where((c) => c.card.id == card.card.id).length;
        final day = card.card.day + 2;
        entries.add((
          day,
          ranks[card.card.id] ?? (0, 0.0),
          card.stars,
          AlbumEntry(
            season: season,
            number: 0,
            id: card.card.id,
            kind: AlbumKind.card,
            day: day,
            week: week,
            title: card.card.title,
            subject: card.card.subject,
            artist: card.card.artist,
            theme: card.theme,
            copies: held,
            holders: _friends.where((f) => _copyToGive(f, card.card.id) != null).length,
            card: held > 0 ? card.card : null,
            role: card.role,
            stars: card.stars,
            cardRarity: card.rarity,
            promptAuthor: held > 0 ? _promptOf(card.card).$1.name : null,
            defaultPrompt: held > 0 && _promptOf(card.card).$2,
            boostStars: held > 0 ? parts[card.card.id]?.$1 : null,
            arenaStars: held > 0 ? parts[card.card.id]?.$2 : null,
            arena: held > 0 ? arena[card.card.id] : null,
            arenaMine: held > 0 ? mine[card.card.id] : null,
            arenaTotal: held > 0 && arena.containsKey(card.card.id) ? arena.length : null,
            arenaMineTotal: held > 0 && mine.containsKey(card.card.id) ? mine.length : null,
            own: held > 0 && card.card.artist == you.name,
            sleeved: _tradingCards.any((c) => c.card.id == card.card.id && c.sleeved),
          ),
          card.card.id,
        ));
      }
      for (final id in (_worldHeroes[week] ?? const <String, int>{}).keys) {
        final hero = _pool.where((c) => c.id == id).firstOrNull;
        if (hero == null) continue;
        final day = hero.day + 2;
        entries.add((
          day,
          ranks[id] ?? (3, 0.0),
          0,
          AlbumEntry(
            season: season,
            number: 0,
            id: id,
            kind: AlbumKind.hero,
            day: day,
            week: week,
            title: hero.title,
            subject: hero.subject,
            artist: hero.artist,
            theme: hero.scenery,
            copies: copies(id),
            card: copies(id) > 0 ? hero : null,
            rarity: hero.rarity,
            promptAuthor: copies(id) > 0 ? _promptOf(hero).$1.name : null,
            defaultPrompt: copies(id) > 0 && _promptOf(hero).$2,
            crown: copies(id) > 0 ? crowns[id]?.$1 : null,
            crownPlace: copies(id) > 0 ? crowns[id]?.$2 : null,
            arena: copies(id) > 0 ? arena[id] : null,
            arenaMine: copies(id) > 0 ? mine[id] : null,
            arenaTotal: copies(id) > 0 && arena.containsKey(id) ? arena.length : null,
            arenaMineTotal: copies(id) > 0 && mine.containsKey(id) ? mine.length : null,
            own: copies(id) > 0 && hero.artist == you.name,
            sleeved: _sleevedDays.contains(day),
          ),
          null,
        ));
      }
      entries.sort(
        (a, b) => a.$1 != b.$1
            ? a.$1.compareTo(b.$1)
            : a.$2.$1 != b.$2.$1
            ? a.$2.$1.compareTo(b.$2.$1)
            : a.$2.$2 != b.$2.$2
            ? a.$2.$2.compareTo(b.$2.$2)
            : a.$3.compareTo(b.$3),
      );
      for (final (_, _, _, e, id) in entries) {
        final number = numbers[season] = (numbers[season] ?? 0) + 1;
        album.add(e.withNumber(number));
        if (id != null) cardNumbers[id] = (season, number);
      }
    }
    return (album, cardNumbers);
  }

  /// The calls to arms drawn so far, by hero, frozen once drawn; and the
  /// ones you answered.
  final Map<String, CallToArms> _calls = {};
  final Set<String> _answered = {};

  /// The calls of every week that reached the Trading Post, drawn the first
  /// time they're asked for, the newest week's first: the ones you answered
  /// left out, those of heroes you have last, owned. Like online.
  List<CallToArms> _callsToArms() {
    final weeks = [
      for (final world in _campaignWorlds.values)
        if (_cardsOn(world.week) <= _day) world.week,
    ]..sort();
    for (final week in weeks) {
      // Like online, an army takes its hero's week's cards only.
      final weekCards = _worldCards(_campaignWorlds[week]!);
      for (final MapEntry(key: id, value: stars)
          in (_worldHeroes[week] ?? const <String, int>{}).entries) {
        if (_calls.containsKey(id) || !Army.sizes.containsKey(stars)) continue;
        final hero = _pool.where((c) => c.id == id).firstOrNull;
        if (hero == null) continue;
        final call = _drawCall(hero, stars, week, weekCards, Random(id.hashCode));
        if (call != null) _calls[id] = call;
      }
    }
    // The ones you answered left out, and those of heroes you have last.
    final calls = [
      for (final call in _calls.values)
        if (!_answered.contains(call.id)) call,
    ];
    bool owned(CallToArms call) => _owned.containsKey(call.hero.id);
    calls.sort(
      (a, b) => owned(a) != owned(b)
          ? (owned(a) ? 1 : 0) - (owned(b) ? 1 : 0)
          : b.week != a.week
          ? b.week.compareTo(a.week)
          : b.heroStars.compareTo(a.heroStars),
    );
    return [
      for (final call in calls)
        CallToArms(
          id: call.id,
          hero: call.hero,
          heroStars: call.heroStars,
          week: call.week,
          size: call.size,
          target: call.target,
          wanted: call.wanted,
          orders: call.orders,
          owned: owned(call),
        ),
    ];
  }

  /// A call to arms for [hero] that its [week]'s cards ([weekCards], the
  /// only ones its army takes) hold an army for, like online: fewer orders,
  /// then fewer wanted cards, then a lower target if none does. Without win
  /// rates here, so no rival or score to settle.
  CallToArms? _drawCall(
    CharacterCard hero,
    int stars,
    int week,
    List<TradingCard> weekCards,
    Random rng,
  ) {
    if (weekCards.isEmpty) return null;
    final cards = [for (final c in weekCards) ArmyCard.of(c)];
    final size = min(Army.sizes[stars]!, {for (final c in cards) c.theme}.length);
    final goal = Army.target(stars, [for (final c in weekCards) c.stars], size);
    final count = min(Army.distinct[stars]!, size);
    final orders = [
      ArmyOrder(kind: ArmyOrderKind.manyFaces, count: count),
      ArmyOrder(kind: ArmyOrderKind.manyHands, count: count),
      ArmyOrder(kind: ArmyOrderKind.kin, players: [hero.subject]),
      ArmyOrder(kind: ArmyOrderKind.artistsHand, players: [hero.artist]),
    ];
    final wantedByTheme = <DailyTheme, List<TradingCard>>{};
    for (final c in weekCards) {
      if (c.role != CardRole.boss) wantedByTheme.putIfAbsent(c.theme, () => []).add(c);
    }
    final wantedCount = min(Army.wanted, min(wantedByTheme.length, size - 1));
    CallToArms drawn(int n, int k, int target) {
      final themes = (wantedByTheme.keys.toList()..shuffle(rng)).take(n);
      final picked = (orders.toList()..shuffle(rng)).take(k).toList()
        ..sort((a, b) => orders.indexOf(a).compareTo(orders.indexOf(b)));
      return CallToArms(
        id: 'call-${hero.id}',
        hero: hero,
        heroStars: stars,
        week: week,
        size: size,
        target: target,
        wanted: [
          for (final theme in themes)
            switch (wantedByTheme[theme]![rng.nextInt(wantedByTheme[theme]!.length)]) {
              final c => WantedCard(
                card: c.card,
                role: c.role,
                stars: c.stars,
                rarity: c.rarity,
                theme: c.theme,
              ),
            },
        ],
        orders: picked,
      );
    }

    final tries = [
      for (var n = wantedCount; n >= 0; n--)
        for (var k = min(Army.orders[stars]!, orders.length); k >= 0; k--) (n, k),
    ];
    for (final (n, k) in tries) {
      for (var i = 0; i < 6; i++) {
        final call = drawn(n, k, goal);
        if (Army.solve(call, cards) != null) return call;
      }
    }
    for (final (n, k) in tries) {
      final call = drawn(n, k, 0);
      if (Army.solve(call, cards) case final army?) {
        final best = army.fold(0, (sum, c) => sum + c.stars);
        return drawn(n, k, min(goal, best));
      }
    }
    return null;
  }

  @override
  Future<List<TradingCard>> mockupArmy(CallToArms call) async {
    final world = _campaignWorlds[call.week] ?? (throw StateError('No such week.'));
    final weekCards = _worldCards(world);
    final army = Army.solve(call, [for (final c in weekCards) ArmyCard.of(c)]);
    if (army == null) throw StateError('No army answers this call.');
    final handed = [
      for (final (i, picked) in army.indexed)
        weekCards
            .firstWhere((c) => c.card.id == picked.id)
            .copy(id: 'card-army-${call.hero.id}-$_day-${_tradingCards.length}-$i', day: _day),
    ];
    _tradingCards.insertAll(0, handed);
    notifyListeners();
    return handed;
  }

  /// Album [day]'s cards and crowned heroes, as the album shows them.
  Future<List<AlbumEntry>> _albumDay(int day) async => [
    for (final e in await cardAlbum())
      if (e.season > 0 && e.day == day) e,
  ];

  @override
  Future<void> mockupCompleteDay(int day) async {
    final entries = await _albumDay(day);
    if (!entries.any((e) => e.kind == AlbumKind.card)) {
      throw StateError('No such day at the Trading Post.');
    }
    for (final e in entries) {
      if (e.owned) continue;
      if (e.kind == AlbumKind.card) {
        final world = _campaignWorlds[e.week]!;
        final card = _worldCards(world).firstWhere((c) => c.card.id == e.id);
        _tradingCards.insert(
          0,
          card.copy(id: 'card-day-$day-$_day-${_tradingCards.length}', day: _day),
        );
      } else if (_pool.where((c) => c.id == e.id).firstOrNull case final hero?) {
        _owned[hero.id] = OwnedCard(hero);
      }
    }
    notifyListeners();
  }

  @override
  Future<TradingPostCards> sendArmy(CallToArms call, List<TradingCard> army) async {
    if (tradingPost == null) throw StateError('No Trading Post here.');
    if (_answered.contains(call.id)) throw StateError('You already answered this call.');
    if (_owned.containsKey(call.hero.id)) throw StateError('You already have this hero.');
    // By id: the cards it hands out carry their album number.
    final ids = {for (final c in army) c.id};
    if (!ids.every((id) => _tradingCards.any((c) => c.id == id))) {
      throw StateError("Those aren't all your cards.");
    }
    if (_tradingCards.any((c) => ids.contains(c.id) && c.sleeved)) {
      throw StateError('Sleeved cards stay in their sleeve: send a duplicate.');
    }
    final unmet = call.problems([for (final c in army) ArmyCard.of(c)]);
    if (unmet.isNotEmpty) throw StateError("The army doesn't meet the call: ${unmet.join(', ')}");
    _tradingCards.removeWhere((c) => ids.contains(c.id));
    _cancelTradesHolding(ids);
    _answered.add(call.id);
    final hero = _pool.where((c) => c.id == call.hero.id).firstOrNull ?? call.hero;
    _owned[hero.id] = OwnedCard(hero);
    notifyListeners();
    return _tradingPostCards(const [], hero);
  }

  @override
  Future<TradingPostCards> tradingPostCards() async {
    if (tradingPost == null) throw StateError('No Trading Post here.');
    return _tradingPostCards();
  }

  @override
  Future<TradingPostCards> openCardPack() async {
    if (tradingPost == null) throw StateError('No Trading Post here.');
    // The oldest pack waiting, as it was its own day, then the medal packs.
    final int day;
    final List<TradingCard> pool;
    final String id;
    if (_waitingPacks.firstOrNull case final waiting?) {
      (day, pool, id) = (waiting, _cardPool(waiting), 'card-$waiting');
      _openedPacks.add(day);
    } else {
      final (week, stage) = _medalPacks.firstOrNull ?? (throw StateError('No pack to open.'));
      (day, pool, id) = (_day, _worldCards(_campaignWorlds[week]!), 'card-medals-$week-$stage');
      _openedMedalPacks.add((week, stage));
    }
    final rng = Random(day * 7919 + _tradingCards.length);
    final opened = [
      for (final (slot, card) in TradingPost.drawPack(
        pool,
        (c) => c.week,
        (c) => c.stars,
        rng,
      ).indexed)
        switch (card) {
          final card => TradingCard(
            id: '$id-$slot',
            card: card.card,
            week: card.week,
            day: day,
            role: card.role,
            stars: card.stars,
            rarity: card.rarity,
            theme: card.theme,
            season: 0,
            number: 0,
            boostStars: card.boostStars,
            arenaStars: card.arenaStars,
          ),
        },
    ];
    _tradingCards.insertAll(0, opened);
    notifyListeners();
    return _tradingPostCards(opened);
  }

  // Trades between players ----------------------------------------------------

  /// Every trade put up on the server, newest first.
  final List<_MockTrade> _trades = [];

  /// Your friends' cards, by player id, and the day through which their
  /// packs are opened: each opens every day's pack the day it comes.
  final Map<String, List<TradingCard>> _friendCards = {};
  final Map<String, int> _friendPacksThrough = {};

  /// The days your friends put up their trades: a couple a day.
  final Set<int> _friendTradeDays = {};

  List<Player> get _friends => [
    for (final p in server.players)
      if (!p.isYou) p,
  ];

  /// Opens your friends' packs up to today, like yours.
  void _openFriendPacks() {
    for (final (i, friend) in _friends.indexed) {
      final cards = _friendCards.putIfAbsent(friend.id, () => []);
      final from = (_friendPacksThrough[friend.id] ?? _tradingPostOpensOn - 1) + 1;
      for (var day = from; day <= _day; day++) {
        final pool = _cardPool(day);
        if (pool.isEmpty) continue;
        final rng = Random(day * 104729 + i);
        cards.insertAll(0, [
          for (final (slot, card) in TradingPost.drawPack(
            pool,
            (c) => c.week,
            (c) => c.stars,
            rng,
          ).indexed)
            card.copy(id: 'card-${friend.id}-$day-$slot', day: day),
        ]);
      }
      _friendPacksThrough[friend.id] = _day;
    }
  }

  /// The cards of [owner] (null for you) up in their open trades.
  Set<String> _upForTrade(Player? owner) => {
    for (final t in _trades)
      if (t.isOpen && t.owner.id == (owner ?? you).id) t.offered.id,
  };

  /// The card [owner] (null for you) would give for a trade wanting
  /// [wantedId]: a copy not up in a trade of theirs.
  TradingCard? _copyToGive(Player? owner, String wantedId) {
    final up = _upForTrade(owner);
    final cards = owner == null ? _tradingCards : _friendCards[owner.id] ?? const [];
    return cards
        .where((c) => c.card.id == wantedId && !up.contains(c.id) && !c.sleeved)
        .firstOrNull;
  }

  /// A day in the mockup stands for the trades' 24 hours: the open trades
  /// of earlier days expire.
  void _expireTrades() {
    for (final t in _trades) {
      if (t.isOpen && t.day < _day) t.close(TradeStatus.expired, _day);
    }
  }

  /// A couple of friends put up a trade each, once a day: one of their
  /// cards for a card of the album, often one you have.
  void _friendTrades() {
    if (_friendTradeDays.contains(_day)) return;
    _friendTradeDays.add(_day);
    final album = [
      for (final e in _album().$1)
        if (e.kind == AlbumKind.card) e,
    ];
    if (album.isEmpty) return;
    final rng = Random(_day * 31);
    final friends = _friends.where((f) => (_friendCards[f.id] ?? const []).isNotEmpty).toList()
      ..shuffle(rng);
    for (final friend in friends.take(2)) {
      final up = _upForTrade(friend);
      final theirs = _friendCards[friend.id]!.where((c) => !up.contains(c.id)).toList();
      if (theirs.isEmpty) continue;
      final offered = theirs[rng.nextInt(theirs.length)];
      final owned = album.where((e) => e.owned && e.id != offered.card.id).toList();
      final any = album.where((e) => e.id != offered.card.id).toList();
      final from = owned.isNotEmpty && rng.nextBool() ? owned : any;
      if (from.isEmpty) continue;
      _trades.insert(
        0,
        _MockTrade(
          id: 'trade-${_trades.length + 1}',
          owner: friend,
          offered: offered,
          wantedId: from[rng.nextInt(from.length)].id,
          day: _day,
        ),
      );
    }
  }

  /// Your friends accept your open trades once you look at the trades
  /// again, or the next day (those put up [before] it), when one of them has
  /// a copy of the card you want.
  void _friendsAccept({int? before}) {
    for (final t in _trades) {
      if (!t.isOpen || t.owner.id != you.id) continue;
      if (before != null && t.day >= before) continue;
      for (final friend in _friends) {
        final copy = _copyToGive(friend, t.wantedId);
        if (copy == null) continue;
        _swap(t, accepter: friend, given: copy);
        break;
      }
    }
  }

  /// [trade]'s cards change hands: [accepter] gives [given] for its card.
  void _swap(_MockTrade trade, {required Player accepter, required TradingCard given}) {
    List<TradingCard> cardsOf(Player p) => p.id == you.id ? _tradingCards : _friendCards[p.id]!;
    cardsOf(trade.owner)
      ..removeWhere((c) => c.id == trade.offered.id)
      ..insert(0, given);
    cardsOf(accepter)
      ..removeWhere((c) => c.id == given.id)
      ..insert(0, trade.offered);
    trade.close(TradeStatus.accepted, _day, receiver: accepter, received: given);
  }

  /// The other players' open trades you can accept.
  int get _tradeOffers {
    if (server.isSpeed || _day < _tradingPostOpensOn) return 0;
    // Overnight, before today's packs: the notification board tells.
    _friendsAccept(before: _day);
    _expireTrades();
    _openFriendPacks();
    _friendTrades();
    return _tradeBoard().forYou.length;
  }

  /// Your trades that were accepted, until you've seen it.
  List<AcceptedTrade> get _acceptedTrades => [
    for (final t in _trades)
      if (t.status == TradeStatus.accepted && t.owner.id == you.id && !t.seen)
        AcceptedTrade(
          id: t.id,
          receiver: t.receiver!,
          gave: t.offered.card.title,
          got: t.received!.card.title,
        ),
  ];

  @override
  Future<void> seeTrades(List<AcceptedTrade> trades) async {
    final ids = {for (final t in trades) t.id};
    for (final t in _trades) {
      if (ids.contains(t.id)) t.seen = true;
    }
    notifyListeners();
  }

  /// The trades you may still take part in today: a trade counts the day
  /// it's put up, for the player who put it up, and the day it's accepted,
  /// for the one who accepts it.
  int get _tradesLeft => max(
    0,
    TradingPost.tradesPerDay -
        _trades
            .where(
              (t) =>
                  (t.owner.id == you.id && t.day == _day) ||
                  (t.receiver?.id == you.id && t.answeredDay == _day),
            )
            .length,
  );

  TradeBoard _tradeBoard() {
    final (album, numbers) = _album();
    final entries = {for (final e in album) e.id: e};
    TradingCard numbered(TradingCard c) => switch (numbers[c.card.id]) {
      (final season, final number) => c.numbered(season, number),
      null => c,
    };
    return TradeBoard(
      tradesLeft: _tradesLeft,
      trades: [
        for (final t in _trades)
          if (t.isOpen ||
              (!t.renewed &&
                  (t.owner.id == you.id || t.receiver?.id == you.id) &&
                  t.answeredDay! > _day - 3))
            Trade(
              id: t.id,
              owner: t.owner,
              mine: t.owner.id == you.id,
              offered: numbered(t.offered),
              wanted: entries[t.wantedId]!,
              status: t.status,
              expiresAt: t.expiresAt,
              canAccept: t.isOpen && t.owner.id != you.id && _copyToGive(null, t.wantedId) != null,
              receiver: t.receiver,
              received: switch (t.received) {
                final card? => numbered(card),
                null => null,
              },
              answeredDay: t.answeredDay,
            ),
      ],
      cards: [for (final c in _tradingCards) numbered(c)],
    );
  }

  @override
  Future<TradeBoard> trades() async {
    if (tradingPost == null) throw StateError('No Trading Post here.');
    _tradeOffers;
    _friendsAccept();
    notifyListeners();
    return _tradeBoard();
  }

  /// Like online, see `backend/app/sleeves.py`.
  @override
  Future<SleevedDay> sleeveDay(int day) async {
    if (tradingPost == null) throw StateError('No Trading Post here.');
    _tradeOffers;
    if (_sleevedDays.contains(day)) throw StateError('You already sleeved that day.');
    final entries = await _albumDay(day);
    final wanted = {
      for (final e in entries)
        if (e.kind == AlbumKind.card) e.id,
    };
    if (wanted.isEmpty) throw StateError('No such day at the Trading Post.');
    final heroes = entries.where((e) => e.kind == AlbumKind.hero).toList();
    final up = _upForTrade(null);
    // The oldest copy of each, one not up in a trade if there's one.
    final chosen = <String, TradingCard>{};
    for (final c in [..._tradingCards]..sort((a, b) => a.day.compareTo(b.day))) {
      if (c.sleeved || !wanted.contains(c.card.id)) continue;
      final best = chosen[c.card.id];
      if (best == null || (up.contains(best.id) && !up.contains(c.id))) chosen[c.card.id] = c;
    }
    final missing = wanted.length - chosen.length;
    if (missing > 0) {
      throw StateError("You're missing $missing of the day's ${wanted.length} cards.");
    }
    final missingHeroes = heroes.where((h) => !h.owned).length;
    if (missingHeroes > 0) {
      throw StateError("You're missing $missingHeroes of the day's ${heroes.length} heroes.");
    }
    final ids = {for (final c in chosen.values) c.id};
    var withdrawn = 0;
    for (final t in _trades) {
      if (t.isOpen && t.owner.id == you.id && ids.contains(t.offered.id)) {
        t.close(TradeStatus.withdrawn, _day);
        withdrawn++;
      }
    }
    for (final (i, c) in _tradingCards.indexed) {
      if (ids.contains(c.id)) _tradingCards[i] = c.copy(sleeved: true);
    }
    _sleevedDays.add(day);
    _stars += TradingPost.sleeveStars;
    notifyListeners();
    return SleevedDay(
      day: day,
      stars: TradingPost.sleeveStars,
      withdrawn: withdrawn,
      album: await cardAlbum(),
    );
  }

  @override
  Future<TradeNeeds> tradeNeeds(AlbumEntry wanted) async {
    _openFriendPacks();
    _expireTrades();
    final givers = [
      for (final friend in _friends)
        if (_copyToGive(friend, wanted.id) != null)
          {for (final card in _friendCards[friend.id]!) card.card.id},
    ];
    return TradeNeeds(
      holders: givers.length,
      missing: {
        for (final id in {for (final card in _tradingCards) card.card.id})
          id: givers.where((cards) => !cards.contains(id)).length,
      },
    );
  }

  @override
  Future<TradeBoard> offerTrade(TradingCard offered, AlbumEntry wanted) async {
    _tradeOffers;
    if (wanted.kind != AlbumKind.card) throw StateError('No such card at the Trading Post.');
    _putUp(offered, wanted.id);
    notifyListeners();
    return _tradeBoard();
  }

  /// Puts up your card [offered] for a copy of [wantedId], in the place of
  /// your trade [renewed] if it's a renewal.
  void _putUp(TradingCard offered, String wantedId, {_MockTrade? renewed}) {
    if (!_tradingCards.any((c) => c.id == offered.id)) {
      throw StateError("That isn't your card any more.");
    }
    if (_tradingCards.any((c) => c.id == offered.id && c.sleeved)) {
      throw StateError('That card is sleeved: only its duplicates trade.');
    }
    if (_trades.any(
      (t) => t != renewed && t.isOpen && t.owner.id == you.id && t.offered.id == offered.id,
    )) {
      throw StateError('That card is up in another trade of yours.');
    }
    if (wantedId == offered.card.id) throw StateError("That's the same card.");
    if (_tradesLeft == 0) {
      throw StateError("You've made your ${TradingPost.tradesPerDay} trades for today.");
    }
    _trades.insert(
      0,
      _MockTrade(
        id: 'trade-${_trades.length + 1}',
        owner: you,
        offered: offered,
        wantedId: wantedId,
        day: _day,
      ),
    );
    renewed
      ?..renewed = true
      ..close(TradeStatus.withdrawn, _day);
  }

  @override
  Future<TradeBoard> answerTrade(Trade trade, TradeAnswer answer) async {
    _tradeOffers;
    final t = _trades.where((t) => t.id == trade.id).firstOrNull;
    if (t == null || !(t.isOpen || answer == TradeAnswer.renew)) {
      throw StateError("That trade isn't open any more.");
    }
    switch (answer) {
      case TradeAnswer.accept:
        if (t.owner.id == you.id) throw StateError("That's your own trade.");
        if (_tradesLeft == 0) {
          throw StateError("You've made your ${TradingPost.tradesPerDay} trades for today.");
        }
        final given =
            _copyToGive(null, t.wantedId) ??
            (throw StateError("You don't have that card to give."));
        _swap(t, accepter: you, given: given);
        _stars += TradingPost.tradeAcceptStars;
      case TradeAnswer.withdraw:
        if (t.owner.id != you.id) throw StateError("That trade isn't yours.");
        t.close(TradeStatus.withdrawn, _day);
      case TradeAnswer.renew:
        if (t.owner.id != you.id) throw StateError("That trade isn't yours.");
        final lately = t.status == TradeStatus.expired && t.answeredDay! > _day - 3;
        if (!t.isOpen && !lately) throw StateError("That trade can't be renewed any more.");
        _putUp(t.offered, t.wantedId, renewed: t);
    }
    notifyListeners();
    return _tradeBoard();
  }

  void _cancelTradesHolding(Set<String> ids) {
    for (final t in _trades) {
      if (t.isOpen && ids.contains(t.offered.id)) t.close(TradeStatus.cancelled, _day);
    }
  }

  @override
  Future<CampaignFightResult> campaignFight(
    CampaignWorld world,
    CampaignStage stage,
    List<OwnedCard> fighters,
  ) async {
    final current = _world(world.week);
    final st = current.stages[stage.number - 1];
    if (!current.isOpen(st)) throw ArgumentError('Clear the stage before it first.');
    final progress = current.progressOf(st);
    if (Campaign.problem(st, progress, fighters) case final problem?) throw ArgumentError(problem);
    final index = progress.attempt.length;
    final fight = Campaign.fight(
      id: 'campaign-${world.week}-${st.number}-$index-${_random.nextInt(1 << 20)}',
      owner: you,
      day: _day,
      world: current,
      fight: st.fights[index],
      fighters: fighters,
      ability: index == st.fights.length - 1 ? st.ability : null,
    );
    final attempt = [...progress.attempt, fight];
    final stages = _campaignProgress.putIfAbsent(world.week, () => {});
    if (!fight.fightersWin || attempt.length < st.fights.length) {
      stages[st.number] = StageProgress(
        cleared: progress.cleared,
        medals: progress.medals,
        attempt: attempt,
        support: progress.support,
      );
      notifyListeners();
      return CampaignFightResult(world: _world(world.week), fight: fight);
    }
    // The last fight won: the stage is cleared, and the attempt is over.
    final medals = Campaign.medals(st, attempt).difference(progress.medals);
    final pulls = progress.cleared ? 0 : Campaign.stagePulls;
    stages[st.number] = StageProgress(cleared: true, medals: {...progress.medals, ...medals});
    final result = CampaignFightResult(
      world: _world(world.week),
      fight: fight,
      cleared: true,
      pulls: pulls,
      medals: medals,
      // The last medal: the stage's card pack, unless it was opened before.
      cardPack:
          medals.isNotEmpty &&
          progress.medals.length + medals.length == CampaignMedal.values.length &&
          !_openedMedalPacks.contains((world.week, st.number)),
    );
    _tickets += pulls;
    _stars += result.stars;
    notifyListeners();
    return result;
  }

  @override
  Future<CampaignWorld> campaignRetry(CampaignWorld world, CampaignStage stage) async {
    final stages = _campaignProgress.putIfAbsent(world.week, () => {});
    final progress = stages[stage.number] ?? StageProgress.none;
    stages[stage.number] = StageProgress(cleared: progress.cleared, medals: progress.medals);
    notifyListeners();
    return _world(world.week);
  }

  /// The id of the hero you share; null for none.
  String? _sharedHeroId;

  /// The hero each friend shares, by their id: picked the first time it's
  /// asked, the rarest drawings of the pool first, none portraying its
  /// owner, a different one each. Nobody borrows yours in the mockup.
  final Map<String, String> _friendsShared = {};

  @override
  CampaignSharing get campaignSharing {
    if (server.isSpeed) return CampaignSharing.none;
    final friends = [
      for (final p in server.players)
        if (!p.isYou) p,
    ];
    if (_friendsShared.isEmpty) {
      final cards = [..._pool]
        ..sort((a, b) {
          final byRarity = b.rarity.stars.compareTo(a.rarity.stars);
          return byRarity != 0 ? byRarity : a.id.compareTo(b.id);
        });
      for (final friend in friends) {
        final card = cards
            .where((c) => c.subject != friend.name && !_friendsShared.containsValue(c.id))
            .firstOrNull;
        if (card != null) _friendsShared[friend.id] = card.id;
      }
    }
    final byId = {for (final c in _pool) c.id: c};
    final yours = _sharedHeroId == null ? null : _owned[_sharedHeroId];
    return CampaignSharing(
      yours: yours == null ? null : SharedHero(owner: you, hero: yours),
      others: [
        for (final friend in friends)
          if (byId[_friendsShared[friend.id]] case final card?)
            SharedHero(owner: friend, hero: OwnedCard(card), owned: _owned.containsKey(card.id)),
      ],
    );
  }

  @override
  Future<CampaignSharing> shareCampaignHero(OwnedCard? hero) async {
    if (hero != null && !_owned.containsKey(hero.card.id)) {
      throw ArgumentError('Share a hero you own.');
    }
    _sharedHeroId = hero?.card.id;
    notifyListeners();
    return campaignSharing;
  }

  @override
  Future<CampaignWorld> campaignSupport(
    CampaignWorld world,
    CampaignStage stage,
    SharedHero? support,
  ) async {
    final current = _world(world.week);
    final st = current.stages[stage.number - 1];
    if (!current.isOpen(st)) throw ArgumentError('Clear the stage before it first.');
    final progress = current.progressOf(st);
    if (!progress.canPickSupport) {
      throw ArgumentError("Pick a supporting hero before the stage's first fight.");
    }
    SharedHero? picked;
    if (support != null) {
      picked = campaignSharing.others.where((s) => s.owner.id == support.owner.id).firstOrNull;
      if (picked == null) throw ArgumentError('${support.owner.name} shares no hero.');
      if (picked.owned) throw ArgumentError("You own this hero: borrow one you don't have.");
    }
    _campaignProgress.putIfAbsent(world.week, () => {})[st.number] = StageProgress(
      cleared: progress.cleared,
      medals: progress.medals,
      support: picked,
    );
    notifyListeners();
    return _world(world.week);
  }

  List<HurryPlan> _incomingHurries = const [];
  @override
  List<HurryPlan> get incomingHurries => _incomingHurries;

  @override
  Player? get hurrySentTo => _hurrySentTo;
  Player? _hurrySentTo;

  @override
  String? get hurryMessage => _hurryMessage;
  String? _hurryMessage;

  void _startDay() {
    _day++;
    _theme = _days.themeOf(_day);
    _hurrySentTo = null;
    _hurryMessage = null;
    _incomingHurries = promptToDraw == null ? const [] : _days.hurries(_day);
    // A new week: last week's finale crowns its weekly heroes, who join
    // the pool with their new rarities.
    if (!server.isSpeed && _days.weekStart(_day) == _day && _day > 7) {
      final heroes = _week(_day - 1).heroes;
      for (final hero in heroes) {
        _crowned[hero.card.id] = hero.heroRarity!;
        _pool.removeWhere((c) => c.id == hero.card.id);
        _pool.add(_asCrowned(hero.card));
      }
      _weeklyHeroes = [
        for (final hero in heroes)
          WeeklyHero(
            card: _asCrowned(hero.card),
            day: _day - 1,
            stars: hero.stars,
            place: hero.place!,
          ),
      ];
      // The Arena voted on last week, of the week before's challengers,
      // crowns its winners too.
      if (_day > 14) {
        final arena = _decideArena(_day - 8);
        _latestArena = arena;
        // Its challengers become a campaign world, frozen from now on.
        _campaignWorlds[arena.week] = _generateWorld(arena);
        _worldHeroes[arena.week] = {
          for (final hero in _week(arena.week).heroes) hero.card.id: hero.heroRarity!.stars,
          for (final winner in arena.winners) winner.card.id: winner.winnerRarity!.stars,
        };
        // The album's order, like online: unrated, by rating, the winners
        // 3rd to 1st, the weekly hero.
        _worldArenas[arena.week] = arena;
        _worldCrowns[arena.week] = {
          for (final hero in _week(arena.week).heroes)
            hero.card.id: (AlbumCrown.week, hero.place ?? 1),
          for (final winner in arena.winners) winner.card.id: (AlbumCrown.arena, winner.place),
        };
        _worldRanks[arena.week] = {
          for (final c in arena.challengers)
            if (c.qualified) c.card.id: (1, c.rating),
          for (final winner in arena.winners) winner.card.id: (2, -winner.place.toDouble()),
          for (final hero in _week(arena.week).heroes) hero.card.id: (3, 0.0),
        };
        for (final winner in arena.winners) {
          _crowned[winner.card.id] = winner.winnerRarity!;
          _pool.removeWhere((c) => c.id == winner.card.id);
          _pool.add(_asCrowned(winner.card));
        }
        _arenaWinners = [
          for (final winner in arena.winners)
            ArenaWinner(card: _asCrowned(winner.card), week: arena.week, place: winner.place),
        ];
      }
      // Last week's trophies you won, as gifts on the notification board.
      for (final stat in _playerStats(StatPeriod.lastWeek)?.stats ?? const <PlayerStat>[]) {
        if (!stat.players.any((p) => p.player.isYou && p.first)) continue;
        _gifts.add(
          Gift(
            id: 'trophy-${stat.kind.key}-${_day - 1}',
            message: 'Trophy: ${stat.kind.label} in week ${weekOf(_day - 1)}!',
            pulls: 0,
            stars: StarRewards.weekStat,
            sentAt: DateTime.now(),
          ),
        );
      }
    }
  }

  /// The challengers you drew, boosted or fought, newest first. Yours had
  /// one fight once fought, two days after: the [challengerWins] days' ones
  /// won it.
  @override
  List<ChallengerRecord> get challengers {
    // Like online, only the ones you drew (for now).
    final encountered = <CharacterCard>{..._yourChallengers.values};
    ChallengerRecord record(CharacterCard card) {
      // Fought once, two days after it was drawn; the challengerWins days' ones won.
      final fights = _day > card.day + 2 ? 1 : 0;
      final wins = fights > 0 && challengerWins(card.day) ? 1 : 0;
      // Like online, the artist collects a won fight's victory stars; the
      // mockup doesn't play that fight out, so it pays like one given up.
      final stars = wins > 0 ? Stars.victory(0, Stars.ofChallenger(_boostStars(card))) : 0;
      final collected = _collectedChallengers.contains(card.id);
      return ChallengerRecord(
        card: card,
        fights: fights,
        wins: wins,
        starsToCollect: collected ? 0 : stars,
        starsCollected: collected ? stars : 0,
      );
    }

    return [
      for (final card in encountered.toList()..sort((a, b) => b.day.compareTo(a.day))) record(card),
    ];
  }

  /// Your challengers whose stars you collected.
  final Set<String> _collectedChallengers = {};

  /// The achievements whose stars you collected, by key.
  final Set<String> _collectedAchievements = {};

  /// Like online, worked out from your collection and your fights.
  @override
  List<Achievement> get achievements => AchievementRewards.of(
    players: server.players,
    pool: _pool,
    owned: _owned.keys.toSet(),
    fights: [
      // Giving up against an unwinnable challenger counts for nothing here,
      // nor do wins held for a One more chain; a forfeited one is a loss.
      for (final day in _yourFights.keys.toList()..sort())
        for (final fight in _chainOn(day))
          if (!fight.unwinnable && !fight.held)
            (
              fighters: fight.fighterTotal,
              challenger: fight.forfeited ? fight.fighterTotal : fight.challengerTotal,
            ),
    ],
    collected: _collectedAchievements,
    speed: server.isSpeed,
  );

  @override
  Future<void> collectAchievement(Achievement achievement) async {
    final reached = achievements
        .where((a) => a.key == achievement.key && a.collectable)
        .firstOrNull;
    if (reached == null) return;
    _collectedAchievements.add(reached.key);
    _stars += reached.stars;
    notifyListeners();
  }

  @override
  Future<void> collectChallengerStars(ChallengerRecord challenger) async {
    final record = challengers.where((r) => r.card.id == challenger.card.id).firstOrNull;
    if (record == null || record.starsToCollect == 0) return;
    _collectedChallengers.add(challenger.card.id);
    _stars += record.starsToCollect;
    notifyListeners();
  }

  /// Like online, the days before today with fights: two days after
  /// friends drew challengers. A speed session plays them all on its
  /// launch date.
  @override
  Future<List<FightDay>> fightDays({bool refresh = false}) async => [
    for (var day = _day - 1; day >= LoopStep.fight; day--)
      if (_drawnOn(day - 2) && (await fightsOn(day)).isNotEmpty)
        FightDay(day: day, date: server.isSpeed ? _days.dateOf(1) : _days.dateOf(day)),
  ];

  /// The fights of [day] you may replay, against the challengers drawn two
  /// days before. Like online, everyone who draws fights, whether they drew that day or
  /// not: you (or chance for you) against the fourth friend's challenger,
  /// and each friend who drew against the next challenger that isn't their
  /// own and nobody fights yet. Without yours, one is fought twice. Like in
  /// the ranking, the challengers drawn on [challengerWins] days won theirs.
  @override
  Future<List<FightSetup>> fightsOn(int day) async => [
    // Like online, only yours to replay: the one you picked the fighters for
    // and the ones against your challenger.
    for (final fight in _allFightsOn(day))
      if (fight == _yourFights[day] || fight.challenger.artist == you.name) fight,
    ...?_oneMore[day],
  ];

  /// Everyone's fights of [day], see [fightsOn].
  List<FightSetup> _allFightsOn(int day) {
    if (day >= _day || !_drawnOn(day - 2)) return const [];
    final drawn = day - 2;
    final friendsDrawn = [
      for (var slot = 0; slot < DemoDays.slots; slot++) _challenger(drawn, slot),
    ];
    final yours = friendsDrawn.last;
    final others = [...friendsDrawn.take(DemoDays.slots - 1), ?_yourChallengers[drawn]];
    final fought = <String>{};
    final fights = [_yourFights[day] ?? _cannedFight(day, yours, you, byChance: true)];
    for (final (i, drew) in friendsDrawn.indexed) {
      final friend = _days.friends.firstWhere((p) => p.name == drew.artist);
      final candidates = [
        for (var k = 0; k < others.length; k++) others[(i + k) % others.length],
      ].where((c) => c.artist != friend.name);
      final challenger = candidates.firstWhere(
        (c) => !fought.contains(c.id),
        orElse: () => candidates.first,
      );
      fought.add(challenger.id);
      // Now and then a friend picks no fighters and chance sends a team.
      fights.add(
        _cannedFight(day, challenger, friend, byChance: Random(day * 149 + i).nextInt(4) == 0),
      );
    }
    return fights;
  }

  /// Made-up hurries that hit on [day], as (sender, target): from day 2
  /// on, now and then from each player to another, the same for a day.
  List<(Player, Player)> _demoHurries(int day) {
    if (day < 2 || day >= _day) return const [];
    final players = server.players;
    return [
      for (final (i, sender) in players.indexed)
        if (Random(day * 131 + i).nextInt(3) > 0)
          (
            sender,
            [...players.where((p) => p.id != sender.id)][Random(
              day * 137 + i,
            ).nextInt(players.length - 1)],
          ),
    ];
  }

  /// The days of last week, or null before the first week is over.
  (int, int)? get _lastWeek {
    final weekStart = _days.weekStart(_day);
    final to = weekStart - 1;
    return to < 7 ? null : (max(weekStart - 7, 1), to);
  }

  /// Like online: all of [player]'s fights last week, won or lost, picked
  /// or by chance, and who sent the hurries that hit them.
  PlayerWeekDetails? _playerWeek(Player player) {
    if (server.isSpeed) return null;
    final (from, to) = _lastWeek ?? (0, 0);
    if (to == 0) return null;
    return PlayerWeekDetails(
      player: player,
      fromDay: from,
      toDay: to,
      fights: [
        for (var day = from; day <= to; day++)
          for (final fight in _allFightsOn(day))
            if (fight.owner.id == player.id) fight,
      ],
      hurries: [
        for (var day = from; day <= to; day++)
          for (final (sender, target) in _demoHurries(day))
            if (target.id == player.id)
              ReceivedHurry(day: day, date: _days.dateOf(day), sender: sender),
      ],
    );
  }

  @override
  Future<PlayerWeekDetails?> playerWeek(Player player, {bool refresh = false}) async =>
      _playerWeek(player);

  /// A friend's (or chance's) fighters from the pool against [challenger]:
  /// too weak to beat it if it was drawn on a [challengerWins] day, strong
  /// enough if not. Each fighter portrays a different player, none of them
  /// the challenger's. [byChance] when chance picked them.
  FightSetup _cannedFight(
    int day,
    CharacterCard challenger,
    Player owner, {
    bool byChance = false,
  }) {
    final challengerStars = Stars.ofChallenger(_boostStars(challenger));
    final win = !challengerWins(challenger.day);
    final shuffled = [..._pool]..shuffle(Random('${challenger.id}-${owner.id}'.hashCode));
    final order = {for (final (i, c) in shuffled.indexed) c.id: i};
    // Strongest first to win, weakest first to lose.
    final cards = shuffled
      ..sort((a, b) {
        final byStars = win
            ? b.rarity.stars.compareTo(a.rarity.stars)
            : a.rarity.stars.compareTo(b.rarity.stars);
        return byStars != 0 ? byStars : order[a.id]!.compareTo(order[b.id]!);
      });
    final team = <CharacterCard>[];
    for (final card in cards) {
      if (team.length == FightSetup.maxFighters) break;
      final stars = Stars.ofTeam(team.map((c) => c.rarity));
      if (win
          ? stars > challengerStars
          : team.isNotEmpty && stars + card.rarity.stars > challengerStars) {
        break;
      }
      if (card.subject == challenger.subject || team.any((c) => c.subject == card.subject)) {
        continue;
      }
      team.add(card);
    }
    return FightSetup(
      id: 'demo-fight-$day-${owner.id}',
      owner: owner,
      challenger: challenger,
      fighters: [for (final card in team) FighterEntry(card: card)],
      day: day,
      boostStars: _boostStars(challenger),
      byChance: byChance,
    );
  }

  @override
  bool get canAdvanceDay => !sessionOver;

  /// The days you started, else the ones on the demo days' dates: never
  /// both, or they'd add up to more days than online.
  @override
  bool isChristmas(int day) {
    final from = _christmasFrom;
    if (from != null) return day >= from && day < from + Christmas.days;
    return Christmas.isOn(_days.dateOf(server.isSpeed ? 1 : day));
  }

  @override
  bool get canStartChristmas => canAdvanceDay && !isChristmas(_day);

  @override
  Future<void> startChristmas() {
    _christmasFrom = _day + 1;
    return advanceDay();
  }

  @override
  bool get promptsToday => _promptsOn(_day);

  /// The mockup's days only move on when you skip ahead.
  @override
  DateTime? get dayEndsAt => null;

  @override
  bool get sessionOver => server.isSpeed && _day > SpeedMode.days.length;

  /// Your friends never wait for you.
  @override
  bool get canEndDay => false;

  @override
  Set<String> get dayEnded => const {};

  @override
  Future<void> endDay() => advanceDay();

  @override
  Future<void> refreshDay() async {}

  @override
  Future<void> pollDay() async {}

  @override
  Future<void> advanceDay() async {
    // Like online, a chain left open ends with the day.
    if (oneMoreAccepted) await abandonOneMore();
    if (rewardsHeld) _payHeld();
    _startDay();
    notifyListeners();
  }

  /// Step 1: choose a person and write their title, for stars; a friend
  /// draws it tomorrow, see [DemoDays.challenger].
  @override
  Future<void> submitPrompt(String title, Player subject) async {
    if (yourPrompt != null) return;
    if (!promptsToday) throw StateError('No challenger prompts today.');
    if (subject.id == you.id) throw ArgumentError('Choose another player');
    _yourPrompts[_day] = ChallengerPrompt(
      id: 'prompt$_day-${you.id}',
      author: you,
      subject: subject,
      theme: promptTheme,
      title: title.trim(),
      day: _day,
      hint: promptHint,
    );
    _stars += StarRewards.prompt + (leastPicked.contains(subject) ? StarRewards.leastPicked : 0);
    notifyListeners();
  }

  /// Step 2: drawing the challenger adds it to the challengers (not the gacha
  /// pool) as a hero and earns a pull and stars.
  @override
  Future<void> submitChallenger(Sketch sketch, {int? day}) async {
    _checkDay(day);
    final prompt = promptToDraw;
    if (prompt == null || challengerDrawn) return;
    _yourChallengers[_day] = CharacterCard(
      id: 'challenger$_day-${you.id}',
      subject: prompt.subject.name,
      title: prompt.title,
      rarity: Rarity.hero,
      prompt: 'Challenger: ${prompt.theme.label}',
      artist: you.name,
      sketch: sketch,
      day: _day,
      theme: prompt.theme,
    );
    _tickets++;
    _stars += StarRewards.challenger;
    notifyListeners();
  }

  /// The mockup's days only move on by hand: nothing counts for an old one.
  void _checkDay(int? day) {
    if (day != null && day != _day) throw const DayOver('A new day has started.');
  }

  /// The retries paid for each day's challenger drawing.
  final Map<int, int> _challengerRetries = {};

  @override
  int get challengerRetries => _challengerRetries[_day] ?? 0;

  @override
  int? get challengerRetryStars {
    if (server.isSpeed || promptToDraw == null || challengerDrawn) return null;
    return StarRewards.challengerRetries.elementAtOrNull(challengerRetries);
  }

  @override
  Future<void> retryChallenger({int? day}) async {
    _checkDay(day);
    final price = challengerRetryStars;
    if (price == null) throw StateError('No retry left.');
    if (price > _stars) throw StateError('Not enough stars.');
    _stars -= price;
    _challengerRetries[_day] = challengerRetries + 1;
    notifyListeners();
  }

  /// Step 4: lock in up to four fighters of different players, none of them
  /// the challenger's, against today's challenger, decided right away with both sides' win rate extra stars.
  @override
  Future<void> submitFighters(List<OwnedCard> fighters) async {
    final challenger = fightChallenger;
    if (challenger == null || yourFight != null) return;
    final fight = _yourFights[_day] = _newFight(challenger, fighters);
    if (fight.fightersWin) _holdWin(fight);
    notifyListeners();
  }

  final Set<int> _accepted = {};

  @override
  bool get oneMoreAccepted => _accepted.contains(_day);

  @override
  Future<void> acceptOneMore() async {
    if (oneMoreChallenger == null) throw StateError("There's no One more to fight.");
    _accepted.add(_day);
    notifyListeners();
  }

  /// Like online: the held rewards are lost.
  @override
  Future<void> abandonOneMore() async {
    if (!_accepted.remove(_day)) return;
    _settle(forfeited: false);
    notifyListeners();
  }

  @override
  Future<void> fightOneMore(List<OwnedCard> fighters) async {
    final challenger = oneMoreChallenger;
    if (challenger == null) return;
    if (!_accepted.remove(_day)) throw StateError('Accept One more first.');
    final fight = _newFight(challenger, fighters, oneMore: oneMoreFights.length + 1);
    _oneMore[_day] = [...oneMoreFights, fight];
    if (fight.fightersWin) {
      _holdWin(fight);
    } else {
      _settle(forfeited: true);
    }
    notifyListeners();
  }

  @override
  Future<void> declineOneMore() async {
    if (!rewardsHeld || oneMoreAccepted) return;
    _payHeld();
    notifyListeners();
  }

  /// Like online: held while One more is offered, else paid.
  void _holdWin(FightSetup fight) {
    if (server.isSpeed) {
      _tickets += pullsForWin(fight);
      _stars += fight.victoryStars;
      return;
    }
    _replaceToday(fight, fight.withChain(held: true));
    if (oneMoreChallenger == null) _payHeld();
  }

  void _payHeld() {
    _tickets += heldPulls;
    _stars += heldStars;
    _settle(forfeited: false);
  }

  /// Ends today's chain: its held wins are paid, or [forfeited].
  void _settle({required bool forfeited}) {
    for (final fight in heldWins) {
      _replaceToday(fight, fight.withChain(forfeited: forfeited));
    }
  }

  void _replaceToday(FightSetup old, FightSetup fight) {
    if (_yourFights[_day] == old) {
      _yourFights[_day] = fight;
    } else {
      _oneMore[_day] = [for (final f in oneMoreFights) f == old ? fight : f];
    }
  }

  /// A fight of yours against [challenger] today, decided right away.
  FightSetup _newFight(CharacterCard challenger, List<OwnedCard> fighters, {int oneMore = 0}) {
    if (fighters.isEmpty || fighters.length > FightSetup.maxFighters) {
      throw ArgumentError('Pick between 1 and ${FightSetup.maxFighters} fighters.');
    }
    if (fighters.any(isResting)) {
      throw ArgumentError('A character rests for a few days after a fight.');
    }
    if (!FightSetup.differentPlayers(fighters.map((o) => o.card))) {
      throw ArgumentError('Pick fighters of different players.');
    }
    if (fighters.any((o) => portraysChallenger(o, challenger))) {
      throw ArgumentError("Pick fighters of other players than the challenger's.");
    }
    final rates = _days.winRates(_day, you);
    final against = challenger.subject;
    return FightSetup(
      id: 'fight$_day-${you.id}${oneMore == 0 ? '' : '-more$oneMore'}',
      owner: you,
      challenger: challenger,
      fighters: [
        for (final owned in fighters)
          FighterEntry.fromOwned(owned, extraStars: rates.extraStars(owned.card.subject, against)),
      ],
      day: _day,
      boostStars: _boostStars(challenger),
      challengerExtraStars: fighters.fold(
        0,
        (sum, o) => sum + rates.extraStars(against, o.card.subject),
      ),
      oneMore: oneMore,
    );
  }

  /// Step 4, giving up instead of picking fighters: the challenger wins;
  /// against an unwinnable one, the win's pull, without the stars.
  @override
  Future<void> surrender() async {
    final challenger = fightChallenger;
    if (!canSurrender || challenger == null) return;
    final fight = _yourFights[_day] = FightSetup(
      id: 'fight$_day-${you.id}',
      owner: you,
      challenger: challenger,
      fighters: const [],
      day: _day,
      boostStars: _boostStars(challenger),
      surrendered: true,
    );
    if (fight.unwinnable) _tickets += pullsForWin(fight);
    notifyListeners();
  }

  /// Hurries are free, once per day. The target only finds out while drawing.
  @override
  Future<bool> sendHurry(Player target, {String? message}) async {
    if (!canSendHurry || target.isYou) return false;
    _hurrySentTo = target;
    final text = message?.trim() ?? '';
    _hurryMessage = text.isEmpty ? null : text;
    notifyListeners();
    return true;
  }

  // Gacha -----------------------------------------------------------------------

  @override
  Future<List<PullOutcome>> pull(
    int count, {
    GachaBanner banner = GachaBanner.standard,
    bool topUp = false,
  }) async {
    final buy = topUp ? pullsToBuy(count) : 0;
    if (buy * StarRewards.pullPrice > _stars) throw StateError('Not enough stars.');
    if (count > _tickets + buy) throw StateError('Not enough pulls.');
    if (banner == GachaBanner.weekly && rateUp.isEmpty) {
      throw StateError('The weekly banner opens with the first finale.');
    }
    if (banner == GachaBanner.arena && arenaRateUp.isEmpty) {
      throw StateError('The Arena banner opens once an Arena crowns winners.');
    }
    _stars -= buy * StarRewards.pullPrice;
    _tickets += buy;
    _tickets -= count;
    final outcomes = <PullOutcome>[];
    for (var i = 0; i < count; i++) {
      final card = _gacha.pull(_pool, banner: banner, rateUp: rateUpOf(banner));
      final owned = _owned[card.id];
      if (owned == null) {
        _owned[card.id] = OwnedCard(card);
        outcomes.add(PullOutcome(card: card, isNew: true, copies: 1));
      } else {
        owned.copies++;
        outcomes.add(PullOutcome(card: card, isNew: false, copies: owned.copies));
      }
    }
    notifyListeners();
    return outcomes;
  }

  // Collection ------------------------------------------------------------------

  @override
  List<OwnedCard> get collection {
    final cards = _owned.values.toList()
      ..sort((a, b) {
        final byRarity = b.card.rarity.stars.compareTo(a.card.rarity.stars);
        return byRarity != 0 ? byRarity : a.card.subject.compareTo(b.card.subject);
      });
    return cards;
  }

  @override
  Future<void> unlockNextUpgrade(OwnedCard owned, {ElementKind? element}) async {
    final next = owned.nextUpgrade;
    if (!canUpgrade(owned) || next == null) return;
    if (next == UpgradeEffect.element) {
      if (element == null) throw ArgumentError('Choose an element for this upgrade.');
      owned.element = element;
    }
    owned.unlocked.add(next);
    notifyListeners();
  }

  @override
  Future<void> changeElement(OwnedCard owned, ElementKind element) async {
    if (!owned.unlocked.contains(UpgradeEffect.element)) {
      throw ArgumentError('Unlock element first.');
    }
    owned.element = element;
    notifyListeners();
  }

  @override
  Future<void> setEffectShown(OwnedCard owned, UpgradeEffect effect, {required bool shown}) async {
    if (!owned.unlocked.contains(effect)) throw ArgumentError('Unlock ${effect.label} first.');
    shown ? owned.hidden.remove(effect) : owned.hidden.add(effect);
    notifyListeners();
  }

  void _setPhase(GamePhase phase) {
    _phase = phase;
    notifyListeners();
  }
}

/// A prompt hint of the mockup, see [MockGameSession.canEditContent].
class _MockContent {
  _MockContent({
    required HintPool pool,
    required String text,
    required String premadeTitle,
    required this.addedOn,
    String? id,
  }) : entry = ContentEntry(
         id: id ?? 'content-${pool.name}-$text',
         pool: pool,
         text: text,
         premadeTitle: premadeTitle,
         createdAt: DateTime.now(),
       );

  final ContentEntry entry;

  /// The day it was added on; used from the next one.
  final int addedOn;

  /// The day it was retired on; used until the end of it.
  int? retiredOn;

  HintPool get pool => entry.pool;

  String get text => entry.text;

  String get premadeTitle => entry.premadeTitle;
}

/// A suggestion on a mockup feedback board, see [MockGameSession.suggestions].
class _MockSuggestion {
  _MockSuggestion({
    required this.id,
    required this.kind,
    required this.title,
    required this.description,
    required this.author,
    required this.createdAt,
    Set<String>? voters,
    List<_MockComment>? comments,
  }) : voters = voters ?? {},
       comments = comments ?? [];

  final String id;
  final SuggestionKind kind;
  final String title;
  final String description;
  final String author;
  final DateTime createdAt;

  /// Who upvoted it, by name.
  final Set<String> voters;

  /// Its comments, oldest first.
  final List<_MockComment> comments;

  SuggestionStatus status = SuggestionStatus.open;
}

class _MockComment {
  _MockComment({
    required this.id,
    required this.author,
    required this.text,
    required this.createdAt,
    this.byAdmin = false,
  });

  final String id;
  final String author;
  final String text;
  final DateTime createdAt;

  /// Whether you wrote it as a server admin.
  final bool byAdmin;
}

/// A trade put up in the mockup ([MockGameSession.trades]).
class _MockTrade {
  _MockTrade({
    required this.id,
    required this.owner,
    required this.offered,
    required this.wantedId,
    required this.day,
  }) : expiresAt = DateTime.now().add(const Duration(hours: TradingPost.tradeHours));

  final String id;
  final Player owner;
  final TradingCard offered;
  final String wantedId;

  /// The day it was put up; it expires the next.
  final int day;
  final DateTime expiresAt;
  TradeStatus status = TradeStatus.open;
  Player? receiver;
  TradingCard? received;
  int? answeredDay;

  /// Put up again as a new trade: it only counts for its day, and isn't
  /// shown any more.
  bool renewed = false;

  /// You saw it was accepted ([MockGameSession.seeTrades]).
  bool seen = false;

  bool get isOpen => status == TradeStatus.open;

  void close(TradeStatus status, int day, {Player? receiver, TradingCard? received}) {
    this.status = status;
    answeredDay = day;
    this.receiver = receiver;
    this.received = received;
  }
}
