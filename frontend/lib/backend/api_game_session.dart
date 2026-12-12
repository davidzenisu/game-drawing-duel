import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../game/game_session.dart';
import '../game/rules/achievements.dart';
import '../game/rules/campaign.dart';
import '../game/rules/content.dart';
import '../game/rules/daily_loop.dart';
import '../game/rules/gacha.dart';
import '../game/rules/models.dart';
import '../game/rules/progress.dart';
import '../game/rules/setup_plan.dart';
import '../game/rules/themes.dart';
import '../game/rules/upgrades.dart';
import '../game/sketch_json.dart';
import '../platform/local_cache.dart';
import '../platform/sketch_store.dart';
import 'api/api.dart' as api;
import 'api_client.dart';
import 'auth_client.dart';

/// [GameSession] backed by the API and Auth0.
class ApiGameSession extends GameSession {
  ApiGameSession({
    required ApiClient? api,
    String? signInProblem,
    this.retryDelay = const Duration(milliseconds: 500),
    SketchStore? sketchStore,
    LocalCache? localCache,
  }) : _api = api,
       _sketchStore = sketchStore ?? SketchStore(),
       _localCache = localCache ?? LocalCache(),
       _signInProblem = api == null ? signInProblem ?? 'Sign-in is not configured.' : signInProblem;

  final ApiClient? _api;

  /// How long a drawing download waits before its first retry; each next
  /// retry waits twice as long.
  final Duration retryDelay;

  /// The drawings downloaded on earlier visits.
  final SketchStore _sketchStore;

  /// Small answers kept between visits, like the week ranking.
  final LocalCache _localCache;

  GamePhase _phase = GamePhase.loading;
  String? _signInProblem;
  String _suggestedFirstName = '';
  Player? _account;
  ServerSession? _server;
  List<DrawingAssignment> _assignments = const [];

  /// Your setup drawings by assignment id.
  Map<String, CharacterCard> _setupDrawings = {};

  List<CharacterCard> _pool = const [];
  List<OwnedCard> _collection = const [];
  int _tickets = 0;
  int _stars = 0;
  GachaStatus _gachaStatus = GachaMachine().status;
  Set<String> _rateUp = const {};
  Set<String> _arenaRateUp = const {};

  /// Sketches by character id. A character never changes, so refreshing
  /// only downloads new ones.
  final Map<String, Sketch> _sketches = {};

  String? _serverNotice;

  String? _loadProblem;

  AuthClient get _auth => _api!.auth;

  /// Restores a previous sign-in and loads the player.
  ///
  /// A missing or rejected token leads to the sign-in screen, any other
  /// error to [GamePhase.loadFailed]. Either way the sign-in is kept: only
  /// [signOut] ends it.
  Future<void> start() async {
    if (_api == null) return _setPhase(GamePhase.signIn);
    _loadProblem = null;
    final AuthProfile? profile;
    try {
      profile = await _auth.restore();
    } catch (error) {
      _signInProblem = 'Signing in failed: $error';
      return _setPhase(GamePhase.signIn);
    }
    if (profile == null) return _setPhase(GamePhase.signIn);
    _suggestedFirstName = profile.firstName;
    try {
      await _loadPlayer();
    } on SignInRejected catch (error) {
      _signInProblem = error.message;
      _setPhase(GamePhase.signIn);
    } catch (error) {
      _loadProblem = 'Loading the game failed: $error';
      _setPhase(GamePhase.loadFailed);
    }
  }

  @override
  Future<void> retryLoading() async {
    _setPhase(GamePhase.loading);
    await start();
  }

  /// The answer to GET [path]. A game's answers start loading the drawings
  /// of the characters in them right away, all at once.
  Future<Object?> _get(String path) async {
    final json = await _guard(() => _api!.get(path));
    if (path.startsWith('/servers/')) _prefetchSketches(json);
    return json;
  }

  /// [_get], tried up to [_retries] more times when the network or the API
  /// hiccups. Loading the game downloads every drawing of the pool at once,
  /// and one lost download shouldn't stop the whole game from loading.
  Future<Object?> _getRetrying(String path) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _get(path);
      } catch (error) {
        if (attempt >= _retries || !_isTransient(error)) rethrow;
        await Future<void>.delayed(retryDelay * (1 << attempt));
      }
    }
  }

  static const _retries = 2;

  /// A failure that may well pass on a second try: no response at all (the
  /// browser's "Failed to fetch"), a timeout, or the API being overloaded.
  static bool _isTransient(Object error) => switch (error) {
    SignInRejected() => false,
    ApiException(:final statusCode) => statusCode >= 500 || statusCode == 429,
    http.ClientException() || TimeoutException() => true,
    _ => false,
  };

  Future<Object?> _put(String path, Object body) => _guard(() => _api!.put(path, body));

  Future<Object?> _post(String path, [Object? body]) => _guard(() => _api!.post(path, body));

  Future<Object?> _delete(String path) => _guard(() => _api!.delete(path));

  Future<Object?> _guard(Future<Object?> Function() request) async {
    try {
      return await request();
    } on SignInRequired catch (error) {
      // Shown like other errors, with a way to sign out: you stay where you are.
      throw SignInRejected(error.message, signOut: signOut);
    } on ApiException catch (error) {
      // Someone cancelled the server while you were in it.
      if (error.statusCode == 410 && _server != null) await _enterServer(await _get('/servers/${_server!.code}'));
      rethrow;
    }
  }

  Future<void> _loadPlayer() async {
    final Object? me;
    try {
      me = await _get('/me');
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
      // Signed in, but the account isn't finished yet.
      return _setPhase(GamePhase.signup);
    }
    _setAccount(me);
    await _loadServer();
  }

  void _setAccount(Object? json) {
    final me = _read('player', json, api.MeResponse.fromJson, api.MeResponse.requiredKeys);
    _account = Player(id: 'player-${me.id}', name: me.firstName, isYou: true);
    _canEditContent = me.canEditContent;
    _canManageServers = me.canManageServers;
    _tutorialsSeen = {...me.tutorialsSeen};
  }

  Set<String> _tutorialsSeen = {};

  @override
  Set<String> get tutorialsSeen => _tutorialsSeen;

  @override
  Future<void> markTutorialSeen(String key) async {
    if (!_tutorialsSeen.add(key)) return;
    notifyListeners();
    try {
      // The response would only repeat what's known, and could miss a key
      // marked meanwhile.
      await _put('/me/tutorials/$key', const {});
    } on Exception {
      // Not stored: it shows again next time, which is fine.
    }
  }

  bool _canEditContent = false;

  @override
  bool get canEditContent => _canEditContent;

  bool _canManageServers = false;
  @override
  bool get canManageServers => _canManageServers;

  /// [json] read as the API's model [T], with its generated `fromJson` and
  /// `requiredKeys`. Throws a [FormatException] that names what's wrong, e.g.
  /// after the API changed.
  static T _read<T>(String what, Object? json, T? Function(dynamic json) fromJson, Set<String> requiredKeys) {
    if (json is! Map) throw FormatException('Unexpected $what: not an object.');
    for (final key in requiredKeys) {
      if (!json.containsKey(key)) throw FormatException('Unexpected $what: "$key" is missing.');
    }
    try {
      return fromJson(json) ?? (throw FormatException('Unexpected $what.'));
    } on Error catch (error) {
      // A value of the wrong type fails a null check (or, in debug builds, an
      // assertion) in the generated code.
      throw FormatException('Unexpected $what: $error');
    }
  }

  /// [json] read as a list of the API's model [T], see [_read].
  static List<T> _readList<T>(
    String what,
    Object? json,
    T? Function(dynamic json) fromJson,
    Set<String> requiredKeys,
  ) => switch (json) {
    final List items => [for (final item in items) _read(what, item, fromJson, requiredKeys)],
    _ => throw FormatException('Unexpected $what: not a list.'),
  };

  ContentEntry _contentEntry(api.ContentItem entry) => ContentEntry(
    id: entry.id,
    theme: _theme(entry.theme.toJson()),
    text: entry.text,
    premadeTitle: entry.premadeTitle,
    createdAt: entry.createdAt,
  );

  ContentAddResult _contentAdded(Object? json) {
    final added = _read('content response', json, api.ContentAdded.fromJson, api.ContentAdded.requiredKeys);
    return ContentAddResult(added: [for (final entry in added.added) _contentEntry(entry)], skipped: added.skipped);
  }

  @override
  Future<List<ContentEntry>> contentEntries(DailyTheme theme) async => [
    for (final entry in _readList(
      'content entry',
      await _get('/content/hints?theme=${theme.name}'),
      api.ContentItem.fromJson,
      api.ContentItem.requiredKeys,
    ))
      _contentEntry(entry),
  ];

  @override
  Future<ContentAddResult> addContent(DailyTheme theme, List<HintDraft> hints) async {
    final json = await _post('/content/hints', {
      'theme': theme.name,
      'hints': [
        for (final hint in hints) {'text': hint.text, 'premade_title': hint.premadeTitle},
      ],
    });
    return _contentAdded(json);
  }

  @override
  Future<ContentAddResult> addContentBatch(List<ThemedHintDraft> hints) async {
    final json = await _post('/content/hints/batch', {
      'hints': [
        for (final hint in hints) {'theme': hint.theme.name, 'text': hint.text, 'premade_title': hint.premadeTitle},
      ],
    });
    return _contentAdded(json);
  }

  @override
  Future<void> retireContent(ContentEntry entry) async {
    await _delete('/content/hints/${entry.id}');
  }

  static SetupHintEntry _setupHintEntry(api.SetupHintItem entry) => SetupHintEntry(
    id: entry.id,
    prompt: _setupPrompt(entry.prompt.toJson()),
    text: entry.text,
    createdAt: entry.createdAt,
  );

  static SetupPrompt _setupPrompt(String name) =>
      SetupPrompt.values.asNameMap()[name] ?? (throw FormatException('Unknown prompt $name.'));

  SetupHintAddResult _setupHintsAdded(Object? json) {
    final added = _read('starter prompts response', json, api.SetupHintAdded.fromJson, api.SetupHintAdded.requiredKeys);
    return SetupHintAddResult(added: [for (final entry in added.added) _setupHintEntry(entry)], skipped: added.skipped);
  }

  @override
  Future<List<SetupHintEntry>> setupHints(SetupPrompt prompt) async => [
    for (final entry in _readList(
      'starter prompt',
      await _get('/content/setup-hints?prompt=${prompt.name}'),
      api.SetupHintItem.fromJson,
      api.SetupHintItem.requiredKeys,
    ))
      _setupHintEntry(entry),
  ];

  @override
  Future<SetupHintAddResult> addSetupHints(SetupPrompt prompt, List<String> texts) async {
    final json = await _post('/content/setup-hints', {'prompt': prompt.name, 'texts': texts});
    return _setupHintsAdded(json);
  }

  @override
  Future<SetupHintAddResult> addSetupHintsBatch(List<SetupHintDraft> hints) async {
    final json = await _post('/content/setup-hints/batch', {
      'hints': [
        for (final hint in hints) {'prompt': hint.prompt.name, 'text': hint.text},
      ],
    });
    return _setupHintsAdded(json);
  }

  @override
  Future<void> retireSetupHint(SetupHintEntry entry) async {
    await _delete('/content/setup-hints/${entry.id}');
  }

  /// Back to the server this device was on last, else your newest one, or
  /// to creating or joining one.
  Future<void> _loadServer() async {
    final servers = _servers(await _get('/servers/mine'));
    _myServers = [for (final server in servers) _summary(server)];
    if (servers.isEmpty) return _setPhase(GamePhase.server);
    final last = _localCache.read(_lastServerKey);
    await _enter(servers.firstWhere((server) => server.code == last, orElse: () => servers.first));
  }

  static api.ServerResponse _serverResponse(Object? json) =>
      _read('server response', json, api.ServerResponse.fromJson, api.ServerResponse.requiredKeys);

  static List<api.ServerResponse> _servers(Object? json) =>
      _readList('server response', json, api.ServerResponse.fromJson, api.ServerResponse.requiredKeys);

  /// Where the code of the server this device was on last is kept.
  static const _lastServerKey = 'last-server';

  List<ServerSummary> _myServers = const [];

  @override
  List<ServerSummary> get myServers => _myServers;

  String? _returnServerCode;

  @override
  String? get returnServerCode => _returnServerCode;

  static ServerSummary _summary(api.ServerResponse server) => ServerSummary(
    code: server.code,
    phase:
        ServerPhase.values.asNameMap()[server.phase.toJson()] ??
        (throw FormatException('Unknown server phase ${server.phase}.')),
    playerCount: server.seats.length,
    isSpeed: server.mode == api.ServerResponseModeEnum.speed,
    isTest: server.isTest,
    waitingOnYou: server.waitingOnYou,
  );

  @override
  Future<void> refreshMyServers() async {
    _myServers = [for (final server in _servers(await _get('/servers/mine'))) _summary(server)];
    notifyListeners();
  }

  /// The server's code and your Addict streak there.
  (String, AddictStreak)? _addictStreak;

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
      AddictStreak(current: streak.current, longest: streak.longest, startsOverOn: _date(streak.startsOverOn)),
    );
    notifyListeners();
  }

  /// A calendar day from the API, `2026-10-09`, at its start in UTC.
  static DateTime _date(String day) => DateTime.parse('${day}T00:00:00Z');

  /// [refreshMyServers], quietly: the list only adds to what's shown.
  Future<void> _refreshMyServersQuietly() async {
    try {
      await refreshMyServers();
    } catch (_) {
      // The list stays as it was; it's loaded again later.
    }
  }

  @override
  Future<void> switchServer(String code) async {
    final json = await _get('/servers/$code');
    _clearServer();
    _localCache.write(_lastServerKey, code);
    // Through loading, so the screens of the server you leave start afresh.
    _setPhase(GamePhase.loading);
    try {
      await _enterServer(json);
    } on SignInRejected catch (error) {
      _signInProblem = error.message;
      _setPhase(GamePhase.signIn);
    } catch (error) {
      _loadProblem = 'Loading the server failed: $error';
      _setPhase(GamePhase.loadFailed);
    }
  }

  @override
  Future<void> addServer() async {
    final from = _server?.code;
    _clearServer();
    _serverNotice = null;
    _returnServerCode = from;
    _setPhase(GamePhase.server);
    await _refreshMyServersQuietly();
  }

  /// Shows the server's lobby, or your setup once the admin started it.
  Future<void> _enterServer(Object? json) => _enter(_serverResponse(json));

  Future<void> _enter(api.ServerResponse response) async {
    final server = _parseServer(response);
    _serverNotice = null;
    switch (response.phase) {
      case api.ServerResponsePhaseEnum.lobby:
        _server = server;
        _entered(ServerPhase.lobby);
        _setPhase(GamePhase.lobby);
      case api.ServerResponsePhaseEnum.setup:
        await _loadSetup(server);
        _server = server;
        _entered(ServerPhase.setup);
        _setPhase(GamePhase.setup);
      // A finished speed mode session stays in the daily hub, see
      // [sessionOver].
      case api.ServerResponsePhaseEnum.running || api.ServerResponsePhaseEnum.finished:
        await _loadPool(server);
        _server = server;
        _entered(response.phase == api.ServerResponsePhaseEnum.finished ? ServerPhase.finished : ServerPhase.running);
        _setPhase(GamePhase.daily);
      case api.ServerResponsePhaseEnum.cancelled:
        // Seen: from now on it's no longer one of your servers.
        await _post('/servers/${server.code}/dismiss');
        final by = response.cancelledBy;
        _leaveServer(by != null ? '$by cancelled server ${server.code}.' : 'Server ${server.code} was cancelled.');
      default:
        throw FormatException('Unexpected server phase ${response.phase}.');
    }
  }

  /// On [server], in [phase]: this device opens it again next time, and
  /// [myServers] catch up with a server just created or joined, or one that
  /// moved on.
  void _entered(ServerPhase phase) {
    _returnServerCode = null;
    _localCache.write(_lastServerKey, server.code);
    final known = _myServers.where((s) => s.code == server.code).firstOrNull;
    if (known?.phase == phase) return;
    if (known == null) {
      _myServers = [
        ServerSummary(
          code: server.code,
          phase: phase,
          playerCount: server.players.length,
          isSpeed: server.isSpeed,
          isTest: server.isTest,
        ),
        ..._myServers,
      ];
    }
    unawaited(_refreshMyServersQuietly());
  }

  static String _seatId(int position) => 'seat-$position';

  static int _seatPosition(Player seat) => int.parse(seat.id.substring('seat-'.length));

  /// Every seat becomes a player; yours is marked with `isYou`.
  static ServerSession _parseServer(api.ServerResponse server) {
    final players = <Player>[];
    final joined = <String>{};
    final setupDone = <String>{};
    for (final seat in server.seats) {
      final player = Player(id: _seatId(seat.position), name: seat.name, isYou: seat.position == server.yourPosition);
      players.add(player);
      if (seat.joined) joined.add(player.id);
      if (seat.setupDone) setupDone.add(player.id);
    }
    return ServerSession(
      code: server.code,
      players: players,
      isAdmin: server.isAdmin,
      joined: joined,
      isTest: server.isTest,
      isSpeed: server.mode == api.ServerResponseModeEnum.speed,
      setupEndsAt: server.setupEndsAt,
      setupDone: setupDone,
    );
  }

  static String _assignmentId(String id) => 'assignment-$id';

  /// The API's id of [assignment].
  static String _assignmentKey(DrawingAssignment assignment) => assignment.id.substring('assignment-'.length);

  /// Your setup assignments and the drawings you made for them so far.
  Future<void> _loadSetup(ServerSession server) async {
    final items = _readList(
      'assignment',
      await _get('/servers/${server.code}/assignments'),
      api.AssignmentResponse.fromJson,
      api.AssignmentResponse.requiredKeys,
    );
    final assignments = <DrawingAssignment>[];
    final characters = <String, api.CharacterResponse>{};
    for (final item in items) {
      final assignment = DrawingAssignment(
        id: _assignmentId(item.id),
        prompt: _setupPrompt(item.prompt),
        subject: _seat(server, item.subjectPosition),
        basedOn: switch (item.basedOn) {
          final basedOn? => _assignmentId(basedOn),
          null => null,
        },
        hint: item.hint,
      );
      assignments.add(assignment);
      if (item.character case final character?) characters[assignment.id] = character;
    }
    final drawings = await Future.wait([
      for (final MapEntry(key: assignmentId, value: character) in characters.entries)
        _loadCharacter(server, character).then((card) => MapEntry(assignmentId, card)),
    ]);
    _assignments = assignments;
    _setupDrawings = Map.fromEntries(drawings);
  }

  static DailyTheme _theme(String name) =>
      DailyTheme.values.asNameMap()[name] ?? (throw FormatException('Unknown theme $name.'));

  /// The pool, your collection and today of a running game.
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
    _pool = await Future.wait([for (final character in _characters(pool)) _loadCharacter(server, character)]);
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
    _gifts = _parseGifts(gifts);
    _setAchievements(server, achievements);
    // The app was closed mid-chain: that was leaving it.
    if (oneMoreAccepted) {
      await _abandonOneMore(server);
    } else if (rewardsHeld) {
      await _declineOneMore(server);
    }
  }

  List<Achievement> _achievements = const [];

  @override
  List<Achievement> get achievements => _achievements;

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

  List<Gift> _gifts = const [];

  @override
  List<Gift> get gifts => _gifts;

  static List<Gift> _parseGifts(Object? json) => [
    for (final gift in _readList('gift', json, api.GiftResponse.fromJson, api.GiftResponse.requiredKeys))
      Gift(id: gift.id, message: gift.message, pulls: gift.pulls, stars: gift.stars, sentAt: gift.sentAt),
  ];

  @override
  Future<void> acceptGift(Gift gift) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/gifts/${gift.id}/accept');
    _gifts = _parseGifts(_items(json));
    _setGacha(await _gachaOf(json));
    notifyListeners();
  }

  static Suggestion _suggestion(api.SuggestionResponse suggestion) => Suggestion(
    id: suggestion.id,
    kind: SuggestionKind.values.byName(suggestion.kind.toJson()),
    title: suggestion.title,
    description: suggestion.description,
    status: SuggestionStatus.fromApi(suggestion.status.toJson()),
    author: suggestion.author,
    createdAt: suggestion.createdAt,
    votes: suggestion.votes,
    voted: suggestion.voted,
    yours: suggestion.yours,
    removable: suggestion.removable,
  );

  static Suggestion _parseSuggestion(Object? json) =>
      _suggestion(_read('suggestion', json, api.SuggestionResponse.fromJson, api.SuggestionResponse.requiredKeys));

  @override
  Future<List<Suggestion>> suggestions() async => [
    for (final suggestion in _readList(
      'suggestion',
      await _get('/servers/${server.code}/suggestions'),
      api.SuggestionResponse.fromJson,
      api.SuggestionResponse.requiredKeys,
    ))
      _suggestion(suggestion),
  ];

  @override
  Future<Suggestion> suggest({
    required SuggestionKind kind,
    required String title,
    required String description,
  }) async => _parseSuggestion(
    await _post('/servers/${server.code}/suggestions', {
      'kind': kind.name,
      'title': title.trim(),
      'description': description.trim(),
    }),
  );

  @override
  Future<Suggestion> voteOn(Suggestion suggestion, {required bool up}) async {
    final path = '/servers/${server.code}/suggestions/${suggestion.id}/vote';
    return _parseSuggestion(up ? await _put(path, const {}) : await _delete(path));
  }

  @override
  Future<void> removeSuggestion(Suggestion suggestion) async {
    await _delete('/servers/${server.code}/suggestions/${suggestion.id}');
  }

  @override
  Future<Suggestion> setSuggestionStatus(Suggestion suggestion, SuggestionStatus status) async => _parseSuggestion(
    await _put('/servers/${server.code}/suggestions/${suggestion.id}/status', {'status': status.apiName}),
  );

  @override
  Future<Suggestion> confirmFixed(Suggestion suggestion) async {
    final code = server.code;
    final confirmed = _parseSuggestion(await _post('/servers/$code/suggestions/${suggestion.id}/fixed'));
    // Its gift waits on the notification board, once the game runs.
    try {
      _gifts = _parseGifts(await _get('/servers/$code/gifts'));
      notifyListeners();
    } on ApiException {
      // Not running yet: it's there once the game starts.
    }
    return confirmed;
  }

  @override
  Future<List<AdminDrawing>> serverDrawings(String serverCode) async => [
    for (final drawing in _readList(
      'drawing',
      await _get('/manage/servers/$serverCode/drawings'),
      api.AdminDrawing.fromJson,
      api.AdminDrawing.requiredKeys,
    ))
      AdminDrawing(
        id: drawing.id,
        day: drawing.day,
        date: switch (drawing.date) {
          final date? => _date(date),
          null => null,
        },
        artist: drawing.artist,
        subject: drawing.subject,
        title: drawing.title,
        rarity: _rarity(drawing.rarity),
      ),
  ];

  @override
  Future<DrawingExport> drawingExport(String serverCode) async {
    final json = await _get('/manage/servers/$serverCode/drawings/export');
    // Checked, but saved as the API sent it.
    _read('drawing export', json, api.DrawingExport.fromJson, api.DrawingExport.requiredKeys);
    return DrawingExport((json as Map).cast<String, Object?>());
  }

  @override
  Future<Sketch> drawingSketch(String id) async => _sketches[id] ??= await _sketch(id, '/manage/characters/$id/sketch');

  @override
  Future<List<GiftServer>> giftServers() async => [
    for (final server in _readList(
      'server',
      await _get('/manage/servers'),
      api.AdminServer.fromJson,
      api.AdminServer.requiredKeys,
    ))
      GiftServer(
        code: server.code,
        speed: server.speed,
        launched: server.launched,
        players: [
          for (final player in server.players) (position: player.position, name: player.name, joined: player.joined),
        ],
      ),
  ];

  @override
  Future<int> sendGift({
    required String message,
    required int pulls,
    int stars = 0,
    String? serverCode,
    List<int>? positions,
  }) async {
    final json = await _post('/manage/gifts', {
      'message': message,
      'pulls': pulls,
      'stars': stars,
      'server_code': ?serverCode,
      'positions': ?positions,
    });
    final sent = _read('gift response', json, api.GiftSent.fromJson, api.GiftSent.requiredKeys).recipients;
    // You may be one of them.
    if (_phase == GamePhase.daily) await refreshDay();
    return sent;
  }

  int _day = 0;
  bool _promptsToday = true;
  DateTime? _dayEndsAt;
  bool _sessionOver = false;

  @override
  bool get promptsToday => _promptsToday;

  @override
  DateTime? get dayEndsAt => _dayEndsAt;

  @override
  bool get sessionOver => _sessionOver;
  DailyTheme _dayTheme = DailyTheme.forest;
  DailyTheme _promptTheme = DailyTheme.forest;
  String? _promptHint;

  @override
  DailyTheme get promptTheme => _promptTheme;

  @override
  String? get promptHint => _promptHint;

  Set<Player> _leastPicked = {};

  @override
  Set<Player> get leastPicked => _leastPicked;
  ChallengerPrompt? _yourPrompt;
  ChallengerPrompt? _promptToDraw;
  CharacterCard? _yourChallenger;
  Set<String> _dayEnded = const {};
  CharacterCard? _fightChallenger;
  Player? _hurrySentTo;
  String? _hurryMessage;
  List<HurryPlan> _incomingHurries = const [];
  FightSetup? _yourFight;
  List<FightSetup> _oneMoreFights = const [];
  CharacterCard? _oneMoreChallenger;
  bool _oneMoreAccepted = false;
  Map<String, int> _restDays = const {};
  List<BoostTarget> _boostTargets = const [];
  bool _boostForfeited = false;
  BoostBalance? _boostBalance;
  bool _boostNextWeek = false;
  List<WeeklyHero> _weeklyHeroes = const [];
  ArenaStatus? _arena;
  List<ArenaWinner> _arenaWinners = const [];
  List<ChallengerRecord> _challengers = const [];

  @override
  List<WeeklyHero> get weeklyHeroes => _weeklyHeroes;

  @override
  ArenaStatus? get arena => _arena;

  @override
  List<ArenaWinner> get arenaWinners => _arenaWinners;

  @override
  List<ChallengerRecord> get challengers => _challengers;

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

  /// A character from the pool, or loaded if it isn't there (yet).
  Future<CharacterCard> _card(ServerSession server, api.CharacterResponse character) async =>
      _pool.where((c) => c.id == character.id).firstOrNull ?? await _loadCharacter(server, character);

  static List<api.CharacterResponse> _characters(Object? json) =>
      _readList('character', json, api.CharacterResponse.fromJson, api.CharacterResponse.requiredKeys);

  static List<api.FightResponse> _fights(Object? json) =>
      _readList('fight', json, api.FightResponse.fromJson, api.FightResponse.requiredKeys);

  /// A fight from the API, decided with the challenger's boost stars.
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
  );

  /// Today's step 1 and 2 from the API; [known] is the challenger you just drew.
  /// The pulls and stars an action answers with, or, from a backend older
  /// than that, asked for.
  Future<Object?> _gachaOf(Object? json) async => switch (json) {
    {'gacha': final Map<String, Object?> gacha} => gacha,
    _ => _get('/servers/${server.code}/gacha'),
  };

  /// The list an action answers with: alone from an older backend, or
  /// with your pulls and stars, `{items, gacha}`.
  static Object? _items(Object? json) => switch (json) {
    {'items': final items} => items,
    _ => json,
  };

  /// The last today loaded, to tell whether a poll brought anything new.
  String? _todayJson;

  Future<void> _setToday(ServerSession server, Object? json, {Sketch? known}) async {
    _todayJson = null;
    await _applyToday(server, json, known: known);
    _todayJson = _todayKey(json);
  }

  /// Today as a poll sees it: without the pulls and stars actions add.
  static String _todayKey(Object? json) => jsonEncode(switch (json) {
    Map today => {...today}..remove('gacha'),
    _ => json,
  });

  Future<void> _applyToday(ServerSession server, Object? json, {Sketch? known}) async {
    final today = _read('day response', json, api.TodayResponse.fromJson, api.TodayResponse.requiredKeys);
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
          left: Duration(microseconds: (hurry.leftSeconds * Duration.microsecondsPerSecond).round()),
          message: hurry.message,
        ),
    ];
    _weeklyHeroes = [
      for (final hero in today.weeklyHeroes)
        WeeklyHero(card: await _card(server, hero.character), day: hero.day, stars: hero.stars, place: hero.place),
    ];
    _arena = _arenaStatusOf(today.arena);
    _arenaWinners = [
      for (final winner in today.arenaHeroes)
        ArenaWinner(card: await _card(server, winner.character), week: winner.week, place: winner.place),
    ];
  }

  /// Copies, upgrades, element and switched off effects of [owned] from the
  /// API's collection entry.
  static OwnedCard _setOwned(OwnedCard owned, Object? json) => _applyOwned(
    owned,
    _read(
      'character in collection',
      json,
      api.OwnedCharacterResponse.fromJson,
      api.OwnedCharacterResponse.requiredKeys,
    ),
  );

  static OwnedCard _applyOwned(OwnedCard owned, api.OwnedCharacterResponse entry) => owned
    ..copies = entry.copies
    ..unlocked.clear()
    ..unlocked.addAll(_effects(entry.upgrades))
    ..hidden.clear()
    ..hidden.addAll(_effects(entry.hidden))
    ..element = switch (entry.element) {
      final element? => ElementKind.values.asNameMap()[element] ?? (throw FormatException('Unknown element $element.')),
      null => null,
    };

  void _setGacha(Object? json) =>
      _applyGacha(_read('gacha response', json, api.GachaResponse.fromJson, api.GachaResponse.requiredKeys));

  void _applyGacha(api.GachaResponse gacha) {
    _tickets = gacha.tickets;
    _stars = gacha.stars;
    _rateUp = {...gacha.rateUp};
    _arenaRateUp = {...gacha.arenaRateUp};
    _gachaStatus = GachaStatus(
      totalPulls: gacha.totalPulls,
      pullsUntilLegend: gacha.pullsUntilLegend,
      beginnerPullsLeft: gacha.beginnerPullsLeft,
    );
  }

  static Rarity _rarity(String name) =>
      Rarity.values.asNameMap()[name] ?? (throw FormatException('Unknown rarity $name.'));

  static Player _seat(ServerSession server, int position) => server.players.firstWhere(
    (p) => p.id == _seatId(position),
    orElse: () => throw FormatException('Unknown seat $position.'),
  );

  /// The drawing of character [id]: from an earlier visit, or else
  /// downloaded from [path] and kept for the next one. A character's drawing
  /// never changes.
  Future<Sketch> _sketch(String id, String path) async {
    try {
      if (await _sketchStore.read(id) case final String json) return SketchJson.decode(jsonDecode(json));
    } catch (_) {
      // A broken or unreadable copy: download it again.
    }
    final json = await _getRetrying(path);
    final sketch = SketchJson.decode(json);
    unawaited(_keep(id, json));
    return sketch;
  }

  /// The drawings being loaded, by character id, so a character that shows
  /// up twice, or in two answers at once, loads once.
  final Map<String, Future<Sketch>> _sketchLoads = {};

  /// The drawing of character [id], loaded once however many ask for it.
  Future<Sketch> _characterSketch(String id) {
    if (_sketches[id] case final sketch?) return Future.value(sketch);
    return _sketchLoads[id] ??= _sketch(id, '/characters/$id/sketch')
        .then((sketch) => _sketches[id] = sketch)
        .whenComplete(() {
          // A block: returning the removed future would wait on itself.
          _sketchLoads.remove(id);
        });
  }

  /// Starts loading the drawing of every character in [json] at once,
  /// instead of one after another as the answer is read. Reading it then
  /// finds them loaded or on their way.
  void _prefetchSketches(Object? json) {
    switch (json) {
      // A character: its drawing is loaded with it.
      case {'id': final String id} && final Map character
          when api.CharacterResponse.requiredKeys.every(character.containsKey):
        if (!_sketches.containsKey(id)) {
          unawaited(
            _characterSketch(id).then(
              (_) {},
              onError: (Object _) {
                // Reading the answer reports it, or loads it again once this load is over.
              },
            ),
          );
        }
      case Map map:
        map.values.forEach(_prefetchSketches);
      case List list:
        list.forEach(_prefetchSketches);
    }
  }

  /// Keeps a drawing for the next visit, if the device lets us.
  Future<void> _keep(String id, Object? json) async {
    try {
      await _sketchStore.write(id, jsonEncode(json));
    } catch (_) {
      // Full or unavailable storage: it's downloaded again next time.
    }
  }

  /// A character from the API, with its sketch loaded unless it is [known].
  Future<CharacterCard> _loadCharacter(ServerSession server, api.CharacterResponse character, {Sketch? known}) async {
    final id = character.id;
    // What you just drew is kept for the next visit, instead of downloaded.
    if (known != null && !_sketches.containsKey(id)) unawaited(_keep(id, SketchJson.encode(known)));
    final sketch = _sketches[id] = known ?? _sketches[id] ?? await _characterSketch(id);
    final theme = switch (character.theme) {
      final name? => _theme(name),
      null => null,
    };
    return CharacterCard(
      id: id,
      subject: _seat(server, character.subjectPosition).name,
      title: character.title,
      rarity: _rarity(character.rarity),
      prompt: SetupPrompt.values.asNameMap()[character.prompt]?.label ?? 'Challenger: ${theme?.label ?? ''}',
      artist: _seat(server, character.artistPosition).name,
      sketch: sketch,
      day: character.day ?? 0,
      theme: theme,
      promptAuthor: switch (character.promptAuthorPosition) {
        final position? => _seat(server, position).name,
        null => null,
      },
      premadePrompt: character.defaultPrompt,
    );
  }

  void _setPhase(GamePhase phase) {
    _phase = phase;
    notifyListeners();
  }

  // Implemented --------------------------------------------------------------

  @override
  GamePhase get phase => _phase;

  @override
  bool get isMockup => false;

  @override
  String? get signInProblem => _signInProblem;

  @override
  String? get loadProblem => _loadProblem;

  @override
  String get suggestedFirstName => _suggestedFirstName;

  @override
  Player get you =>
      _server?.players.where((p) => p.isYou).firstOrNull ?? _account ?? (throw StateError('Not signed up yet.'));

  @override
  ServerSession get server => _server ?? (throw StateError('Not in a server yet.'));

  @override
  Duration get refreshInterval => const Duration(seconds: 5);

  @override
  Future<void> signIn() async {
    if (_api == null) throw StateError(_signInProblem!);
    await _auth.signIn();
  }

  @override
  Future<void> signOut() async {
    if (_api == null) throw StateError(_signInProblem!);
    // The next player on this device shouldn't find your drawings. Before
    // Auth0, which may leave the page.
    _sketches.clear();
    _sketchLoads.clear();
    try {
      await _sketchStore.clear();
      _localCache.clear();
    } catch (_) {
      // Nothing kept, or storage unavailable.
    }
    await _auth.signOut();
    _account = null;
    _canEditContent = false;
    _canManageServers = false;
    _server = null;
    _myServers = const [];
    _returnServerCode = null;
    _assignments = const [];
    _setupDrawings = {};
    _pool = const [];
    _collection = const [];
    _challengers = const [];
    _achievements = const [];
    _tickets = 0;
    _gifts = const [];
    _suggestedFirstName = '';
    _signInProblem = null;
    _loadProblem = null;
    _setPhase(GamePhase.signIn);
  }

  @override
  Future<void> signUp(String firstName) async {
    _setAccount(await _put('/me', {'first_name': firstName.trim()}));
    await _loadServer();
  }

  @override
  String get accountName => (_account ?? (throw StateError('Not signed up yet.'))).name;

  @override
  Future<void> rename(String firstName) async {
    _setAccount(await _put('/me', {'first_name': firstName.trim()}));
    notifyListeners();
  }

  @override
  Future<void> createServer(
    List<String> otherNames, {
    String? yourName,
    bool isTest = false,
    bool speed = false,
  }) async => _enterServer(
    await _post('/servers', {
      'other_names': otherNames,
      if (yourName?.trim() case final name? when name.isNotEmpty) 'your_name': name,
      'is_test': isTest,
      'mode': speed ? 'speed' : 'regular',
    }),
  );

  @override
  Future<ServerSession> previewServer(String code) async {
    final server = _serverResponse(await _get('/servers/$code'));
    if (server.phase == api.ServerResponsePhaseEnum.cancelled) {
      throw const ApiException(410, 'This server was cancelled.');
    }
    return _parseServer(server);
  }

  @override
  Future<void> joinServer(ServerSession server, Player seat) async =>
      _enterServer(await _post('/servers/${server.code}/seats/${_seatPosition(seat)}/claim'));

  @override
  String? get serverNotice => _serverNotice;

  @override
  Future<void> refreshServer() async {
    await _enterServer(await _get('/servers/${server.code}'));
  }

  @override
  Future<void> cancelServer() async {
    await _guard(() => _api!.delete('/servers/${server.code}'));
    _leaveServer(null);
  }

  /// Back to creating or joining a server, with [notice] if given; with
  /// other servers left, the screen offers to go back to the newest one.
  void _leaveServer(String? notice) {
    final left = _server?.code;
    _clearServer();
    _myServers = [
      for (final s in _myServers)
        if (s.code != left && s.phase != ServerPhase.cancelled) s,
    ];
    _returnServerCode = _myServers.firstOrNull?.code;
    _serverNotice = notice;
    _setPhase(GamePhase.server);
    unawaited(_refreshMyServersQuietly());
  }

  /// Forgets the server you're on and its game.
  void _clearServer() {
    _server = null;
    _assignments = const [];
    _setupDrawings = {};
    _pool = const [];
    _collection = const [];
    _challengers = const [];
    _achievements = const [];
    _tickets = 0;
    _gifts = const [];
  }

  @override
  Future<void> startSetup() async => _enterServer(await _post('/servers/${server.code}/setup'));

  @override
  List<DrawingAssignment> get assignments => _assignments;

  @override
  CharacterCard? setupDrawing(DrawingAssignment assignment) => _setupDrawings[assignment.id];

  @override
  Future<void> submitSetupDrawing(DrawingAssignment assignment, Sketch sketch, String title) async {
    final json = await _put('/servers/${server.code}/assignments/${_assignmentKey(assignment)}/drawing', {
      'title': title.trim(),
      'sketch': SketchJson.encode(sketch),
    });
    _setupDrawings[assignment.id] = await _loadCharacter(
      server,
      _read('character response', json, api.CharacterResponse.fromJson, api.CharacterResponse.requiredKeys),
      known: sketch,
    );
    notifyListeners();
  }

  // Not available yet ------------------------------------------------------------

  @override
  List<String> get suggestedPlayerNames => const [];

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

  /// [collection] as sorted from [_sortedFrom].
  List<OwnedCard> _sortedCollection = const [];
  List<OwnedCard>? _sortedFrom;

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

  /// A week's boost stars and why, from the API; null stays null.
  static BoostBalance? _boostBalanceOf(api.BoostBalanceResponse? balance) => switch (balance) {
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

  @override
  List<HurryPlan> get incomingHurries => _incomingHurries;

  @override
  Player? get hurrySentTo => _hurrySentTo;

  @override
  String? get hurryMessage => _hurryMessage;

  @override
  Future<void> launch() async => _enterServer(await _post('/servers/${server.code}/setup/done'));

  @override
  Future<void> submitPrompt(String title, Player subject) async {
    final json = await _post('/servers/${server.code}/today/prompt', {
      'title': title.trim(),
      'subject_position': _seatPosition(subject),
    });
    // The title earns stars: show them now, not with the next reward.
    final (_, gacha) = await (_setToday(server, json), _gachaOf(json)).wait;
    _setGacha(gacha);
    notifyListeners();
  }

  @override
  /// The challenger joins the pool and earns a pull. Today's hurries count
  /// in your Hurry Crew now: this week's player stats are asked anew.
  Future<void> submitChallenger(Sketch sketch) async {
    final json = await _put('/servers/${server.code}/today/challenger', {'sketch': SketchJson.encode(sketch)});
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
  }

  @override
  Future<void> submitFighters(List<OwnedCard> fighters) async {
    final json = await _put('/servers/${server.code}/today/fighters', {
      'character_ids': [for (final owned in fighters) owned.card.id],
    });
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
    final json = await _put('/servers/${server.code}/today/one-more', {
      'character_ids': [for (final owned in fighters) owned.card.id],
    });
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

  Future<void> _abandonOneMore(ServerSession server) async =>
      _setToday(server, await _post('/servers/${server.code}/today/one-more/abandon'));

  @override
  Future<void> declineOneMore() async {
    if (!rewardsHeld) return;
    await _declineOneMore(server);
    notifyListeners();
  }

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
    final json = await _post('/servers/${server.code}/today/surrender');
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
    final json = await _put('/servers/${server.code}/today/boosts', {
      'boosts': [
        for (final MapEntry(key: id, value: n) in stars.entries) {'challenger_id': id, 'stars': n},
      ],
    });
    final (_, challengers) = await (_setToday(server, json), _get('/servers/${server.code}/challengers')).wait;
    await _setChallengers(server, challengers);
    notifyListeners();
  }

  /// The answer to GET [path], kept on the device under [key] while
  /// [stillCurrent] holds for it and the [day] it was asked on, unless
  /// [refresh]. Nothing is kept for a null answer.
  Future<Object?> _kept(
    String key,
    String path, {
    required bool refresh,
    required bool Function(Object? json, int askedOn) stillCurrent,
  }) async {
    if (!refresh) {
      try {
        if (_localCache.read(key) case final String kept) {
          if (jsonDecode(kept) case {
            'asked_on': int askedOn,
            'json': final cached,
          } when stillCurrent(cached, askedOn)) {
            _prefetchSketches(cached);
            return cached;
          }
        }
      } catch (_) {
        // A broken copy: ask again.
      }
    }
    final askedOn = day;
    final json = await _get(path);
    if (json != null) _localCache.write(key, jsonEncode({'asked_on': askedOn, 'json': json}));
    return json;
  }

  /// Whether a kept answer about a week, [json], still holds: until the
  /// next week is over, a week after the day under its [key] (the last day
  /// it counts, or the last day of its votes).
  bool _untilNextWeekIsOver(Object? json, [String key = 'to_day']) =>
      json is Map && json[key] is int && day <= (json[key] as int) + 7;

  /// [_kept], or with [reveal] the answer to GET [path] with `reveal=true`,
  /// what the week ranking keeps secret, for server admins: always asked
  /// anew, and never kept, so it doesn't show without [reveal].
  Future<Object?> _ranking(
    String key,
    String path, {
    required bool refresh,
    required bool reveal,
    required bool Function(Object? json, int askedOn) stillCurrent,
  }) => reveal
      ? _get('$path${path.contains('?') ? '&' : '?'}reveal=true')
      : _kept(key, path, refresh: refresh, stillCurrent: stillCurrent);

  static ArenaStatus? _arenaStatusOf(api.ArenaStatus? arena) => switch (arena) {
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

  /// A round of the Arena from the API, keeping today's Arena and your stars
  /// up to date.
  Future<ArenaRound> _setArenaRound(Object? json) async {
    final round = _read('Arena round', json, api.ArenaResponse.fromJson, api.ArenaResponse.requiredKeys);
    final server = this.server;
    final status = _arenaStatusOf(round.status);
    Future<(CharacterCard, CharacterCard)?> pair(List<api.CharacterResponse>? matchup) async => switch (matchup) {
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
  Future<ArenaRound> arenaRound() async => _setArenaRound(await _get('/servers/${server.code}/arena'));

  @override
  Future<ArenaRound> arenaVote(CharacterCard first, CharacterCard second, {CharacterCard? winner}) async =>
      _setArenaRound(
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
    final path = '/servers/${server.code}/arena/ranking${mine ? '?mine=true${thisWeek ? '&this_week=true' : ''}' : ''}';
    final json = mine && thisWeek && !reveal
        // Your votes change it: always asked anew.
        ? await _get(path)
        : await _ranking(
            // Its challengers carry your own standings since 0.67.0.
            'arena-ranking${mine ? '-mine' : ''}-v2:${server.code}',
            path,
            refresh: refresh,
            reveal: reveal,
            // Until the next Arena is decided, the day after its week of votes.
            stillCurrent: (json, _) => _untilNextWeekIsOver(json, 'ends_on'),
          );
    if (json == null) return null;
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

  // The campaign --------------------------------------------------------------

  /// Speed mode has no campaign.
  @override
  bool get hasCampaign => !server.isSpeed;

  @override
  Future<List<CampaignWorld>> campaignWorlds() async {
    final server = this.server;
    final campaign = _campaign(await _get('/servers/${server.code}/campaign'));
    final worlds = [for (final world in campaign.worlds) await _campaignWorld(server, world)];
    _campaignSharing = await _sharing(server, campaign);
    return worlds;
  }

  static api.CampaignResponse _campaign(Object? json) =>
      _read('campaign', json, api.CampaignResponse.fromJson, api.CampaignResponse.requiredKeys);

  static api.CampaignWorldResponse _world(Object? json) =>
      _read('campaign world', json, api.CampaignWorldResponse.fromJson, api.CampaignWorldResponse.requiredKeys);

  @override
  CampaignSharing get campaignSharing => _campaignSharing;
  CampaignSharing _campaignSharing = CampaignSharing.none;

  @override
  Future<CampaignSharing> shareCampaignHero(OwnedCard? hero) async {
    final server = this.server;
    final json = await _put('/servers/${server.code}/campaign/shared-hero', {'character_id': hero?.card.id});
    _campaignSharing = await _sharing(server, _campaign(json));
    notifyListeners();
    return _campaignSharing;
  }

  @override
  Future<CampaignWorld> campaignSupport(CampaignWorld world, CampaignStage stage, SharedHero? support) async {
    final server = this.server;
    return _campaignWorld(
      server,
      _world(
        await _put('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/support', {
          'owner_position': support == null ? null : _seatPosition(support.owner),
        }),
      ),
    );
  }

  /// The shared heroes of a campaign response.
  Future<CampaignSharing> _sharing(ServerSession server, api.CampaignResponse campaign) async => CampaignSharing(
    yours: await _sharedHero(server, campaign.sharedHero),
    others: [for (final other in campaign.sharedHeroes) (await _sharedHero(server, other))!],
  );

  /// The upgrades a response lists for a hero, by name.
  static List<UpgradeEffect> _effects(List<String> upgrades) => [
    for (final effect in upgrades)
      UpgradeEffect.values.asNameMap()[effect] ?? (throw FormatException('Unknown upgrade $effect.')),
  ];

  /// The element a response gives a hero, by name; null for none.
  static ElementKind? _element(Object? element) => switch (element) {
    final String element => ElementKind.values.asNameMap()[element],
    _ => null,
  };

  /// A shared hero, with its owner's upgrades; null for none.
  Future<SharedHero?> _sharedHero(ServerSession server, api.CampaignSharedHero? shared) async => switch (shared) {
    null => null,
    final shared => SharedHero(
      owner: _seat(server, shared.ownerPosition),
      hero: OwnedCard(await _card(server, shared.character))
        ..unlocked.addAll(_effects(shared.upgrades))
        ..element = _element(shared.element),
      owned: shared.owned,
    ),
  };

  @override
  Future<CampaignFightResult> campaignFight(CampaignWorld world, CampaignStage stage, List<OwnedCard> fighters) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/fights', {
      'fighter_ids': [for (final o in fighters) o.card.id],
    });
    final result = _read(
      'campaign fight',
      json,
      api.CampaignFightResult.fromJson,
      api.CampaignFightResult.requiredKeys,
    );
    final after = await _campaignWorld(server, result.world);
    // The clear's pull and medal stars, given out with it.
    _tickets = result.tickets;
    _stars = result.stars;
    notifyListeners();
    final foes = {
      for (final s in after.stages)
        for (final f in s.fights)
          for (final foe in f.foes) foe.card.id: foe,
    };
    return CampaignFightResult(
      world: after,
      fight: await _campaignFight(server, result.fight, foes, after.stages[stage.number - 1]),
      cleared: result.cleared,
      pulls: result.pulls,
      medals: {for (final m in result.medals) _byWireName(CampaignMedal.values, m)},
    );
  }

  @override
  Future<CampaignWorld> campaignRetry(CampaignWorld world, CampaignStage stage) async {
    final server = this.server;
    return _campaignWorld(
      server,
      _world(await _post('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/retry')),
    );
  }

  /// The value of [values] whose name is [wire] in snake case: "giant_slayer"
  /// for `giantSlayer`.
  static T _byWireName<T extends Enum>(List<T> values, Object? wire) {
    String snake(String name) => name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');
    return values.firstWhere((v) => snake(v.name) == wire, orElse: () => throw FormatException('Unknown $wire.'));
  }

  Future<CampaignWorld> _campaignWorld(ServerSession server, api.CampaignWorldResponse world) async {
    final foes = <String, CampaignFoe>{};
    for (final entry in world.challengers) {
      final rankedChallenger = await _rankedChallenger(server, entry.ranked);
      foes[rankedChallenger.card.id] = CampaignFoe(
        entry: rankedChallenger,
        rating: entry.rating?.toDouble(),
        arenaStars: entry.arenaStars,
      );
    }
    CampaignFoe foe(String id) => foes[id] ?? (throw FormatException('Unknown challenger $id.'));
    final parsed = <CampaignStage>[];
    final progress = <int, StageProgress>{};
    for (final stage in world.stages) {
      final campaignStage = CampaignStage(
        number: stage.number,
        theme: DailyTheme.values.byName(stage.theme),
        name: stage.name,
        fights: [
          for (final fight in stage.fights) CampaignFight([for (final id in fight) foe(id)]),
        ],
        gallery: [for (final id in stage.gallery) foe(id).entry],
        twist: _byWireName(CampaignTwist.values, stage.twist),
        heroPar: stage.heroPar,
        ability: _byWireName(CampaignAbility.values, stage.ability),
      );
      parsed.add(campaignStage);
      progress[stage.number] = StageProgress(
        cleared: stage.cleared,
        medals: {for (final m in stage.medals) _byWireName(CampaignMedal.values, m)},
        attempt: [for (final fight in stage.attempt) await _campaignFight(server, fight, foes, campaignStage)],
        support: await _sharedHero(server, stage.support),
      );
    }
    return CampaignWorld(
      id: 'world-${world.week}',
      week: world.week,
      number: weekOf(world.week),
      name: world.name,
      presenter: switch (world.presenter) {
        final presenter? => await _card(server, presenter),
        null => null,
      },
      stages: parsed,
      winRates: WeekWinRates(
        fromDay: world.week + 1,
        toDay: world.week + 7,
        rates: [for (final rate in world.winRates) _winRate(server, rate)],
      ),
      progress: progress,
    );
  }

  static WinRate _winRate(ServerSession server, api.WinRate rate) => WinRate(
    player: _seat(server, rate.playerPosition),
    against: _seat(server, rate.againstPosition),
    matchups: rate.matchups,
    wins: rate.wins,
    voters: rate.voters,
  );

  /// A fight of [stage], its challengers among [foes].
  Future<FightSetup> _campaignFight(
    ServerSession server,
    api.CampaignFightResponse fight,
    Map<String, CampaignFoe> foes,
    CampaignStage stage,
  ) async {
    final ids = fight.challengerIds;
    final challengers = [for (final id in ids) foes[id] ?? (throw FormatException('Unknown challenger $id.'))];
    final lead = challengers.first;
    return FightSetup(
      id: 'campaign-${stage.number}-${ids.join('-')}-${fight.fighters.length}',
      owner: you,
      challenger: lead.card,
      fighters: [
        for (final fighter in fight.fighters)
          FighterEntry(
            card: await _card(server, fighter.character),
            effects: _effects(fighter.upgrades),
            element: _element(fighter.element),
            extraStars: fighter.extraStars,
            abilityStars: fighter.abilityStars,
          ),
      ],
      day: day,
      boostStars: lead.entry.boostStars,
      challengerExtraStars: fight.challengerExtraStars,
      arenaStars: lead.arenaStars,
      companions: [for (final c in challengers.skip(1)) c.card],
      companionStarList: [for (final c in challengers.skip(1)) c.starParts],
      campaign: true,
      bossAbilityStars: fight.bossAbilityStars,
    );
  }

  /// A challenger of a week's ranking, with its details.
  Future<RankedChallenger> _rankedChallenger(ServerSession server, api.RankedChallenger entry) async =>
      RankedChallenger(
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
            ChallengerFight(player: _seat(server, fight.playerPosition), challengerWon: fight.challengerWon),
        ],
      );

  @override
  Future<WeekRanking?> weekRanking({bool refresh = false, bool reveal = false}) async {
    final server = this.server;
    final json = await _ranking(
      'ranking:${server.code}',
      '/servers/${server.code}/ranking',
      refresh: refresh,
      reveal: reveal,
      stillCurrent: (json, _) => _stillCurrent(server, json),
    );
    if (json == null) return null;
    final ranking = _read('ranking', json, api.RankingResponse.fromJson, api.RankingResponse.requiredKeys);
    return WeekRanking(
      day: ranking.day,
      challengers: [for (final entry in ranking.challengers) await _rankedChallenger(server, entry)],
    );
  }

  /// Whether a kept week ranking is still the latest: until the next week
  /// is over, the day after its finale, a week later. A speed session's
  /// ranking is final. One kept before rankings had several weekly heroes
  /// (and the artists' boost stars) is asked again, so they show.
  bool _stillCurrent(ServerSession server, Object? json) =>
      json is Map &&
      json['day'] is int &&
      json['challengers'] is List &&
      (json['challengers'] as List).every((c) => c is Map && c.containsKey('artist_boost_stars')) &&
      (server.isSpeed || _untilNextWeekIsOver(json, 'day'));

  static String _playerStatsKey(StatPeriod period, ServerSession server) => 'player-stats:${period.key}:${server.code}';

  @override
  Future<PlayerStats?> playerStats(StatPeriod period, {bool refresh = false, bool reveal = false}) async {
    final server = this.server;
    if (server.isSpeed) return null;
    final json = await _ranking(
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
    );
    if (json == null) return null;
    final stats = _read('player stats', json, api.PlayerStatsResponse.fromJson, api.PlayerStatsResponse.requiredKeys);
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
      portrayed: [for (final entry in stats.portrayed) (_seat(server, entry.playerPosition), entry.challengers)],
      boostBalance: _boostBalanceOf(stats.boostBalance),
      boostNextWeek: stats.boostNextWeek,
    );
  }

  @override
  Future<PlayerWeekDetails?> playerWeek(Player player, {bool refresh = false}) async {
    final server = this.server;
    if (server.isSpeed) return null;
    final position = _seatPosition(player);
    final json = await _kept(
      // v2: with all of their fights, won or lost (0.74.0); the ones kept
      // before, their wins alone, are asked again.
      'player-week:v2:$position:${server.code}',
      '/servers/${server.code}/player-stats/last-week/$position',
      refresh: refresh,
      // Until the next week is over, like last week's stats.
      stillCurrent: (json, _) => _untilNextWeekIsOver(json),
    );
    if (json == null) return null;
    final week = _read('player week', json, api.PlayerWeekResponse.fromJson, api.PlayerWeekResponse.requiredKeys);
    return PlayerWeekDetails(
      player: player,
      fromDay: week.fromDay,
      toDay: week.toDay,
      fights: [for (final fight in week.fights) await _parseFight(server, fight)],
      hurries: [
        for (final hurry in week.hurries)
          ReceivedHurry(day: hurry.day, date: _date(hurry.date), sender: _seat(server, hurry.senderPosition)),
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

  @override
  Future<WeekWinRates?> winRates({bool refresh = false}) async {
    final server = this.server;
    if (server.isSpeed) return null;
    final json = await _kept(
      // v5: with their voters (0.54.0); the ones kept before are asked
      // again.
      'win-rates:v5:${server.code}',
      '/servers/${server.code}/win-rates',
      refresh: refresh,
      // They hold for the week after the one they count.
      stillCurrent: (json, _) => _untilNextWeekIsOver(json),
    );
    final rates = _read('win rates', json, api.WinRatesResponse.fromJson, api.WinRatesResponse.requiredKeys);
    return WeekWinRates(
      fromDay: rates.fromDay,
      toDay: rates.toDay,
      rates: [for (final rate in rates.winRates) _winRate(server, rate)],
    );
  }

  @override
  Future<List<FightDay>> fightDays({bool refresh = false}) async {
    final server = this.server;
    final json = await _kept(
      'fight-days:${server.code}',
      '/servers/${server.code}/fights',
      refresh: refresh,
      // Kept for the day: tomorrow, today's fights join them.
      stillCurrent: (_, askedOn) => askedOn == day,
    );
    return [
      for (final day in _readList('fight day', json, api.FightDay.fromJson, api.FightDay.requiredKeys))
        FightDay(day: day.day, date: _date(day.date)),
    ];
  }

  @override
  Future<List<FightSetup>> fightsOn(int day) async {
    final server = this.server;
    // A past day's fights are over: kept for good.
    final json = await _kept(
      'fights:${server.code}:$day',
      '/servers/${server.code}/fights/$day',
      refresh: false,
      stillCurrent: (_, _) => true,
    );
    return [for (final fight in _fights(json)) await _parseFight(server, fight)];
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
  Future<List<PullOutcome>> pull(int count, {GachaBanner banner = GachaBanner.standard, bool topUp = false}) async {
    final json = await _post('/servers/${server.code}/pulls', {
      'count': count,
      'banner': banner.name,
      if (topUp) 'top_up': true,
    });
    final pulled = _read('pulls response', json, api.PullsResponse.fromJson, api.PullsResponse.requiredKeys);
    final byId = {for (final card in _pool) card.id: card};
    final results = [
      for (final outcome in pulled.outcomes)
        PullOutcome(
          card: byId[outcome.character.id] ?? (throw const FormatException('Unexpected pull outcome.')),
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
    final json = await _put('/servers/${server.code}/collection/${owned.card.id}/element', {'element': element.name});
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

  @override
  bool get canAdvanceDay => (_server?.isTest == true || _server?.isSpeed == true) && _server!.isAdmin;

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
