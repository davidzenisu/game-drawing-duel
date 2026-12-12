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
    if (json is! Map || json['id'] is! String || json['first_name'] is! String) {
      throw const FormatException('Unexpected player response.');
    }
    _account = Player(id: 'player-${json['id']}', name: json['first_name'] as String, isYou: true);
    _canEditContent = json['can_edit_content'] == true;
    _canManageServers = json['can_manage_servers'] == true;
    _tutorialsSeen = {for (final key in json['tutorials_seen'] as List? ?? const []) key as String};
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

  ContentEntry _contentEntry(Object? json) {
    if (json case {
      'id': String id,
      'theme': String theme,
      'text': String text,
      'premade_title': String premadeTitle,
      'created_at': String createdAt,
    }) {
      return ContentEntry(
        id: id,
        theme: _theme(theme),
        text: text,
        premadeTitle: premadeTitle,
        createdAt: DateTime.parse(createdAt),
      );
    }
    throw _unexpected('content entry', json, const ['id', 'theme', 'text', 'premade_title', 'created_at']);
  }

  /// Names what's wrong with a response object: the first of [textFields]
  /// that's missing or not a string, e.g. after the API changed.
  static FormatException _unexpected(String what, Object? json, List<String> textFields) {
    if (json is! Map) return FormatException('Unexpected $what: not an object.');
    for (final field in textFields) {
      if (!json.containsKey(field)) return FormatException('Unexpected $what: "$field" is missing.');
      if (json[field] is! String) return FormatException('Unexpected $what: "$field" is not text.');
    }
    return FormatException('Unexpected $what.');
  }

  @override
  Future<List<ContentEntry>> contentEntries(DailyTheme theme) async {
    final json = await _get('/content/hints?theme=${theme.name}');
    if (json is! List) throw const FormatException('Unexpected content response.');
    return [for (final entry in json) _contentEntry(entry)];
  }

  @override
  Future<ContentAddResult> addContent(DailyTheme theme, List<HintDraft> hints) async {
    final json = await _post('/content/hints', {
      'theme': theme.name,
      'hints': [
        for (final hint in hints) {'text': hint.text, 'premade_title': hint.premadeTitle},
      ],
    });
    if (json case {'added': List added, 'skipped': List skipped}) {
      return ContentAddResult(
        added: [for (final entry in added) _contentEntry(entry)],
        skipped: [for (final text in skipped) text as String],
      );
    }
    throw const FormatException('Unexpected content response.');
  }

  @override
  Future<ContentAddResult> addContentBatch(List<ThemedHintDraft> hints) async {
    final json = await _post('/content/hints/batch', {
      'hints': [
        for (final hint in hints) {'theme': hint.theme.name, 'text': hint.text, 'premade_title': hint.premadeTitle},
      ],
    });
    if (json case {'added': List added, 'skipped': List skipped}) {
      return ContentAddResult(
        added: [for (final entry in added) _contentEntry(entry)],
        skipped: [for (final text in skipped) text as String],
      );
    }
    throw const FormatException('Unexpected content response.');
  }

  @override
  Future<void> retireContent(ContentEntry entry) async {
    await _delete('/content/hints/${entry.id}');
  }

  SetupHintEntry _setupHintEntry(Object? json) {
    if (json case {'id': String id, 'prompt': String prompt, 'text': String text, 'created_at': String createdAt}) {
      return SetupHintEntry(
        id: id,
        prompt: SetupPrompt.values.asNameMap()[prompt] ?? (throw FormatException('Unknown prompt $prompt.')),
        text: text,
        createdAt: DateTime.parse(createdAt),
      );
    }
    throw _unexpected('starter prompt', json, const ['id', 'prompt', 'text', 'created_at']);
  }

  @override
  Future<List<SetupHintEntry>> setupHints(SetupPrompt prompt) async {
    final json = await _get('/content/setup-hints?prompt=${prompt.name}');
    if (json is! List) throw const FormatException('Unexpected starter prompts response.');
    return [for (final entry in json) _setupHintEntry(entry)];
  }

  @override
  Future<SetupHintAddResult> addSetupHints(SetupPrompt prompt, List<String> texts) async {
    final json = await _post('/content/setup-hints', {'prompt': prompt.name, 'texts': texts});
    if (json case {'added': List added, 'skipped': List skipped}) {
      return SetupHintAddResult(
        added: [for (final entry in added) _setupHintEntry(entry)],
        skipped: [for (final text in skipped) text as String],
      );
    }
    throw const FormatException('Unexpected starter prompts response.');
  }

  @override
  Future<SetupHintAddResult> addSetupHintsBatch(List<SetupHintDraft> hints) async {
    final json = await _post('/content/setup-hints/batch', {
      'hints': [
        for (final hint in hints) {'prompt': hint.prompt.name, 'text': hint.text},
      ],
    });
    if (json case {'added': List added, 'skipped': List skipped}) {
      return SetupHintAddResult(
        added: [for (final entry in added) _setupHintEntry(entry)],
        skipped: [for (final text in skipped) text as String],
      );
    }
    throw const FormatException('Unexpected starter prompts response.');
  }

  @override
  Future<void> retireSetupHint(SetupHintEntry entry) async {
    await _delete('/content/setup-hints/${entry.id}');
  }

  /// Back to the server this device was on last, else your newest one, or
  /// to creating or joining one.
  Future<void> _loadServer() async {
    final servers = await _get('/servers/mine');
    if (servers is! List) throw const FormatException('Unexpected servers response.');
    _myServers = [for (final json in servers) _parseSummary(json)];
    if (servers.isEmpty) return _setPhase(GamePhase.server);
    final last = _localCache.read(_lastServerKey);
    await _enterServer(servers.firstWhere((json) => json is Map && json['code'] == last, orElse: () => servers.first));
  }

  /// Where the code of the server this device was on last is kept.
  static const _lastServerKey = 'last-server';

  List<ServerSummary> _myServers = const [];

  @override
  List<ServerSummary> get myServers => _myServers;

  String? _returnServerCode;

  @override
  String? get returnServerCode => _returnServerCode;

  static ServerSummary _parseSummary(Object? json) {
    if (json case {'code': String code, 'phase': String phase, 'seats': List seats, 'is_test': bool isTest}) {
      return ServerSummary(
        code: code,
        phase: ServerPhase.values.asNameMap()[phase] ?? (throw FormatException('Unknown server phase $phase.')),
        playerCount: seats.length,
        isSpeed: json['mode'] == 'speed',
        isTest: isTest,
        waitingOnYou: json['waiting_on_you'] == true,
      );
    }
    throw const FormatException('Unexpected server response.');
  }

  @override
  Future<void> refreshMyServers() async {
    final servers = await _get('/servers/mine');
    if (servers is! List) throw const FormatException('Unexpected servers response.');
    _myServers = [for (final json in servers) _parseSummary(json)];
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
    final json = await _get('/servers/${server.code}/player-stats/streak');
    if (json case {'current': int current, 'longest': int longest, 'starts_over_on': String startsOverOn}) {
      _addictStreak = (
        server.code,
        AddictStreak(current: current, longest: longest, startsOverOn: DateTime.parse('${startsOverOn}T00:00:00Z')),
      );
      notifyListeners();
    } else {
      throw const FormatException('Unexpected streak response.');
    }
  }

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
  Future<void> _enterServer(Object? json) async {
    final server = _parseServer(json);
    _serverNotice = null;
    switch ((json as Map)['phase']) {
      case 'lobby':
        _server = server;
        _entered(ServerPhase.lobby);
        _setPhase(GamePhase.lobby);
      case 'setup':
        await _loadSetup(server);
        _server = server;
        _entered(ServerPhase.setup);
        _setPhase(GamePhase.setup);
      // A finished speed mode session stays in the daily hub, see
      // [sessionOver].
      case 'running' || 'finished':
        await _loadPool(server);
        _server = server;
        _entered(json['phase'] == 'finished' ? ServerPhase.finished : ServerPhase.running);
        _setPhase(GamePhase.daily);
      case 'cancelled':
        // Seen: from now on it's no longer one of your servers.
        await _post('/servers/${server.code}/dismiss');
        final by = json['cancelled_by'];
        _leaveServer(by is String ? '$by cancelled server ${server.code}.' : 'Server ${server.code} was cancelled.');
      default:
        throw const FormatException('Unexpected server phase.');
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
  ServerSession _parseServer(Object? json) {
    if (json is! Map ||
        json['code'] is! String ||
        json['seats'] is! List ||
        json['is_admin'] is! bool ||
        json['is_test'] is! bool ||
        json['phase'] is! String) {
      throw const FormatException('Unexpected server response.');
    }
    final yourPosition = json['your_position'];
    final players = <Player>[];
    final joined = <String>{};
    final setupDone = <String>{};
    for (final seat in json['seats'] as List) {
      if (seat is! Map ||
          seat['position'] is! int ||
          seat['name'] is! String ||
          seat['joined'] is! bool ||
          seat['setup_done'] is! bool) {
        throw const FormatException('Unexpected seat in server response.');
      }
      final position = seat['position'] as int;
      final player = Player(id: _seatId(position), name: seat['name'] as String, isYou: position == yourPosition);
      players.add(player);
      if (seat['joined'] as bool) joined.add(player.id);
      if (seat['setup_done'] as bool) setupDone.add(player.id);
    }
    return ServerSession(
      code: json['code'] as String,
      players: players,
      isAdmin: json['is_admin'] as bool,
      joined: joined,
      isTest: json['is_test'] as bool,
      isSpeed: json['mode'] == 'speed',
      setupEndsAt: switch (json['setup_ends_at']) {
        final String at => DateTime.parse(at),
        _ => null,
      },
      setupDone: setupDone,
    );
  }

  static String _assignmentId(String id) => 'assignment-$id';

  /// The API's id of [assignment].
  static String _assignmentKey(DrawingAssignment assignment) => assignment.id.substring('assignment-'.length);

  /// Your setup assignments and the drawings you made for them so far.
  Future<void> _loadSetup(ServerSession server) async {
    final json = await _get('/servers/${server.code}/assignments');
    if (json is! List) throw const FormatException('Unexpected assignments response.');
    final assignments = <DrawingAssignment>[];
    final characters = <String, Object?>{};
    for (final item in json) {
      if (item case {
        'id': String id,
        'prompt': String prompt,
        'subject_position': int subject,
        'based_on': String? basedOn,
      }) {
        final assignment = DrawingAssignment(
          id: _assignmentId(id),
          prompt: SetupPrompt.values.asNameMap()[prompt] ?? (throw FormatException('Unknown prompt $prompt.')),
          subject: _seat(server, subject),
          basedOn: basedOn == null ? null : _assignmentId(basedOn),
          hint: switch (item['hint']) {
            final String hint => hint,
            _ => null,
          },
        );
        assignments.add(assignment);
        if (item['character'] != null) characters[assignment.id] = item['character'];
      } else {
        throw const FormatException('Unexpected assignment in response.');
      }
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
    if (pool is! List || collection is! List) throw const FormatException('Unexpected pool response.');
    _pool = await Future.wait([for (final character in pool) _loadCharacter(server, character)]);
    _collection = [
      for (final owned in collection)
        if (owned case {'character': final Object character})
          // Challengers pulled before they left the pool are still yours.
          _setOwned(OwnedCard(await _card(server, character)), owned)
        else
          throw const FormatException('Unexpected character in collection.'),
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
    if (json is! List) throw const FormatException('Unexpected achievements response.');
    _achievements = [
      for (final achievement in json)
        if (achievement case {
          'key': String key,
          'kind': String kind,
          'goal': int goal,
          'progress': int progress,
          'stars': int stars,
          'collected': bool collected,
        })
          Achievement(
            key: key,
            kind: AchievementKind.values.byName(kind),
            goal: goal,
            progress: progress,
            stars: stars,
            collected: collected,
            player: switch (achievement['player_position']) {
              final int position => _seat(server, position),
              _ => null,
            },
            rarity: switch (achievement['rarity']) {
              final String rarity => Rarity.values.byName(rarity),
              _ => null,
            },
          )
        else
          throw const FormatException('Unexpected achievement.'),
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

  static List<Gift> _parseGifts(Object? json) => switch (json) {
    List gifts => [
      for (final gift in gifts)
        if (gift case {'id': String id, 'message': String message, 'pulls': int pulls, 'sent_at': String sentAt})
          Gift(
            id: id,
            message: message,
            pulls: pulls,
            stars: gift['stars'] as int? ?? 0,
            sentAt: DateTime.parse(sentAt),
          )
        else
          throw const FormatException('Unexpected gift.'),
    ],
    _ => throw const FormatException('Unexpected gifts.'),
  };

  @override
  Future<void> acceptGift(Gift gift) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/gifts/${gift.id}/accept');
    _gifts = _parseGifts(_items(json));
    _setGacha(await _gachaOf(json));
    notifyListeners();
  }

  static Suggestion _parseSuggestion(Object? json) => switch (json) {
    {
      'id': String id,
      'kind': String kind,
      'title': String title,
      'description': String description,
      'status': String status,
      'author': String author,
      'created_at': String createdAt,
      'votes': int votes,
      'voted': bool voted,
      'yours': bool yours,
      'removable': bool removable,
    } =>
      Suggestion(
        id: id,
        kind: SuggestionKind.values.byName(kind),
        title: title,
        description: description,
        status: SuggestionStatus.fromApi(status),
        author: author,
        createdAt: DateTime.parse(createdAt),
        votes: votes,
        voted: voted,
        yours: yours,
        removable: removable,
      ),
    _ => throw const FormatException('Unexpected suggestion.'),
  };

  @override
  Future<List<Suggestion>> suggestions() async => switch (await _get('/servers/${server.code}/suggestions')) {
    List suggestions => [for (final s in suggestions) _parseSuggestion(s)],
    _ => throw const FormatException('Unexpected suggestions.'),
  };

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
  Future<List<AdminDrawing>> serverDrawings(String serverCode) async =>
      switch (await _get('/manage/servers/$serverCode/drawings')) {
        List drawings => [
          for (final drawing in drawings)
            if (drawing case {
              'id': String id,
              'day': int? day,
              'date': String? date,
              'artist': String artist,
              'subject': String subject,
              'title': String title,
              'rarity': String rarity,
            })
              AdminDrawing(
                id: id,
                day: day,
                date: date == null ? null : DateTime.parse('${date}T00:00:00Z'),
                artist: artist,
                subject: subject,
                title: title,
                rarity: Rarity.values.asNameMap()[rarity] ?? (throw FormatException('Unknown rarity $rarity.')),
              )
            else
              throw const FormatException('Unexpected drawing.'),
        ],
        _ => throw const FormatException('Unexpected drawings.'),
      };

  @override
  Future<DrawingExport> drawingExport(String serverCode) async =>
      switch (await _get('/manage/servers/$serverCode/drawings/export')) {
        {'code': String _, 'drawings': List _} && final Map json => DrawingExport(json.cast<String, Object?>()),
        _ => throw const FormatException('Unexpected drawing export.'),
      };

  @override
  Future<Sketch> drawingSketch(String id) async => _sketches[id] ??= await _sketch(id, '/manage/characters/$id/sketch');

  @override
  Future<List<GiftServer>> giftServers() async => switch (await _get('/manage/servers')) {
    List servers => [
      for (final server in servers)
        if (server case {'code': String code, 'speed': bool speed, 'launched': bool launched, 'players': List players})
          GiftServer(
            code: code,
            speed: speed,
            launched: launched,
            players: [
              for (final player in players)
                if (player case {'position': int position, 'name': String name, 'joined': bool joined})
                  (position: position, name: name, joined: joined)
                else
                  throw const FormatException('Unexpected player.'),
            ],
          )
        else
          throw const FormatException('Unexpected server.'),
    ],
    _ => throw const FormatException('Unexpected servers.'),
  };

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
    final sent = switch (json) {
      {'recipients': int recipients} => recipients,
      _ => throw const FormatException('Unexpected gift response.'),
    };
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
    if (json is! List) throw const FormatException('Unexpected challengers response.');
    _challengers = [
      for (final record in json)
        if (record case {'character': final Object character, 'fights': int fights, 'wins': int wins})
          ChallengerRecord(
            card: await _card(server, character),
            fights: fights,
            wins: wins,
            starsToCollect: record['stars_to_collect'] as int? ?? 0,
            starsCollected: record['stars_collected'] as int? ?? 0,
          )
        else
          throw const FormatException('Unexpected challenger.'),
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
  Future<CharacterCard> _card(ServerSession server, Object? json) async {
    if (json case {'id': String id}) {
      return _pool.where((c) => c.id == id).firstOrNull ?? await _loadCharacter(server, json);
    }
    throw const FormatException('Unexpected character.');
  }

  /// A fight from the API, decided with the challenger's boost stars.
  Future<FightSetup> _parseFight(ServerSession server, Object? json) async {
    if (json case {
      'id': String id,
      'day': int day,
      'owner_position': int owner,
      'challenger': final challenger,
      'fighters': List fighters,
      'outcome': {'boost_stars': int boostStars, 'challenger_extra_stars': int challengerExtraStars},
    }) {
      return FightSetup(
        id: id,
        owner: _seat(server, owner),
        challenger: await _card(server, challenger),
        fighters: [
          for (final fighter in fighters)
            if (fighter case {
              'character': final character,
              'upgrades': List upgrades,
              'element': String? element,
              'extra_stars': int extraStars,
            })
              FighterEntry(
                card: await _card(server, character),
                effects: _effects(upgrades),
                element: _element(element),
                extraStars: extraStars,
              )
            else
              throw const FormatException('Unexpected fighter.'),
        ],
        day: day,
        boostStars: boostStars,
        challengerExtraStars: challengerExtraStars,
        byChance: (json as Map)['by_chance'] == true,
        surrendered: json['surrendered'] == true,
        oneMore: switch (json['one_more']) {
          int n => n,
          _ => 0,
        },
        held: json['held'] == true,
        forfeited: json['forfeited'] == true,
      );
    }
    throw const FormatException('Unexpected fight.');
  }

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
    if (json case {'day': int day, 'theme': String theme, 'prompt': final prompt, 'day_ended': List ended}) {
      _day = day;
      _dayTheme = _theme(theme);
      _dayEndsAt = switch (json['ends_at']) {
        final String at => DateTime.parse(at),
        _ => null,
      };
      _sessionOver = server.isSpeed && day > SpeedMode.days.length;
      final you = server.players.firstWhere((p) => p.isYou);
      _promptsToday = prompt != null;
      _yourPrompt = null;
      _promptHint = null;
      _leastPicked = {
        if (prompt case {'least_picked': List positions})
          for (final position in positions.cast<int>()) _seat(server, position),
      };
      if (prompt case {
        'hint': String? hint,
        'theme': String promptTheme,
        'subject_position': int? subject,
        'title': String? title,
      }) {
        _promptTheme = _theme(promptTheme);
        _promptHint = hint;
        _yourPrompt = title == null || subject == null
            ? null
            : ChallengerPrompt(
                id: 'prompt-$day-${you.id}',
                author: you,
                subject: _seat(server, subject),
                theme: _promptTheme,
                title: title,
                day: day,
                hint: hint,
              );
      } else if (prompt != null) {
        throw const FormatException('Unexpected prompt.');
      }
      _promptToDraw = null;
      _yourChallenger = null;
      if (json['to_draw'] case {
        'author_position': int author,
        'subject_position': int drawnSubject,
        'title': String drawnTitle,
        'theme': String drawnTheme,
        'hint': String? drawnHint,
        'premade': bool premade,
        'challenger': final challenger,
      }) {
        _promptToDraw = ChallengerPrompt(
          id: 'prompt-${day - 1}-${_seatId(author)}',
          author: _seat(server, author),
          subject: _seat(server, drawnSubject),
          theme: _theme(drawnTheme),
          title: drawnTitle,
          day: day - 1,
          hint: drawnHint,
          premade: premade,
        );
        if (challenger != null) _yourChallenger = await _loadCharacter(server, challenger, known: known);
      } else if (json['to_draw'] != null) {
        throw const FormatException('Unexpected prompt to draw.');
      }
      _dayEnded = {for (final position in ended) _seat(server, position as int).id};
      _fightChallenger = null;
      _yourFight = null;
      _oneMoreFights = const [];
      _oneMoreChallenger = null;
      _oneMoreAccepted = false;
      if (json['fight'] case {'challenger': final challenger, 'yours': final yours}) {
        _fightChallenger = await _card(server, challenger);
        _yourFight = yours == null ? null : await _parseFight(server, yours);
        final fight = json['fight'] as Map;
        _oneMoreFights = switch (fight['one_more_fights']) {
          List more => [for (final f in more) await _parseFight(server, f)],
          _ => const [],
        };
        if (fight['one_more'] case final Object offered) _oneMoreChallenger = await _card(server, offered);
        _oneMoreAccepted = fight['one_more_accepted'] == true;
      }
      // Sent every day, with a fight or not.
      _restDays = switch (json['rest_days']) {
        Map restDays => {for (final MapEntry(:key, :value) in restDays.entries) key as String: value as int},
        _ => const {},
      };
      _boostForfeited = json['boost_forfeited'] == true;
      _boostBalance = switch (json['boost']) {
        {'balance': final balance} => _parseBoostBalance(balance),
        _ => null,
      };
      _boostNextWeek = switch (json['boost']) {
        {'next_week': true} => true,
        _ => false,
      };
      _boostTargets = switch (json['boost']) {
        null => const [],
        {'targets': List targets} => [
          for (final target in targets)
            if (target case {'challenger': final challenger, 'stars': int stars})
              BoostTarget(challenger: await _card(server, challenger), stars: stars)
            else
              throw const FormatException('Unexpected challenger to boost.'),
        ],
        _ => throw const FormatException('Unexpected boost step.'),
      };
      _hurrySentTo = switch (json['hurry_sent_to']) {
        final int position => _seat(server, position),
        _ => null,
      };
      _hurryMessage = json['hurry_message'] as String?;
      _incomingHurries = [
        for (final hurry in json['incoming_hurries'] as List? ?? const [])
          if (hurry case {'by_position': int by, 'left_seconds': num left})
            HurryPlan(
              by: _seat(server, by).name,
              left: Duration(microseconds: (left * Duration.microsecondsPerSecond).round()),
              message: hurry['message'] as String?,
            )
          else
            throw const FormatException('Unexpected hurry.'),
      ];
      _weeklyHeroes = [
        for (final hero in json['weekly_heroes'] as List? ?? const [])
          if (hero case {'character': final character, 'day': int heroDay, 'stars': int stars, 'place': int place})
            WeeklyHero(card: await _card(server, character), day: heroDay, stars: stars, place: place)
          else
            throw const FormatException('Unexpected weekly hero.'),
      ];
      _arena = _parseArenaStatus(json['arena']);
      _arenaWinners = [
        for (final winner in json['arena_heroes'] as List? ?? const [])
          if (winner case {'character': final character, 'week': int week, 'place': int place})
            ArenaWinner(card: await _card(server, character), week: week, place: place)
          else
            throw const FormatException('Unexpected Arena winner.'),
      ];
      return;
    }
    throw const FormatException('Unexpected day response.');
  }

  /// Copies, upgrades, element and switched off effects of [owned] from the
  /// API's collection entry.
  static OwnedCard _setOwned(OwnedCard owned, Object? json) {
    if (json case {'copies': int copies, 'upgrades': List upgrades, 'element': String? element}) {
      UpgradeEffect effectOf(Object? name) =>
          UpgradeEffect.values.asNameMap()[name] ?? (throw FormatException('Unknown upgrade $name.'));
      owned
        ..copies = copies
        ..unlocked.clear()
        ..unlocked.addAll(upgrades.map(effectOf))
        ..hidden.clear()
        ..hidden.addAll(switch (json['hidden']) {
          final List hidden => hidden.map(effectOf),
          _ => const <UpgradeEffect>[],
        })
        ..element = element == null
            ? null
            : ElementKind.values.asNameMap()[element] ?? (throw FormatException('Unknown element $element.'));
      return owned;
    }
    throw const FormatException('Unexpected character in collection.');
  }

  void _setGacha(Object? json) {
    if (json case {
      'tickets': int tickets,
      'total_pulls': int totalPulls,
      'pulls_until_legend': int untilLegend,
      'beginner_pulls_left': int? beginnerLeft,
      'rate_up': List rateUp,
    }) {
      _tickets = tickets;
      _stars = json['stars'] as int? ?? 0;
      _rateUp = {for (final id in rateUp) id as String};
      _arenaRateUp = {for (final id in json['arena_rate_up'] as List? ?? const []) id as String};
      _gachaStatus = GachaStatus(
        totalPulls: totalPulls,
        pullsUntilLegend: untilLegend,
        beginnerPullsLeft: beginnerLeft,
      );
    } else {
      throw const FormatException('Unexpected gacha response.');
    }
  }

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
      case {
        'id': String id,
        'title': String _,
        'rarity': String _,
        'artist_position': int _,
        'subject_position': int _,
      }:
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
  Future<CharacterCard> _loadCharacter(ServerSession server, Object? json, {Sketch? known}) async {
    if (json case {
      'id': String id,
      'title': String title,
      'rarity': String rarity,
      'prompt': String prompt,
      'artist_position': int artist,
      'subject_position': int subject,
    }) {
      // What you just drew is kept for the next visit, instead of downloaded.
      if (known != null && !_sketches.containsKey(id)) unawaited(_keep(id, SketchJson.encode(known)));
      final sketch = _sketches[id] = known ?? _sketches[id] ?? await _characterSketch(id);
      final theme = switch (json['theme']) {
        final String name => _theme(name),
        _ => null,
      };
      return CharacterCard(
        id: id,
        subject: _seat(server, subject).name,
        title: title,
        rarity: Rarity.values.asNameMap()[rarity] ?? (throw FormatException('Unknown rarity $rarity.')),
        prompt: SetupPrompt.values.asNameMap()[prompt]?.label ?? 'Challenger: ${theme?.label ?? ''}',
        artist: _seat(server, artist).name,
        sketch: sketch,
        day: switch (json['day']) {
          final int day => day,
          _ => 0,
        },
        theme: theme,
        promptAuthor: switch (json['prompt_author_position']) {
          final int position => _seat(server, position).name,
          _ => null,
        },
        premadePrompt: json['default_prompt'] == true,
      );
    }
    throw const FormatException('Unexpected character response.');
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
    final json = await _get('/servers/$code');
    if (json is Map && json['phase'] == 'cancelled') throw const ApiException(410, 'This server was cancelled.');
    return _parseServer(json);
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
    _setupDrawings[assignment.id] = await _loadCharacter(server, json, known: sketch);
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
  static BoostBalance? _parseBoostBalance(Object? json) => switch (json) {
    null => null,
    {
      'from_day': int fromDay,
      'to_day': int toDay,
      'fights': int fights,
      'hero_wins': int heroWins,
      'min_fights': int minFights,
      'previous_stars': int previousStars,
      'step': int step,
      'stars': int stars,
    } =>
      BoostBalance(
        fromDay: fromDay,
        toDay: toDay,
        fights: fights,
        heroWins: heroWins,
        minFights: minFights,
        previousStars: previousStars,
        step: step,
        stars: stars,
      ),
    _ => throw const FormatException('Unexpected boost balance.'),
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

  static ArenaStatus? _parseArenaStatus(Object? json) => switch (json) {
    null => null,
    {
      'week': int week,
      'ends_on': int endsOn,
      'challengers': int challengers,
      'votes_today': int votesToday,
      'cap': int cap,
      'pack': int pack,
      'pack_stars': int packStars,
      'rewarded': bool rewarded,
    } =>
      ArenaStatus(
        week: week,
        endsOn: endsOn,
        challengers: challengers,
        votesToday: votesToday,
        cap: cap,
        pack: pack,
        packStars: packStars,
        rewarded: rewarded,
      ),
    _ => throw const FormatException('Unexpected Arena.'),
  };

  /// A round of the Arena from the API, keeping today's Arena and your stars
  /// up to date.
  Future<ArenaRound> _setArenaRound(Object? json) async {
    if (json is! Map) throw const FormatException('Unexpected Arena round.');
    final server = this.server;
    final status = _parseArenaStatus(json['status']);
    Future<(CharacterCard, CharacterCard)?> pair(Object? json) async => switch (json) {
      null => null,
      [final first, final second] => (await _card(server, first), await _card(server, second)),
      _ => throw const FormatException('Unexpected Arena matchup.'),
    };
    final matchup = await pair(json['matchup']);
    final next = await pair(json['next_matchup']);
    _arena = status;
    if (json['stars'] case final int stars) _stars = stars;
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
    ArenaStanding? standing(Object? json) => switch (json) {
      null => null,
      {'place': int place, 'rating': num rating, 'score': num score, 'matchups': int matchups} => ArenaStanding(
        place: place,
        rating: rating.toDouble(),
        score: score.toDouble(),
        matchups: matchups,
        opponents: ((json as Map)['opponents'] as num?)?.toDouble(),
        qualified: json['qualified'] as bool? ?? true,
      ),
      _ => throw const FormatException('Unexpected Arena standing.'),
    };
    return switch (json) {
      null => null,
      {'week': int week, 'ends_on': int endsOn, 'challengers': List challengers} => ArenaRanking(
        week: week,
        endsOn: endsOn,
        mine: (json as Map)['mine'] == true,
        minMatchups: json['min_matchups'] as int? ?? Arena.minMatchups,
        challengers: [
          for (final entry in challengers)
            if (entry case {
              'character': final character,
              'place': int place,
              'rating': num rating,
              'score': num score,
              'matchups': int matchups,
            })
              ArenaRanked(
                card: await _card(server, character),
                place: place,
                rating: rating.toDouble(),
                score: score.toDouble(),
                matchups: matchups,
                opponents: (entry['opponents'] as num?)?.toDouble(),
                winnerRarity: switch (entry['hero_rarity']) {
                  final String rarity => Rarity.values.byName(rarity),
                  _ => null,
                },
                qualified: entry['qualified'] as bool? ?? true,
                promptAuthor: switch (entry['prompt_author_position']) {
                  final int position => _seat(server, position),
                  _ => null,
                },
                defaultPrompt: entry['default_prompt'] == true,
                everyone: standing(entry['everyone']),
                mine: standing(entry['mine']),
                own: entry['own'] == true,
              )
            else
              throw const FormatException('Unexpected Arena challenger.'),
        ],
      ),
      _ => throw const FormatException('Unexpected Arena ranking.'),
    };
  }

  // The campaign --------------------------------------------------------------

  /// Speed mode has no campaign.
  @override
  bool get hasCampaign => !server.isSpeed;

  @override
  Future<List<CampaignWorld>> campaignWorlds() async {
    final server = this.server;
    final json = await _get('/servers/${server.code}/campaign');
    return switch (json) {
      {'worlds': List worlds} => await () async {
        final parsed = [for (final world in worlds) await _campaignWorld(server, world)];
        _campaignSharing = await _sharing(server, json);
        return parsed;
      }(),
      _ => throw const FormatException('Unexpected campaign.'),
    };
  }

  @override
  CampaignSharing get campaignSharing => _campaignSharing;
  CampaignSharing _campaignSharing = CampaignSharing.none;

  @override
  Future<CampaignSharing> shareCampaignHero(OwnedCard? hero) async {
    final server = this.server;
    final json = await _put('/servers/${server.code}/campaign/shared-hero', {'character_id': hero?.card.id});
    _campaignSharing = await _sharing(server, json);
    notifyListeners();
    return _campaignSharing;
  }

  @override
  Future<CampaignWorld> campaignSupport(CampaignWorld world, CampaignStage stage, SharedHero? support) async {
    final server = this.server;
    return _campaignWorld(
      server,
      await _put('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/support', {
        'owner_position': support == null ? null : _seatPosition(support.owner),
      }),
    );
  }

  /// The shared heroes of a campaign response; none from a backend
  /// without them.
  Future<CampaignSharing> _sharing(ServerSession server, Object? json) async => switch (json) {
    final Map json => CampaignSharing(
      yours: await _sharedHero(server, json['shared_hero']),
      others: [
        for (final other in json['shared_heroes'] as List? ?? const [])
          (await _sharedHero(server, other)) ?? (throw const FormatException('Unexpected shared hero.')),
      ],
    ),
    _ => throw const FormatException('Unexpected campaign sharing.'),
  };

  /// The upgrades a response lists for a hero, by name.
  static List<UpgradeEffect> _effects(List upgrades) => [
    for (final effect in upgrades)
      UpgradeEffect.values.asNameMap()[effect] ?? (throw FormatException('Unknown upgrade $effect.')),
  ];

  /// The element a response gives a hero, by name; null for none.
  static ElementKind? _element(Object? element) => switch (element) {
    final String element => ElementKind.values.asNameMap()[element],
    _ => null,
  };

  /// A shared hero, with its owner's upgrades; null for none.
  Future<SharedHero?> _sharedHero(ServerSession server, Object? json) async => switch (json) {
    null => null,
    {'owner_position': int owner, 'character': final character, 'upgrades': List upgrades} && final Map json =>
      SharedHero(
        owner: _seat(server, owner),
        hero: OwnedCard(await _card(server, character))
          ..unlocked.addAll(_effects(upgrades))
          ..element = _element(json['element']),
        owned: json['owned'] == true,
      ),
    _ => throw const FormatException('Unexpected shared hero.'),
  };

  @override
  Future<CampaignFightResult> campaignFight(CampaignWorld world, CampaignStage stage, List<OwnedCard> fighters) async {
    final server = this.server;
    final json = await _post('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/fights', {
      'fighter_ids': [for (final o in fighters) o.card.id],
    });
    return switch (json) {
      {
        'world': final worldJson,
        'fight': final fightJson,
        'cleared': bool cleared,
        'pulls': int pulls,
        'medals': List medals,
        'tickets': int tickets,
        'stars': int stars,
      } =>
        await () async {
          final after = await _campaignWorld(server, worldJson);
          // The clear's pull and medal stars, given out with it.
          _tickets = tickets;
          _stars = stars;
          notifyListeners();
          final foes = {
            for (final s in after.stages)
              for (final f in s.fights)
                for (final foe in f.foes) foe.card.id: foe,
          };
          return CampaignFightResult(
            world: after,
            fight: await _campaignFight(server, fightJson, foes, after.stages[stage.number - 1]),
            cleared: cleared,
            pulls: pulls,
            medals: {for (final m in medals) _byWireName(CampaignMedal.values, m)},
          );
        }(),
      _ => throw const FormatException('Unexpected campaign fight.'),
    };
  }

  @override
  Future<CampaignWorld> campaignRetry(CampaignWorld world, CampaignStage stage) async {
    final server = this.server;
    return _campaignWorld(
      server,
      await _post('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/retry'),
    );
  }

  /// The value of [values] whose name is [wire] in snake case: "giant_slayer"
  /// for `giantSlayer`.
  static T _byWireName<T extends Enum>(List<T> values, Object? wire) {
    String snake(String name) => name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');
    return values.firstWhere((v) => snake(v.name) == wire, orElse: () => throw FormatException('Unknown $wire.'));
  }

  Future<CampaignWorld> _campaignWorld(ServerSession server, Object? json) async {
    if (json case {
      'week': int week,
      'name': String name,
      'challengers': List challengers,
      'win_rates': List rates,
      'stages': List stages,
    }) {
      final foes = <String, CampaignFoe>{};
      for (final entry in challengers) {
        if (entry case {'ranked': final ranked, 'arena_stars': int arenaStars}) {
          final rankedChallenger = await _rankedChallenger(server, ranked);
          foes[rankedChallenger.card.id] = CampaignFoe(
            entry: rankedChallenger,
            rating: (entry['rating'] as num?)?.toDouble(),
            arenaStars: arenaStars,
          );
        } else {
          throw const FormatException('Unexpected campaign challenger.');
        }
      }
      CampaignFoe foe(Object? id) => foes[id] ?? (throw FormatException('Unknown challenger $id.'));
      final parsed = <CampaignStage>[];
      final progress = <int, StageProgress>{};
      for (final stage in stages) {
        if (stage case {
          'number': int number,
          'theme': String theme,
          'name': String stageName,
          'fights': List fights,
          'gallery': List gallery,
          'ability': final ability,
          'twist': final twist,
          'hero_par': int heroPar,
          'cleared': bool cleared,
          'medals': List medals,
          'attempt': List attempt,
        }) {
          final campaignStage = CampaignStage(
            number: number,
            theme: DailyTheme.values.byName(theme),
            name: stageName,
            fights: [
              for (final fight in fights) CampaignFight([for (final id in fight as List) foe(id)]),
            ],
            gallery: [for (final id in gallery) foe(id).entry],
            twist: _byWireName(CampaignTwist.values, twist),
            heroPar: heroPar,
            ability: _byWireName(CampaignAbility.values, ability),
          );
          parsed.add(campaignStage);
          progress[number] = StageProgress(
            cleared: cleared,
            medals: {for (final m in medals) _byWireName(CampaignMedal.values, m)},
            attempt: [for (final fight in attempt) await _campaignFight(server, fight, foes, campaignStage)],
            support: await _sharedHero(server, stage['support']),
          );
        } else {
          throw const FormatException('Unexpected campaign stage.');
        }
      }
      return CampaignWorld(
        id: 'world-$week',
        week: week,
        number: weekOf(week),
        name: name,
        presenter: switch (json['presenter']) {
          null => null,
          final presenter => await _card(server, presenter),
        },
        stages: parsed,
        winRates: WeekWinRates(
          fromDay: week + 1,
          toDay: week + 7,
          rates: [
            for (final rate in rates)
              if (rate case {
                'player_position': int player,
                'against_position': int against,
                'matchups': int matchups,
                'wins': int wins,
                'voters': int voters,
              })
                WinRate(
                  player: _seat(server, player),
                  against: _seat(server, against),
                  matchups: matchups,
                  wins: wins,
                  voters: voters,
                ),
          ],
        ),
        progress: progress,
      );
    }
    throw const FormatException('Unexpected campaign world.');
  }

  /// A fight of [stage], its challengers among [foes].
  Future<FightSetup> _campaignFight(
    ServerSession server,
    Object? json,
    Map<String, CampaignFoe> foes,
    CampaignStage stage,
  ) async {
    if (json case {
      'challenger_ids': List ids,
      'fighters': List fighters,
      'challenger_extra_stars': int challengerExtraStars,
      'boss_ability_stars': int bossAbilityStars,
    }) {
      final challengers = [for (final id in ids) foes[id] ?? (throw FormatException('Unknown challenger $id.'))];
      final lead = challengers.first;
      return FightSetup(
        id: 'campaign-${stage.number}-${ids.join('-')}-${fighters.length}',
        owner: you,
        challenger: lead.card,
        fighters: [
          for (final fighter in fighters)
            if (fighter case {
              'character': final character,
              'upgrades': List upgrades,
              'extra_stars': int extraStars,
              'ability_stars': int abilityStars,
            })
              FighterEntry(
                card: await _card(server, character),
                effects: _effects(upgrades),
                element: _element(fighter['element']),
                extraStars: extraStars,
                abilityStars: abilityStars,
              )
            else
              throw const FormatException('Unexpected campaign fighter.'),
        ],
        day: day,
        boostStars: lead.entry.boostStars,
        challengerExtraStars: challengerExtraStars,
        arenaStars: lead.arenaStars,
        companions: [for (final c in challengers.skip(1)) c.card],
        companionStarList: [for (final c in challengers.skip(1)) c.starParts],
        campaign: true,
        bossAbilityStars: bossAbilityStars,
      );
    }
    throw const FormatException('Unexpected campaign fight.');
  }

  /// A challenger of a week's ranking, with its details.
  Future<RankedChallenger> _rankedChallenger(ServerSession server, Object? entry) async => switch (entry) {
    {'character': final character, 'stars': int stars, 'fights': int fights, 'wins': int wins} && final Map entry =>
      RankedChallenger(
        card: await _card(server, character),
        stars: stars,
        fights: fights,
        wins: wins,
        place: entry['place'] as int? ?? 1,
        artistBoostStars: entry['artist_boost_stars'] as int? ?? 0,
        heroRarity: switch (entry['hero_rarity']) {
          final String rarity => Rarity.values.byName(rarity),
          _ => null,
        },
        promptAuthor: switch (entry['prompt_author_position']) {
          final int position => _seat(server, position),
          _ => null,
        },
        defaultPrompt: entry['default_prompt'] == true,
        boosts: [
          for (final boost in entry['boosts'] as List? ?? const [])
            if (boost case {'booster_position': int booster, 'stars': int stars, 'by_chance': bool byChance})
              ChallengerBoost(booster: _seat(server, booster), stars: stars, byChance: byChance),
        ],
        foughtBy: [
          for (final fight in entry['fought_by'] as List? ?? const [])
            if (fight case {'player_position': int player, 'challenger_won': bool won})
              ChallengerFight(player: _seat(server, player), challengerWon: won),
        ],
      ),
    _ => throw const FormatException('Unexpected ranked challenger.'),
  };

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
    return switch (json) {
      null => null,
      {'day': int day, 'challengers': List challengers} => WeekRanking(
        day: day,
        challengers: [for (final entry in challengers) await _rankedChallenger(server, entry)],
      ),
      _ => throw const FormatException('Unexpected ranking.'),
    };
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
    return switch (json) {
      null => null,
      {'from_day': int fromDay, 'to_day': int toDay, 'trophy_stars': int trophyStars, 'stats': List stats} =>
        PlayerStats(
          period: period,
          fromDay: fromDay,
          toDay: toDay,
          trophyStars: trophyStars,
          stats: [
            for (final stat in stats)
              if (stat case {'key': String key, 'players': List players})
                if (PlayerStatKind.byKey(key) case final kind?)
                  PlayerStat(
                    kind: kind,
                    secret: stat['secret'] == true,
                    players: [
                      for (final placed in players)
                        if (placed case {'player_position': int position, 'trophies': int trophies})
                          PlacedPlayer(
                            player: _seat(server, position),
                            value: placed['value'] as int?,
                            place: placed['place'] as int?,
                            trophies: trophies,
                          )
                        else
                          throw const FormatException('Unexpected placed player.'),
                    ],
                  )
                else
                  // A stat this version doesn't know yet.
                  ...[]
              else
                throw const FormatException('Unexpected player stat.'),
          ],
          portrayed: [
            for (final entry in json['portrayed'] as List? ?? const [])
              if (entry case {'player_position': int position, 'challengers': int challengers})
                (_seat(server, position), challengers)
              else
                throw const FormatException('Unexpected portrayed player.'),
          ],
          boostBalance: _parseBoostBalance(json['boost_balance']),
          boostNextWeek: json['boost_next_week'] == true,
        ),
      _ => throw const FormatException('Unexpected player stats.'),
    };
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
    return switch (json) {
      null => null,
      {'from_day': int fromDay, 'to_day': int toDay, 'fights': List fights, 'hurries': List hurries} =>
        PlayerWeekDetails(
          player: player,
          fromDay: fromDay,
          toDay: toDay,
          fights: [for (final fight in fights) await _parseFight(server, fight)],
          hurries: [
            for (final hurry in hurries)
              if (hurry case {'day': int day, 'date': String date, 'sender_position': int sender})
                ReceivedHurry(day: day, date: DateTime.parse('${date}T00:00:00Z'), sender: _seat(server, sender))
              else
                throw const FormatException('Unexpected received hurry.'),
          ],
        ),
      _ => throw const FormatException('Unexpected player week.'),
    };
  }

  @override
  Future<Map<Rarity, Progress>> playerProgress(Player player) async {
    final json = await _get('/servers/${server.code}/seats/${_seatPosition(player)}/progress');
    final result = {for (final rarity in Rarity.values) rarity: Progress.empty};
    if (json case {'rarities': List rarities}) {
      for (final entry in rarities) {
        if (entry case {
          'rarity': String rarity,
          'in_pool': int inPool,
          'collected': int collected,
          'owned': int owned,
          'maxed': int maxed,
          'unlocked_steps': int unlockedSteps,
          'steps': int steps,
          'duplicates_to_max': int duplicatesToMax,
          'spare_duplicates': int spareDuplicates,
        } when Rarity.values.asNameMap().containsKey(rarity)) {
          result[Rarity.values.byName(rarity)] = Progress(
            inPool: inPool,
            collected: collected,
            owned: owned,
            maxed: maxed,
            unlockedSteps: unlockedSteps,
            steps: steps,
            duplicatesToMax: duplicatesToMax,
            spareDuplicates: spareDuplicates,
          );
        }
      }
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
    return switch (json) {
      {'from_day': int fromDay, 'to_day': int toDay, 'win_rates': List rates} => WeekWinRates(
        fromDay: fromDay,
        toDay: toDay,
        rates: [
          for (final rate in rates)
            if (rate case {
              'player_position': int player,
              'against_position': int against,
              'matchups': int matchups,
              'wins': int wins,
              'voters': int voters,
            })
              WinRate(
                player: _seat(server, player),
                against: _seat(server, against),
                matchups: matchups,
                wins: wins,
                voters: voters,
              )
            else
              throw const FormatException('Unexpected win rate.'),
        ],
      ),
      _ => throw const FormatException('Unexpected win rates.'),
    };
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
    return switch (json) {
      List days => [
        for (final day in days)
          if (day case {'day': int number, 'date': String date})
            FightDay(day: number, date: DateTime.parse('${date}T00:00:00Z'))
          else
            throw const FormatException('Unexpected fight day.'),
      ],
      _ => throw const FormatException('Unexpected fight days.'),
    };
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
    return switch (json) {
      List fights => [for (final fight in fights) await _parseFight(server, fight)],
      _ => throw const FormatException('Unexpected fights.'),
    };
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
    if (json case {'outcomes': List outcomes, 'gacha': final gacha}) {
      final byId = {for (final card in _pool) card.id: card};
      final results = [
        for (final outcome in outcomes)
          if (outcome case {
            'character': {'id': String id},
            'is_new': bool isNew,
            'copies': int copies,
          } when byId.containsKey(id))
            PullOutcome(card: byId[id]!, isNew: isNew, copies: copies)
          else
            throw const FormatException('Unexpected pull outcome.'),
      ];
      for (final result in results) {
        final owned = _collection.where((o) => o.card.id == result.card.id).firstOrNull;
        if (owned == null) {
          _collection = [..._collection, OwnedCard(result.card)..copies = result.copies];
        } else {
          owned.copies = result.copies;
        }
      }
      _setGacha(gacha);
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
    throw const FormatException('Unexpected pulls response.');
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
