import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../game/game_session.dart';
import '../game/rules/achievements.dart';
import '../game/rules/campaign.dart';
import '../game/rules/content.dart';
import '../game/rules/daily_loop.dart';
import '../game/rules/gacha.dart';
import '../game/rules/models.dart';
import '../game/rules/moderation.dart';
import '../game/rules/progress.dart';
import '../game/rules/season_recap.dart';
import '../game/rules/setup_plan.dart';
import '../game/rules/themes.dart';
import '../game/rules/trading_post.dart';
import '../game/rules/upgrades.dart';
import '../game/sketch_json.dart';
import '../platform/local_cache.dart';
import '../platform/sketch_store.dart';
import 'api/api.dart' as api;
import 'api_client.dart';
import 'auth_client.dart';

part 'api_game_session/servers.dart';
part 'api_game_session/today.dart';
part 'api_game_session/pool.dart';
part 'api_game_session/arena.dart';
part 'api_game_session/campaign.dart';
part 'api_game_session/trading_post.dart';
part 'api_game_session/seasons.dart';
part 'api_game_session/progress.dart';
part 'api_game_session/editing.dart';
part 'api_game_session/moderation.dart';

/// [GameSession] backed by the API and Auth0.
///
/// One mixin per feature, each in its own file in `api_game_session/`, on
/// [_ApiSessionBase]: the state, the requests, sign-in and loading
/// characters and their drawings.
class ApiGameSession extends _ApiSessionBase
    with
        _Servers,
        _Today,
        _Pool,
        _Arena,
        _Campaign,
        _TradingPost,
        _Seasons,
        _Progress,
        _Editing,
        _Moderating {
  ApiGameSession({
    required super.api,
    super.signInProblem,
    super.retryDelay,
    super.sketchStore,
    super.localCache,
  });
}

/// What the parts of [ApiGameSession] share.
abstract class _ApiSessionBase extends GameSession {
  _ApiSessionBase({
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

  /// Sketches by character id. A character never changes, so refreshing
  /// only downloads new ones.
  final Map<String, Sketch> _sketches = {};

  String? _serverNotice;

  String? _loadProblem;

  bool _updateNeeded = false;

  Set<String> _tutorialsSeen = {};

  bool _canEditContent = false;

  bool _canManageServers = false;

  /// The drawings being loaded, by character id, so a character that shows
  /// up twice, or in two answers at once, loads once.
  final Map<String, Future<Sketch>> _sketchLoads = {};

  /// The drawings waiting to be downloaded together, by character id, and
  /// the timer that sends them ([_downloadSketch]).
  final Map<String, Completer<Object?>> _sketchBatch = {};
  Timer? _sketchBatchTimer;

  /// Reporting and blocking on the server you're on: of moderation.dart, with
  /// the removed drawings whose placeholders are loaded.
  Moderation _moderation = const Moderation();
  final Set<String> _removedDrawings = {};

  // Servers and setup: the state of servers.dart.

  List<DrawingAssignment> _assignments = const [];

  /// Your setup drawings by assignment id.
  Map<String, CharacterCard> _setupDrawings = {};

  List<ServerSummary> _myServers = const [];

  String? _returnServerCode;

  // Today: the state of today.dart.

  /// The server's code and your Addict streak there.
  (String, AddictStreak)? _addictStreak;

  int _day = 0;

  bool _promptsToday = true;

  DateTime? _dayEndsAt;

  bool _sessionOver = false;

  DailyTheme _dayTheme = DailyTheme.forest;

  DailyTheme _promptTheme = DailyTheme.forest;

  String? _promptHint;

  Set<Player> _leastPicked = {};

  ChallengerPrompt? _yourPrompt;

  ChallengerPrompt? _promptToDraw;

  CharacterCard? _yourChallenger;

  int _challengerRetries = 0;

  int? _challengerRetryStars;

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

  /// The last today loaded, to tell whether a poll brought anything new.
  String? _todayJson;

  // The pool and the gacha: the state of pool.dart.

  List<CharacterCard> _pool = const [];

  List<OwnedCard> _collection = const [];

  int _tickets = 0;

  int _stars = 0;

  GachaStatus _gachaStatus = GachaMachine().status;

  Set<String> _rateUp = const {};

  Set<String> _arenaRateUp = const {};

  String? _standardRateUp;

  String? _standardRateUpPulled;

  bool _canChooseStandardRateUp = false;

  List<Gift> _gifts = const [];

  /// [collection] as sorted from [_sortedFrom].
  List<OwnedCard> _sortedCollection = const [];

  List<OwnedCard>? _sortedFrom;

  // The Arena and the week ranking: the state of arena.dart.

  List<WeeklyHero> _weeklyHeroes = const [];

  ArenaStatus? _arena;

  TradingPostStatus? _tradingPost;

  List<ArenaWinner> _arenaWinners = const [];

  List<int> _unseenRecaps = const [];

  // The campaign: the state of campaign.dart.

  CampaignSharing _campaignSharing = CampaignSharing.none;

  // Progress and achievements: the state of progress.dart.

  List<Achievement> _achievements = const [];

  List<ChallengerRecord> _challengers = const [];

  // What one part asks of another.

  /// servers.dart
  Future<void> _loadServer();
  Future<void> _refreshMyServersQuietly();
  Future<void> _enterServer(Object? json);

  /// moderation.dart
  Future<void> _loadModerationQuietly();

  /// today.dart
  Future<void> _setToday(ServerSession server, Object? json);
  Future<FightSetup> _parseFight(ServerSession server, api.FightResponse fight);
  Future<void> _abandonOneMore(ServerSession server);
  Future<void> _declineOneMore(ServerSession server);

  /// pool.dart
  Future<void> _loadPool(ServerSession server);
  void _setGacha(Object? json);

  /// trading_post.dart: the Trading Post's status for the hub, only for
  /// accounts that manage servers while it's tried out.
  Future<void> _loadTradingPostStatus(ServerSession server);

  /// arena.dart
  Future<RankedChallenger> _rankedChallenger(ServerSession server, api.RankedChallenger entry);

  /// progress.dart
  void _setAchievements(ServerSession server, Object? json);
  Future<void> _reloadAchievements(ServerSession server);
  Future<void> _setChallengers(ServerSession server, Object? json);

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

  /// [_post] for a request that changes nothing, tried again like
  /// [_getRetrying].
  Future<Object?> _postRetrying(String path, Object body) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _post(path, body);
      } catch (error) {
        if (attempt >= _retries || !_isTransient(error)) rethrow;
        await Future<void>.delayed(retryDelay * (1 << attempt));
      }
    }
  }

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
      if (error.updateNeeded && !_updateNeeded) {
        _updateNeeded = true;
        notifyListeners();
      }
      // Someone cancelled the server while you were in it.
      if (error.statusCode == 410 && _server != null) {
        await _enterServer(await _get('/servers/${_server!.code}'));
      }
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
    if (_setAccount(me)) return await _loadServer();
    _setPhase(GamePhase.terms);
  }

  /// Whether they accepted the current terms of use.
  bool _setAccount(Object? json) {
    final me = _read('player', json, api.MeResponse.fromJson, api.MeResponse.requiredKeys);
    _account = Player(id: 'player-${me.id}', name: me.firstName, isYou: true);
    _canEditContent = me.canEditContent;
    _canManageServers = me.canManageServers;
    _tutorialsSeen = {...me.tutorialsSeen};
    return me.termsAccepted;
  }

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

  @override
  bool get canEditContent => _canEditContent;

  @override
  bool get canManageServers => _canManageServers;

  /// A character from the pool, or loaded if it isn't there (yet).
  Future<CharacterCard> _card(ServerSession server, api.CharacterResponse character) async =>
      _pool.where((c) => c.id == character.id).firstOrNull ??
      await _loadCharacter(server, character);

  /// Today's step 1 and 2 from the API; [known] is the challenger you just drew.
  /// The pulls and stars an action answers with, or, from a backend older
  /// than that, asked for.
  Future<Object?> _gachaOf(Object? json) async => switch (json) {
    {'gacha': final Map<String, Object?> gacha} => gacha,
    _ => _get('/servers/${server.code}/gacha'),
  };

  /// The drawing of character [id]: from an earlier visit, or else
  /// downloaded with [download] and kept for the next one. A character's
  /// drawing never changes.
  Future<Sketch> _sketch(String id, Future<Object?> Function() download) async {
    try {
      if (await _sketchStore.read(id) case final String json) {
        return SketchJson.decode(jsonDecode(json));
      }
    } catch (_) {
      // A broken or unreadable copy: download it again.
    }
    final json = await download();
    final sketch = SketchJson.decode(json);
    unawaited(_keep(id, json));
    return sketch;
  }

  /// The drawing of character [id], loaded once however many ask for it.
  Future<Sketch> _characterSketch(String id) {
    if (_sketches[id] case final sketch?) return Future.value(sketch);
    return _sketchLoads[id] ??= _sketch(id, () => _downloadSketch(id))
        .then((sketch) => _sketches[id] = sketch)
        .whenComplete(() {
          // A block: returning the removed future would wait on itself.
          _sketchLoads.remove(id);
        });
  }

  /// Downloads the drawing of character [id] together with the others asked
  /// for at about the same time: one request for up to
  /// [_sketchesPerRequest] of them instead of one each, which the browser
  /// would queue (at most six at a time to one host over HTTP/1.1, each with
  /// its own CORS preflight) ahead of the game's other calls.
  Future<Object?> _downloadSketch(String id) {
    final waiting = _sketchBatch[id] ??= Completer<Object?>();
    _sketchBatchTimer ??= Timer(_sketchBatchWindow, _downloadSketchBatch);
    return waiting.future;
  }

  void _downloadSketchBatch() {
    _sketchBatchTimer = null;
    final batch = Map.of(_sketchBatch);
    _sketchBatch.clear();
    final ids = batch.keys.toList();
    for (var start = 0; start < ids.length; start += _sketchesPerRequest) {
      final chunk = ids.sublist(start, min(start + _sketchesPerRequest, ids.length));
      unawaited(_downloadSketches({for (final id in chunk) id: batch[id]!}));
    }
  }

  Future<void> _downloadSketches(Map<String, Completer<Object?>> waiting) async {
    final Object? json;
    try {
      json = await _postRetrying(
        '/characters/sketches',
        api.SketchesRequest(ids: waiting.keys.toList()).toJson(),
      );
    } catch (error, stack) {
      if (error case ApiException(statusCode: 404 || 405)) {
        // A backend older than that: one drawing at a time.
        for (final MapEntry(key: id, value: completer) in waiting.entries) {
          completer.complete(_getRetrying('/characters/$id/sketch'));
        }
      } else {
        for (final completer in waiting.values) {
          completer.completeError(error, stack);
        }
      }
      return;
    }
    final found = json is Map ? json : const {};
    for (final MapEntry(key: id, value: completer) in waiting.entries) {
      // Left out: asked for alone, its answer says why (not yours, or gone).
      completer.complete(
        found.containsKey(id) ? found[id] : _getRetrying('/characters/$id/sketch'),
      );
    }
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
  Future<CharacterCard> _loadCharacter(
    ServerSession server,
    api.CharacterResponse character, {
    Sketch? known,
  }) async {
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
      prompt:
          SetupPrompt.values.asNameMap()[character.prompt]?.label ??
          'Challenger: ${theme?.label ?? ''}',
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

  @override
  GamePhase get phase => _phase;

  @override
  bool get isMockup => false;

  @override
  String? get signInProblem => _signInProblem;

  @override
  String? get loadProblem => _loadProblem;

  @override
  bool get updateNeeded => _updateNeeded;

  @override
  String get suggestedFirstName => _suggestedFirstName;

  @override
  Player get you =>
      _server?.players.where((p) => p.isYou).firstOrNull ??
      _account ??
      (throw StateError('Not signed up yet.'));

  @override
  ServerSession get server => _server ?? (throw StateError('Not in a server yet.'));

  @override
  Duration get refreshInterval => const Duration(seconds: 5);

  @override
  Future<void> signIn() async {
    if (_api == null) throw StateError(_signInProblem!);
    if (!await _auth.signIn()) return;
    _signInProblem = null;
    await retryLoading();
  }

  @override
  Future<void> signOut() async {
    if (_api == null) throw StateError(_signInProblem!);
    // The next player on this device shouldn't find your drawings. Before
    // Auth0, which may leave the page.
    _sketches.clear();
    _sketchLoads.clear();
    _removedDrawings.clear();
    _moderation = const Moderation();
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
  Future<void> deleteAccount() async {
    await _delete('/me');
    await signOut();
  }

  @override
  Future<void> signUp(String firstName) async {
    _setAccount(await _put('/me', {'first_name': firstName.trim(), 'accept_terms': true}));
    await _loadServer();
  }

  @override
  Future<void> acceptTerms() => signUp(accountName);

  @override
  String get accountName => (_account ?? (throw StateError('Not signed up yet.'))).name;

  @override
  Future<void> rename(String firstName) async {
    _setAccount(await _put('/me', {'first_name': firstName.trim()}));
    notifyListeners();
  }

  /// The answer to GET [path], kept on the device under [key] while
  /// [stillCurrent] holds for it and the [day] it was asked on, unless
  /// [refresh], and turned into what the game needs by [read]. Nothing is
  /// kept for a null answer. A kept copy [read] can't make sense of, say
  /// one kept before the API changed, is asked again.
  Future<T> _kept<T>(
    String key,
    String path, {
    required bool refresh,
    required bool Function(Object? json, int askedOn) stillCurrent,
    required FutureOr<T> Function(Object? json) read,
  }) async {
    if (!refresh) {
      Object? cached;
      var found = false;
      try {
        if (_localCache.read(key) case final String kept) {
          if (jsonDecode(kept) case {
            'asked_on': int askedOn,
            'json': final json,
          } when stillCurrent(json, askedOn)) {
            (cached, found) = (json, true);
          }
        }
      } catch (_) {
        // A broken copy: ask again.
      }
      if (found) {
        try {
          final value = await read(cached);
          _prefetchSketches(cached);
          return value;
        } on FormatException {
          // Kept in a shape this version no longer reads: ask again.
          _localCache.remove(key);
        }
      }
    }
    final askedOn = day;
    final json = await _get(path);
    if (json != null) _localCache.write(key, jsonEncode({'asked_on': askedOn, 'json': json}));
    return read(json);
  }

  /// Whether a kept answer about a week, [json], still holds: until the
  /// next week is over, a week after the day under its [key] (the last day
  /// it counts, or the last day of its votes).
  bool _untilNextWeekIsOver(Object? json, [String key = 'to_day']) =>
      json is Map && json[key] is int && day <= (json[key] as int) + 7;

  /// [_kept], or with [reveal] the answer to GET [path] with `reveal=true`,
  /// what the week ranking keeps secret, for server admins: always asked
  /// anew, and never kept, so it doesn't show without [reveal].
  Future<T> _ranking<T>(
    String key,
    String path, {
    required bool refresh,
    required bool reveal,
    required bool Function(Object? json, int askedOn) stillCurrent,
    required FutureOr<T> Function(Object? json) read,
  }) async => reveal
      ? read(await _get('$path${path.contains('?') ? '&' : '?'}reveal=true'))
      : _kept(key, path, refresh: refresh, stillCurrent: stillCurrent, read: read);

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
}

const _retries = 2;

/// The most drawings one request downloads: the API's limit.
const _sketchesPerRequest = 100;

/// How long a drawing waits for others to download with: the drawings of an
/// answer come from the device's storage first, one by one.
const _sketchBatchWindow = Duration(milliseconds: 20);

/// A failure that may well pass on a second try: no response at all (the
/// browser's "Failed to fetch"), a timeout, or the API being overloaded.
bool _isTransient(Object error) => switch (error) {
  SignInRejected() => false,
  ApiException(:final statusCode) => statusCode >= 500 || statusCode == 429,
  http.ClientException() || TimeoutException() => true,
  _ => false,
};

/// [json] read as the API's model [T], with its generated `fromJson` and
/// `requiredKeys`. Throws a [FormatException] that names what's wrong, e.g.
/// after the API changed.
T _read<T>(
  String what,
  Object? json,
  T? Function(dynamic json) fromJson,
  Set<String> requiredKeys,
) {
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
List<T> _readList<T>(
  String what,
  Object? json,
  T? Function(dynamic json) fromJson,
  Set<String> requiredKeys,
) => switch (json) {
  final List items => [for (final item in items) _read(what, item, fromJson, requiredKeys)],
  _ => throw FormatException('Unexpected $what: not a list.'),
};

/// A calendar day from the API, `2026-10-09`, at its start in UTC.
DateTime _date(String day) => DateTime.parse('${day}T00:00:00Z');

DailyTheme _theme(String name) =>
    DailyTheme.values.asNameMap()[name] ?? (throw FormatException('Unknown theme $name.'));

List<api.CharacterResponse> _characters(Object? json) => _readList(
  'character',
  json,
  api.CharacterResponse.fromJson,
  api.CharacterResponse.requiredKeys,
);

/// The list an action answers with: alone from an older backend, or
/// with your pulls and stars, `{items, gacha}`.
Object? _items(Object? json) => switch (json) {
  {'items': final items} => items,
  _ => json,
};

Player _seat(ServerSession server, int position) => server.players.firstWhere(
  (p) => p.id == _seatId(position),
  orElse: () => throw FormatException('Unknown seat $position.'),
);
