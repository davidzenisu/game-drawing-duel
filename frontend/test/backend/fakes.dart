import 'dart:convert';
import 'dart:math';

import 'package:frontend/backend/api/api.dart' as api;
import 'package:frontend/backend/auth_client.dart';
import 'package:frontend/platform/local_cache.dart';
import 'package:frontend/platform/sketch_store.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/setup_plan.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A fight in the fake backend: owner seat, day, challenger, fighters and
/// the challenger's boost stars when it was decided.
typedef FakeFight = ({
  String id,
  int owner,
  int day,
  api.CharacterResponse challenger,
  List<api.CharacterResponse> fighters,
  int boostStars,
});

class FakeAuthClient implements AuthClient {
  FakeAuthClient({this.profile, this.token = 'test-token', this.restoreError, this.tokenError});

  AuthProfile? profile;

  /// Who signs in with [signIn] without leaving the app, as on Android;
  /// `null` if it's cancelled, or leaves the app, as on the web.
  AuthProfile? signInProfile;
  final String token;
  final Object? restoreError;
  Object? tokenError;
  int signIns = 0;
  int signOuts = 0;

  @override
  Future<AuthProfile?> restore() async {
    if (restoreError != null) throw restoreError!;
    return profile;
  }

  @override
  Future<bool> signIn() async {
    signIns++;
    if (signInProfile == null) return false;
    profile = signInProfile;
    return true;
  }

  @override
  Future<void> signOut() async => signOuts++;

  @override
  Future<String> accessToken() async {
    if (tokenError != null) throw tokenError!;
    return token;
  }
}

/// An in-memory stand-in for the API. Callers are told apart by their token.
/// A [LocalCache] in memory, like the browser's local storage across visits.
class FakeLocalCache implements LocalCache {
  final Map<String, String> entries = {};

  @override
  String? read(String key) => entries[key];

  @override
  void write(String key, String value) => entries[key] = value;

  @override
  void remove(String key) => entries.remove(key);

  @override
  void clear() => entries.clear();
}

/// A [SketchStore] in memory, like the browser's IndexedDB across visits.
class FakeSketchStore implements SketchStore {
  final Map<String, String> sketches = {};

  /// Fails every call, like a browser without IndexedDB.
  bool broken = false;

  @override
  Future<String?> read(String id) async => broken ? throw StateError('No IndexedDB') : sketches[id];

  @override
  Future<void> write(String id, String json) async {
    if (broken) throw StateError('No IndexedDB');
    sketches[id] = json;
  }

  @override
  Future<void> clear() async {
    if (broken) throw StateError('No IndexedDB');
    sketches.clear();
  }
}

class FakeBackend {
  /// Players by token: `{'id': 'player-uuid-7', 'first_name': 'Pat'}`.
  final Map<String, Map<String, Object?>> players = {};

  /// Servers by code; every seat has a `name` and the `player` id or null.
  final Map<String, ({String admin, bool isTest, List<Map<String, Object?>> seats})> servers = {};

  /// The codes of the speed mode servers. Their setup ends and today ends at
  /// [speedEndsAt]; prompts are written on the first three days only.
  final Set<String> speedServers = {};

  /// The servers that wait on a player, by code and player id, as
  /// `GET /servers/mine` says.
  final Set<(String, String)> waitingOn = {};
  static const speedEndsAt = '2026-10-09T10:05:00Z';

  /// Codes of the servers whose setup started.
  final Set<String> started = {};

  /// Seat positions that finished their setup, by server code.
  final Map<String, Set<int>> finished = {};

  /// Codes of the servers that launched.
  final Set<String> launched = {};

  /// Who cancelled a server, by its code.
  final Map<String, String> cancelled = {};

  /// Server codes and player ids of the players who saw the cancellation.
  final Set<(String, String)> dismissed = {};

  /// Pulled character ids by server code and player id; everyone gets
  /// [launchBonus] pulls at the launch.
  final Map<(String, String), List<String>> pulls = {};

  /// The starter legend each player chose to rate up on the standard
  /// banner, by server and player: once, until they pull it.
  final Map<(String, String), String> standardRateUps = {};
  static const launchBonus = 10;

  /// The banner of every pull request, in order.
  final List<String> bannersPulled = [];

  /// The current day by server code, from the launch on.
  final Map<String, int> days = {};

  /// Whether the day changed only minutes ago.
  bool justPastMidnight = false;

  /// Written prompts by server code, author's seat and day.
  final Map<(String, int, int), ({String title, int subject})> prompts = {};

  /// The players picked least this week by server code (roster positions),
  /// whom a prompt earns [StarRewards.leastPicked] more for.
  final Map<String, List<int>> leastPicked = {};

  /// The written prompts that earned [StarRewards.leastPicked].
  final Set<(String, int, int)> leastPickedPrompts = {};

  /// Fights by server code: owner seat, day, challenger and fighters.
  final Map<String, List<FakeFight>> fights = {};

  /// The ids of the [fights] their owner gave up: no fighters, and the
  /// challenger wins.
  final Set<String> surrendered = {};

  /// A fight given up against 16 stars or more: it earns the win's pull.
  bool _unwinnable(FakeFight f) => surrendered.contains(f.id) && 3 + f.boostStars >= 16;

  /// Boost stars by server code, day and booster seat, by challenger id.
  final Map<(String, int, int), Map<String, int>> boosts = {};

  /// The boost stars [challengerId] got on any server, for tests.
  int boostsOn(Object? challengerId) =>
      [for (final value in boosts.values) value[challengerId] ?? 0].fold(0, (a, b) => a + b);

  int _boostStars(String code, Object? challengerId) => [
    for (final MapEntry(:key, :value) in boosts.entries)
      if (key.$1 == code) value[challengerId] ?? 0,
  ].fold(0, (a, b) => a + b);

  /// Whether the fighters beat the boosted challenger: more stars win, ties go
  /// to the challenger.
  api.OutcomeResponse _outcome(FakeFight fight) {
    const stars = {'basic': 1, 'adventurer': 2, 'hero': 3, 'legend': 4};
    final fighterStars = fight.fighters.fold(0, (sum, c) => sum + stars[c.rarity]!);
    final challengerStars = 3 + fight.boostStars;
    final extra = extraStars[fight.id];
    final fighterExtraStars = extra?.fighters.fold(0, (a, b) => a + b) ?? 0;
    final challengerExtraStars = extra?.challenger ?? 0;
    return api.OutcomeResponse(
      fighterStars: fighterStars,
      boostStars: fight.boostStars,
      challengerStars: challengerStars,
      fighterExtraStars: fighterExtraStars,
      challengerExtraStars: challengerExtraStars,
      fightersWin:
          !surrendered.contains(fight.id) &&
          fighterStars + fighterExtraStars > challengerStars + challengerExtraStars,
      victoryStars: Stars.victory(
        surrendered.contains(fight.id) ? 0 : fighterStars + fighterExtraStars,
        challengerStars + challengerExtraStars,
      ),
    );
  }

  /// The win rate extra stars of fights, by fight id: the challenger's and
  /// each fighter's. Fights without any have none; tests set them up.
  final Map<String, ({int challenger, List<int> fighters})> extraStars = {};

  /// The campaign by server code, as `GET campaign` returns it, and what a
  /// campaign fight and a retry answer; tests set them up. Only accounts
  /// that manage servers reach them, like the API.
  final Map<String, api.CampaignResponse> campaign = {};
  final Map<String, api.CampaignFightResult> campaignFights = {};
  final Map<String, api.CampaignWorldResponse> campaignRetries = {};

  /// The Trading Post by server code: what `GET trading-post/status`,
  /// `GET trading-post` and opening a pack answer; tests set them up.
  final Map<String, api.TradingPostStatus> tradingPostStatus = {};
  final Map<String, api.TradingPostResponse> tradingPost = {};
  final Map<String, api.TradingPostResponse> tradingPostPacks = {};

  /// What sending an army answers, by server code; tests set it up.
  final Map<String, api.TradingPostResponse> tradingPostArmies = {};

  /// What every trades route answers (`GET trading-post/trades`, an offer,
  /// an answer), by server code; tests set it up. Every player reaches
  /// them, like the API.
  final Map<String, api.TradesResponse> trades = {};

  /// Which of your cards others need for a trade, by server code; tests set
  /// it up.
  final Map<String, api.TradeNeedsResponse> tradeNeeds = {};

  /// The card album by server code; tests set it up.
  final Map<String, api.AlbumResponse> albums = {};

  /// What sharing a hero and borrowing one for a stage answer, by server
  /// code; tests set them up.
  final Map<String, api.CampaignResponse> campaignShares = {};
  final Map<String, api.CampaignWorldResponse> campaignSupports = {};

  /// This week's win rates by server code, as `GET win-rates` returns them;
  /// tests set them up.
  final Map<String, api.WinRatesResponse> winRates = {};

  /// The latest finale's weekly heroes by server code, as `GET today`
  /// returns them, and the latest week's ranking, as `GET ranking` does;
  /// tests set them up.
  final Map<String, List<api.WeeklyHeroResponse>> weeklyHeroes = {};
  final Map<String, api.RankingResponse> rankings = {};

  /// The Arena by server code: today's status, as `GET today` and `GET
  /// arena` send it, the matchups to vote on in order, the latest Arena's
  /// winners and its ranking; tests set them up. Votes are recorded, each
  /// counting for today, and earn the pack's stars like the API.
  final Map<String, api.ArenaStatus> arenaStatus = {};
  final Map<String, List<List<api.CharacterResponse>>> arenaMatchups = {};
  final Map<String, List<api.ArenaHeroResponse>> arenaWinners = {};
  final Map<String, api.ArenaRankingResponse> arenaRankings = {};

  /// Your own rankings of the Arena by server code (`mine=true`): last
  /// week's, and this week's (`this_week=true`).
  final Map<String, api.ArenaRankingResponse> myArenaRankings = {};
  final Map<String, api.ArenaRankingResponse> myOpenArenaRankings = {};
  final List<Map<String, Object?>> arenaVotes = [];
  final Map<(String, String), int> arenaStars = {};

  /// The week's boost balance by server code, sent with the boost step;
  /// none (the base stars) unless a test sets one up.
  final Map<String, api.BoostBalanceResponse> boostBalances = {};

  /// The servers whose boost stars are next week's today, as on Sunday.
  final Set<String> boostNextWeek = {};

  /// The player stats by server code and period, as the API answers them.
  final Map<(String, String), api.PlayerStatsResponse> playerStats = {};

  /// Your Addict streak by server code, as `GET .../player-stats/streak`
  /// answers it.
  final Map<String, api.StreakResponse> addictStreaks = {};

  /// The hurries that hit a seat, by (server code, position): (day, sender
  /// position, message). Last week's breakdown sends them without their
  /// messages.
  final Map<(String, int), List<(int, int, String?)>> receivedHurries = {};

  /// Hurries by server code, the day they hit (the day after they were
  /// sent) and sender seat: the target seat.
  final Map<(String, int, int), int> hurries = {};

  /// Their messages, by the same keys.
  final Map<(String, int, int), String> hurryMessages = {};

  /// Seats that ended a day, by server code and day.
  final Map<(String, int), Set<int>> dayEnded = {};

  /// Unlocked upgrades by server code, player id and character id.
  final Map<(String, String, String), ({List<String> effects, String? element})> upgrades = {};

  /// Switched off effects by server code, player id and character id.
  final Map<(String, String, String), List<String>> hidden = {};

  /// Setup drawings by server code and assignment id: the character as the
  /// API returns it and the uploaded sketch.
  final Map<(String, String), ({api.CharacterResponse character, Object? sketch})> drawings = {};
  int _nextCharacter = 1;
  final List<http.Request> requests = [];

  /// The tutorials each player saw, by token.
  final Map<String, Set<String>> tutorialsSeen = {};

  /// Tokens with the content permission.
  final Set<String> contentEditors = {};

  /// Tokens with the permission to manage servers.
  final Set<String> serverManagers = {};

  /// Gifts sent, oldest first: to every seat of every server without a
  /// server code, else to the seats at positions (or all) of that server.
  final List<({String id, String message, int pulls, String? serverCode, List<int>? positions})>
  gifts = [];

  /// The stars of the gifts that give some, by gift id.
  final Map<String, int> giftStars = {};

  /// Accepted gifts by server code and seat: their ids.
  final Map<(String, int), Set<String>> acceptedGifts = {};

  /// The gifts waiting for the seat at [position] of [code].
  List<api.GiftResponse> _giftsFor(String code, int position) => [
    for (final g in gifts)
      if ((g.serverCode == null || g.serverCode == code) &&
          (g.positions == null || g.positions!.contains(position)) &&
          !(acceptedGifts[(code, position)]?.contains(g.id) ?? false))
        api.GiftResponse(
          id: g.id,
          message: g.message,
          pulls: g.pulls,
          stars: giftStars[g.id] ?? 0,
          sentAt: DateTime.utc(2026, 11, 9, 10),
        ),
  ];

  /// The feedback boards by server code: each suggestion with its author's
  /// seat and the seats that upvoted it.
  final Map<
    String,
    List<({String id, String kind, String title, String description, int author, Set<int> voters})>
  >
  suggestions = {};

  /// The suggestions' statuses by id: open unless set.
  final Map<String, String> suggestionStatuses = {};

  /// The suggestions' comments by suggestion id, oldest first, each with
  /// its author's seat, or a server admin's account and name if they have no
  /// seat (-1).
  final Map<
    String,
    List<({String id, int author, String? account, String name, bool byAdmin, String text})>
  >
  suggestionComments = {};

  bool _wrote(
    ({String id, int author, String? account, String name, bool byAdmin, String text}) c,
    int yours,
    String account,
  ) => c.author < 0 ? c.account == account : c.author == yours;

  api.SuggestionCommentResponse _commentJson(
    int yours,
    String account,
    bool admin,
    ({String id, int author, String? account, String name, bool byAdmin, String text}) c,
  ) => api.SuggestionCommentResponse(
    id: c.id,
    author: c.name,
    text: c.text,
    createdAt: DateTime.utc(2026, 11, 14, 10),
    yours: _wrote(c, yours, account),
    removable: _wrote(c, yours, account) || admin,
    byAdmin: c.byAdmin,
    reportable: c.author >= 0 && c.author != yours,
  );

  api.SuggestionResponse _suggestionJson(
    String code,
    int yours,
    bool admin,
    ({String id, String kind, String title, String description, int author, Set<int> voters}) s,
  ) => api.SuggestionResponse(
    id: s.id,
    kind: api.SuggestionResponseKindEnum.fromJson(s.kind)!,
    title: s.title,
    description: s.description,
    status: api.SuggestionResponseStatusEnum.fromJson(suggestionStatuses[s.id] ?? 'open')!,
    author: servers[code]!.seats[s.author]['name'] as String,
    createdAt: DateTime.utc(2026, 11, 13, 10),
    votes: s.voters.length,
    comments: suggestionComments[s.id]?.length ?? 0,
    voted: s.voters.contains(yours),
    yours: s.author == yours,
    removable: s.author == yours || admin,
  );

  /// The prompt hints, each with its premade title.
  final List<Map<String, Object?>> hints = [];

  /// The starter prompts of the setup drawings.
  final List<Map<String, Object?>> setupHints = [];

  /// Rejects every request with this status and detail, like the real API
  /// does for a bad token.
  ({int status, String detail})? rejectAll;

  /// Failures to answer with before handling a request, by path: a status
  /// code, or null for a request that never reaches the API (the browser's
  /// "Failed to fetch"). Each is used once.
  final Map<String, List<int?>> failures = {};

  /// Answers by path, sent as they are instead of the fake's own: for what
  /// the app makes of an answer its API models don't allow, like one from an
  /// older API.
  final Map<String, Object?> rawAnswers = {};
  int _nextCode = 123456;

  /// Answers as the backend did before actions came with your pulls and
  /// stars: an app still open during a deploy reads both.
  bool oldBackend = false;

  /// Whether each request takes a moment, so requests sent together are
  /// in flight together.
  bool slow = false;

  /// The requests in flight, and the most there were at once.
  int inFlight = 0;
  int mostInFlight = 0;

  /// While [slow]: how many drawings were downloaded, and how many of them
  /// only started once another had arrived, so one after another.
  int sketchesDownloaded = 0;
  int sketchesStartedLate = 0;

  /// The players, by token, who haven't accepted the terms of use yet.
  final Set<String> termsPending = {};

  /// Who blocked whom, by server code and seats: the blocker first.
  final Set<(String, int, int)> blocks = {};

  /// The messages of hurries, by server code: to and by which seats.
  final Map<String, List<({String id, int to, int by, int day, String text})>> messages = {};

  /// Everything reported, oldest first, with the author's seat.
  final List<({String code, int author, api.ReportedContent content})> reported = [];

  /// The characters whose drawing an admin removed.
  final Set<String> removedDrawings = {};

  /// What a removed drawing looks like.
  static const placeholder = {
    'strokes': [
      {
        'color': 0xFF8A8A8A,
        'width': 0.02,
        'points': [0.2, 0.8, 0.8, 0.2],
      },
    ],
  };

  bool _waitsForAdmin(String code, ({String code, int author, api.ReportedContent content}) r) =>
      r.code == code &&
      r.content.decision == null &&
      servers[code]!.seats[r.author]['player'] != servers[code]!.admin;

  http.Response _decide(String id, bool remove) {
    final found = reported.where((r) => r.content.id == id).firstOrNull;
    if (found == null) return _json(404, {'detail': 'This report was decided already'});
    found.content.decision = remove ? 'removed' : 'kept';
    if (remove && found.content.kind == 'drawing') {
      removedDrawings.add(found.content.contentId);
      final MapEntry(:key, :value) = drawings.entries.firstWhere(
        (d) => d.value.character.id == found.content.contentId,
      );
      drawings[key] = (character: value.character..title = 'Removed drawing', sketch: placeholder);
    }
    return http.Response('', 204);
  }

  /// Characters whose drawing is missing from storage.
  final Set<String> missingSketches = {};

  /// Answers like a backend from before `POST /characters/sketches`.
  bool noSketchBatches = false;

  /// The character ids of every drawing downloaded, alone or in a batch, in
  /// order.
  List<String> get sketchDownloads => [
    for (final r in requests)
      if (r.url.path == '/characters/sketches')
        ...((jsonDecode(r.body) as Map)['ids'] as List).cast<String>()
      else if (r.url.pathSegments case ['characters', final id, 'sketch'])
        id,
  ];

  MockClient get client => MockClient((request) async {
    if (!slow) return _handle(request);
    final sketch =
        request.url.path.endsWith('/sketch') || request.url.path == '/characters/sketches';
    if (sketch && sketchesDownloaded > 0) sketchesStartedLate++;
    inFlight++;
    mostInFlight = max(mostInFlight, inFlight);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return await _handle(request);
    } finally {
      inFlight--;
      if (sketch) sketchesDownloaded++;
    }
  });

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    if (rejectAll != null) return _json(rejectAll!.status, {'detail': rejectAll!.detail});
    if (failures[request.url.path] case [final failure, ...] && final queue) {
      queue.removeAt(0);
      if (failure == null) throw http.ClientException('Failed to fetch', request.url);
      return _json(failure, {'detail': 'Service unavailable'});
    }
    if (rawAnswers.containsKey(request.url.path)) return _json(200, rawAnswers[request.url.path]);
    final token = (request.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
    final path = request.url.pathSegments;
    final me = players[token];
    final body = request.body.isEmpty ? null : jsonDecode(request.body) as Map<String, Object?>;

    final canEditContent = contentEditors.contains(token);
    api.MeResponse meJson() => api.MeResponse(
      id: players[token]!['id'] as String,
      firstName: players[token]!['first_name'] as String,
      createdAt: DateTime.utc(2026, 10, 9, 10),
      canEditContent: canEditContent,
      canManageServers: serverManagers.contains(token),
      termsAccepted: !termsPending.contains(token),
      tutorialsSeen: [...?tutorialsSeen[token]],
    );
    if (request.url.path == '/me') {
      if (request.method == 'DELETE') {
        players.remove(token);
        return http.Response('', 204);
      }
      if (request.method == 'PUT') {
        if (body!['accept_terms'] == true) termsPending.remove(token);
        players[token] = {
          'id': me?['id'] ?? 'player-uuid-${players.length + 1}',
          'first_name': body['first_name'],
        };
        return _json(200, meJson());
      }
      return me == null ? _json(404, {'detail': 'Not signed up yet'}) : _json(200, meJson());
    }
    if (request.method == 'PUT' && path.length == 3 && path[0] == 'me' && path[1] == 'tutorials') {
      if (me == null) return _json(404, {'detail': 'Not signed up yet'});
      tutorialsSeen.putIfAbsent(token, () => {}).add(path[2]);
      return _json(200, meJson());
    }
    if (path.first == 'content') {
      if (!canEditContent) return _json(403, {'detail': 'Missing permission edit:content'});
      if (path[1] == 'setup-hints') return _setupHints(request, path, body);
      if (path[1] != 'hints') return _json(404, {'detail': 'Not found'});
      final entries = hints;
      switch ((request.method, path.length)) {
        case ('GET', 2):
          final theme = request.url.queryParameters['theme'];
          return _json(200, [
            for (final e in entries)
              if (e['retired'] != true && (theme == null || e['theme'] == theme)) _contentItem(e),
          ]);
        case ('POST', 2):
          final added = <Map<String, Object?>>[];
          final skipped = <String>[];
          for (final draft in (body!['hints'] as List).cast<Map<String, Object?>>()) {
            final text = (draft['text'] as String).trim();
            final known = entries.any(
              (e) => e['retired'] != true && e['theme'] == body['theme'] && e['text'] == text,
            );
            if (known) {
              skipped.add(text);
              continue;
            }
            final entry = {
              'id': 'content-${entries.length + 1}',
              'theme': body['theme'],
              'text': text,
              'premade_title': (draft['premade_title'] as String).trim(),
              'created_at': '2026-10-12T10:00:00Z',
            };
            entries.add(entry);
            added.add(entry);
          }
          return _json(
            201,
            api.ContentAdded(added: [for (final e in added) _contentItem(e)], skipped: skipped),
          );
        case ('POST', 3) when path[2] == 'batch':
          // Like the real API: all or none, a repeated row rejects the batch.
          final drafts = (body!['hints'] as List).cast<Map<String, Object?>>();
          final keys = [
            for (final d in drafts) '${d['theme']} ${(d['text'] as String).trim().toLowerCase()}',
          ];
          if (keys.toSet().length < keys.length) {
            return _json(422, {
              'detail': ['A row repeats another one'],
            });
          }
          final added = <Map<String, Object?>>[];
          final skipped = <String>[];
          for (final draft in drafts) {
            final text = (draft['text'] as String).trim();
            final known = entries.any(
              (e) => e['retired'] != true && e['theme'] == draft['theme'] && e['text'] == text,
            );
            if (known) {
              skipped.add(text);
              continue;
            }
            final entry = {
              'id': 'content-${entries.length + 1}',
              'theme': draft['theme'],
              'text': text,
              'premade_title': (draft['premade_title'] as String).trim(),
              'created_at': '2026-10-12T10:00:00Z',
            };
            entries.add(entry);
            added.add(entry);
          }
          return _json(
            201,
            api.ContentAdded(added: [for (final e in added) _contentItem(e)], skipped: skipped),
          );
        case ('DELETE', 3):
          final entry = entries
              .where((e) => e['id'] == path[2] && e['retired'] != true)
              .firstOrNull;
          if (entry == null) return _json(404, {'detail': 'No such hint'});
          entry['retired'] = true;
          return http.Response('', 204);
      }
    }
    if (request.url.pathSegments.firstOrNull == 'manage') {
      if (!serverManagers.contains(token)) {
        return _json(403, {'detail': 'Missing permission manage:servers'});
      }
      if (request.url.path == '/manage/reports') {
        return _json(200, [for (final r in reported.reversed) r.content]);
      }
      if (request.url.path.startsWith('/manage/reports/')) {
        return _decide(request.url.pathSegments[2], body!['remove'] as bool);
      }
      if (request.method == 'GET' && request.url.path == '/manage/servers') {
        return _json(200, [
          for (final MapEntry(key: code, value: server) in servers.entries)
            if (!cancelled.containsKey(code))
              api.AdminServer(
                code: code,
                speed: speedServers.contains(code),
                launched: launched.contains(code),
                players: [
                  for (final (i, s) in server.seats.indexed)
                    api.AdminPlayer(
                      position: i,
                      name: s['name'] as String,
                      joined: s['player'] != null,
                    ),
                ],
              ),
        ]);
      }
      final managed = request.url.pathSegments;
      if (request.method == 'GET' &&
          managed.length == 4 &&
          managed[1] == 'servers' &&
          managed[3] == 'drawings') {
        final code = managed[2];
        final server = servers[code];
        if (server == null) return _json(404, {'detail': 'No server with this code'});
        String name(int position) => server.seats[position]['name'] as String;
        final characters = _characters(code)..sort((a, b) => (a.day ?? 0).compareTo(b.day ?? 0));
        return _json(200, [
          for (final c in characters)
            api.AdminDrawing(
              id: c.id,
              day: c.day,
              date: switch (c.day) {
                final day? => '2026-10-${(4 + day).toString().padLeft(2, '0')}',
                null => null,
              },
              artist: name(c.artistPosition),
              subject: name(c.subjectPosition),
              title: c.title,
              rarity: c.rarity,
              prompt: c.prompt,
            ),
        ]);
      }
      if (request.method == 'GET' &&
          managed.length == 5 &&
          managed[1] == 'servers' &&
          managed[3] == 'drawings' &&
          managed[4] == 'export') {
        final code = managed[2];
        final server = servers[code];
        if (server == null) return _json(404, {'detail': 'No server with this code'});
        api.ExportPlayer player(int position) =>
            api.ExportPlayer(position: position, name: server.seats[position]['name'] as String);
        return _json(
          200,
          api.DrawingExport(
            code: code,
            mode: 'regular',
            isTest: true,
            createdAt: DateTime.utc(2026, 10, 4, 10),
            launchedAt: DateTime.utc(2026, 10, 4, 11),
            exportedAt: DateTime.utc(2026, 10, 6, 12),
            players: [for (var i = 0; i < server.seats.length; i++) player(i)],
            drawings: [
              for (final c in _characters(code))
                api.ExportDrawing(
                  id: c.id,
                  title: c.title,
                  rarity: c.rarity,
                  prompt: c.prompt,
                  day: c.day,
                  date: null,
                  createdAt: DateTime.utc(2026, 10, 4, 10, 30),
                  artist: player(c.artistPosition),
                  subject: player(c.subjectPosition),
                  theme: c.theme,
                  hint: null,
                  promptAuthor: null,
                  premadePrompt: false,
                  weeklyHero: null,
                  arenaHero: null,
                ),
            ],
          ),
        );
      }
      if (request.method == 'GET' &&
          managed.length == 4 &&
          managed[1] == 'characters' &&
          managed[3] == 'sketch') {
        final drawing = drawings.values.where((d) => d.character.id == managed[2]).firstOrNull;
        return drawing == null
            ? _json(404, {'detail': 'No such character'})
            : _json(200, drawing.sketch);
      }
      if (request.method == 'POST' && request.url.path == '/manage/gifts') {
        final code = body!['server_code'] as String?;
        final positions = (body['positions'] as List?)?.cast<int>();
        if (code != null && !servers.containsKey(code)) {
          return _json(404, {'detail': 'No server with this code'});
        }
        final recipients = code == null
            ? servers.values.fold(0, (sum, s) => sum + s.seats.length)
            : positions?.length ?? servers[code]!.seats.length;
        final id = 'gift-${gifts.length + 1}';
        gifts.add((
          id: id,
          message: body['message'] as String,
          pulls: body['pulls'] as int,
          serverCode: code,
          positions: positions,
        ));
        giftStars[id] = body['stars'] as int? ?? 0;
        return _json(201, api.GiftSent(id: id, recipients: recipients));
      }
    }
    if (me == null) return _json(403, {'detail': 'Finish signing up first'});
    final myId = me['id'] as String;

    if (request.method == 'POST' && request.url.path == '/servers') {
      final code = '${_nextCode++}';
      if (body!['mode'] == 'speed') speedServers.add(code);
      servers[code] = (
        admin: myId,
        isTest: body['is_test'] as bool? ?? false,
        seats: [
          {'name': body['your_name'] ?? me['first_name'], 'player': myId},
          for (final name in body['other_names'] as List) {'name': name, 'player': null},
        ],
      );
      return _json(201, _server(code, myId));
    }
    if (request.method == 'GET' && request.url.path == '/servers/mine') {
      final mine = servers.keys
          .where(
            (c) =>
                servers[c]!.seats.any((s) => s['player'] == myId) && !dismissed.contains((c, myId)),
          )
          .toList()
          .reversed;
      return _json(200, [
        for (final code in mine)
          _server(code, myId)..waitingOnYou = waitingOn.contains((code, myId)),
      ]);
    }
    if (path.length >= 2 && path[0] == 'servers' && servers.containsKey(path[1])) {
      final code = path[1];
      if (request.method == 'GET' && path.length == 2) return _json(200, _server(code, myId));
      if (request.method == 'POST' && path.length == 3 && path[2] == 'dismiss') {
        if (!cancelled.containsKey(code)) {
          return _json(409, {'detail': "The server wasn't cancelled"});
        }
        dismissed.add((code, myId));
        return http.Response('', 204);
      }
      if (cancelled.containsKey(code)) return _json(410, {'detail': 'The server was cancelled'});
      if (request.method == 'DELETE' && path.length == 2) {
        final seat = servers[code]!.seats.where((s) => s['player'] == myId).firstOrNull;
        if (seat == null) return _json(403, {'detail': "You haven't joined this server"});
        cancelled[code] = seat['name'] as String;
        dismissed.add((code, myId));
        drawings.removeWhere((key, _) => key.$1 == code);
        pulls.removeWhere((key, _) => key.$1 == code);
        fights.remove(code);
        return http.Response('', 204);
      }
      if (path.length == 3 && path[2] == 'moderation') {
        final yours = servers[code]!.seats.indexWhere((s) => s['player'] == myId);
        final reviews = servers[code]!.admin == myId;
        return _json(
          200,
          api.ModerationResponse(
            blockedPositions: [
              for (final (server, by, blocked) in blocks)
                if (server == code && by == yours) blocked,
            ],
            messages: [
              for (final m in messages[code] ?? const [])
                if (m.to == yours && !blocks.contains((code, yours, m.by)))
                  api.ReceivedMessage(id: m.id, byPosition: m.by, day: m.day, text: m.text),
            ],
            removedDrawings: [
              for (final MapEntry(:key, :value) in drawings.entries)
                if (key.$1 == code && removedDrawings.contains(value.character.id))
                  value.character.id,
            ],
            canReview: reviews,
            openReports: reviews ? reported.where((r) => _waitsForAdmin(code, r)).length : 0,
          ),
        );
      }
      if (path.length == 5 && path[4] == 'block') {
        final yours = servers[code]!.seats.indexWhere((s) => s['player'] == myId);
        final block = (code, yours, int.parse(path[3]));
        request.method == 'PUT' ? blocks.add(block) : blocks.remove(block);
        return http.Response('', 204);
      }
      if (path.length >= 3 && path[2] == 'reports') {
        if (request.method == 'GET') {
          return _json(200, [
            for (final r in reported.reversed)
              if (_waitsForAdmin(code, r)) r.content,
          ]);
        }
        if (request.method == 'PUT') return _decide(path[3], body!['remove'] as bool);
        final kind = body!['kind'] as String;
        final id = body['content_id'] as String?;
        final drawing = drawings.values.where((d) => d.character.id == id).firstOrNull;
        final author =
            drawing?.character.artistPosition ??
            messages[code]?.where((m) => m.id == id).firstOrNull?.by ??
            suggestions[code]?.where((s) => s.id == id).firstOrNull?.author ??
            body['position'] as int;
        final reason = body['reason'] as String;
        reported.add((
          code: code,
          author: author,
          content: api.ReportedContent(
            id: 'report-${reported.length + 1}',
            serverCode: code,
            kind: kind,
            contentId: id ?? 'seat-$author',
            author: servers[code]!.seats[author]['name'] as String,
            text: drawing?.character.title ?? '$kind text',
            reports: 1,
            reasons: [if (reason.isNotEmpty) reason],
            reportedAt: DateTime.utc(2026, 11, 9, 10),
            decision: null,
          ),
        ));
        return http.Response('', 204);
      }
      if (request.method == 'POST' && path.length == 5 && path[4] == 'claim') {
        final seats = servers[code]!.seats;
        final seat = seats[int.parse(path[3])];
        if (seat['player'] != null) return _json(409, {'detail': 'This seat is taken'});
        if (seats.any((s) => s['player'] == myId)) {
          return _json(409, {'detail': 'You already joined this server'});
        }
        seat['player'] = myId;
        return _json(200, _server(code, myId));
      }
      if (request.method == 'POST' && path.length == 3 && path[2] == 'setup') {
        final server = servers[code]!;
        if (server.admin != myId) {
          return _json(403, {'detail': 'Only the admin can start the setup'});
        }
        if (!server.isTest && server.seats.any((s) => s['player'] == null)) {
          return _json(409, {'detail': 'Not everyone joined yet'});
        }
        if (!started.add(code)) return _json(409, {'detail': 'The setup already started'});
        return _json(200, _server(code, myId));
      }
      if (request.method == 'POST' && path.length == 4 && path[2] == 'setup' && path[3] == 'done') {
        final seats = servers[code]!.seats;
        final done = finished.putIfAbsent(code, () => {})
          ..add(seats.indexWhere((s) => s['player'] == myId));
        final artists = [
          for (final (i, s) in seats.indexed)
            if (!servers[code]!.isTest || s['player'] != null) i,
        ];
        if (artists.every(done.contains)) launched.add(code);
        return _json(200, _server(code, myId));
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'pool') {
        return _json(200, _pool(code));
      }
      if (request.method == 'GET' &&
          path.length == 5 &&
          path[2] == 'seats' &&
          path[4] == 'progress') {
        // Totals of the player at the seat: the pool and their copies, no
        // upgrades.
        final position = int.parse(path[3]);
        final seats = servers[code]!.seats;
        if (position >= seats.length) return _json(404, {'detail': 'No such player'});
        final copies = switch (seats[position]['player']) {
          final String player => _copies(code, player),
          _ => <String, int>{},
        };
        final pool = _pool(code);
        return _json(
          200,
          api.ProgressResponse(
            playerPosition: position,
            rarities: [
              for (final rarity in api.Rarity.values)
                api.RarityProgressResponse(
                  rarity: rarity,
                  inPool: pool.where((c) => c.rarity == rarity.toJson()).length,
                  collected: pool
                      .where((c) => c.rarity == rarity.toJson() && copies.containsKey(c.id))
                      .length,
                  owned: pool
                      .where((c) => c.rarity == rarity.toJson() && copies.containsKey(c.id))
                      .length,
                  maxed: 0,
                  unlockedSteps: 0,
                  steps: 0,
                  duplicatesToMax: 0,
                  spareDuplicates: 0,
                ),
            ],
          ),
        );
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'collection') {
        final copies = _copies(code, myId);
        return _json(200, [
          for (final character in _characters(code))
            if (copies[character.id] case final int n) _owned(code, myId, character, n),
        ]);
      }
      if (request.method == 'PUT' &&
          path.length == 5 &&
          path[2] == 'collection' &&
          path[4] == 'element') {
        final character = _characters(code).firstWhere((c) => c.id == path[3]);
        final done = upgrades[(code, myId, path[3])];
        if (done == null || !done.effects.contains('element')) {
          return _json(409, {'detail': 'Unlock element first'});
        }
        upgrades[(code, myId, path[3])] = (
          effects: done.effects,
          element: body!['element'] as String,
        );
        return _json(200, _owned(code, myId, character, _copies(code, myId)[path[3]] ?? 0));
      }
      if (request.method == 'PUT' &&
          path.length == 5 &&
          path[2] == 'collection' &&
          path[4] == 'effects') {
        final character = _characters(code).firstWhere((c) => c.id == path[3]);
        final done = upgrades[(code, myId, path[3])]?.effects ?? const <String>[];
        final wanted = (body!['hidden'] as List).cast<String>();
        final locked = wanted.where((e) => !done.contains(e)).toList();
        if (locked.isNotEmpty) return _json(409, {'detail': 'Unlock ${locked.join(', ')} first'});
        hidden[(code, myId, path[3])] = wanted;
        return _json(200, _owned(code, myId, character, _copies(code, myId)[path[3]] ?? 0));
      }
      if (request.method == 'POST' &&
          path.length == 5 &&
          path[2] == 'collection' &&
          path[4] == 'upgrades') {
        final character = _characters(code).firstWhere((c) => c.id == path[3]);
        final copies = _copies(code, myId)[path[3]] ?? 0;
        final done = upgrades.putIfAbsent((
          code,
          myId,
          path[3],
        ), () => (effects: <String>[], element: null));
        final rarity = Rarity.values.byName(character.rarity);
        final path_ = UpgradeTree.pathFor(rarity);
        final costs = UpgradeTree.costsFor(rarity);
        final step = path_.indexWhere((e) => !done.effects.contains(e.name));
        final spare =
            copies -
            1 -
            [
              for (final (i, e) in path_.indexed)
                if (done.effects.contains(e.name)) costs[i],
            ].fold(0, (a, b) => a + b);
        final cost = costs[step];
        if (spare < cost) {
          final missing = cost - max(spare, 0);
          return _json(409, {
            'detail': 'You need $missing more duplicate${missing > 1 ? 's' : ''} to unlock this',
          });
        }
        final next = path_[step];
        if (next == UpgradeEffect.element && body!['element'] == null) {
          return _json(422, {'detail': 'Choose an element for this upgrade'});
        }
        upgrades[(code, myId, path[3])] = (
          effects: [...done.effects, next.name],
          element: next == UpgradeEffect.element ? body!['element'] as String : done.element,
        );
        return _json(200, _owned(code, myId, character, copies));
      }
      if (path.length >= 3 && path[2] == 'campaign') {
        if (request.method == 'GET' && path.length == 3) {
          return _json(200, campaign[code] ?? api.CampaignResponse());
        }
        if (request.method == 'POST' && path.last == 'fights') {
          return _json(200, campaignFights[code]!);
        }
        if (request.method == 'POST' && path.last == 'retry') {
          return _json(200, campaignRetries[code]!);
        }
        if (request.method == 'PUT' && path.last == 'shared-hero') {
          return _json(200, campaignShares[code]!);
        }
        if (request.method == 'PUT' && path.last == 'support') {
          return _json(200, campaignSupports[code]!);
        }
      }
      if (path.length >= 3 && path[2] == 'trading-post') {
        // Trades seen: none left, the status answers.
        if (path.last == 'seen') {
          return _json(
            200,
            api.TradingPostStatus(opensOn: 22, open: true, packReady: false, tradeOffers: 1),
          );
        }
        if (path.length >= 4 && path[3] == 'trades') return _json(200, trades[code]!);
        if (request.method == 'GET' && path.length == 5 && path[3] == 'needs') {
          return _json(200, tradeNeeds[code]!);
        }
        if (request.method == 'GET' && path.last == 'status') {
          // Closed until the first week's cards come, unless a test opens it.
          return _json(
            200,
            tradingPostStatus[code] ??
                api.TradingPostStatus(opensOn: 22, open: false, packReady: false),
          );
        }
        if (request.method == 'GET' && path.length == 3) return _json(200, tradingPost[code]!);
        if (request.method == 'GET' && path.last == 'album') return _json(200, albums[code]!);
        // The cards you miss for a call: the album's without a copy.
        if (request.method == 'GET' && path.last == 'missing') {
          return _json(
            200,
            api.AlbumResponse(
              entries: [
                for (final e in albums[code]!.entries)
                  if (e.copies == 0) e,
              ],
            ),
          );
        }
        if (request.method == 'POST' && path.last == 'pack') {
          return _json(200, tradingPostPacks[code]!);
        }
        if (request.method == 'POST' && path.last == 'army') {
          return _json(200, tradingPostArmies[code]!);
        }
        // Sleeving a day: its stars, no trade withdrawn, and the album.
        if (request.method == 'POST' && path.length == 5 && path[3] == 'sleeves') {
          return _json(
            200,
            api.SleeveResponse(
              day: int.parse(path[4]),
              stars: 3,
              withdrawn: 0,
              album: albums[code]!,
            ),
          );
        }
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'win-rates') {
        if (speedServers.contains(code)) {
          return _json(409, {'detail': 'Speed mode sessions have no win rates'});
        }
        return _json(
          200,
          winRates[code] ??
              api.WinRatesResponse(
                fromDay: -6,
                toDay: 0,
                matchupsPerVoter: 3,
                minVoters: 3,
                confidence: 95,
                extraStars: 1,
              ),
        );
      }
      if (path.length >= 3 && path[2] == 'arena') {
        final status = arenaStatus[code];
        api.ArenaResponse round() => api.ArenaResponse(
          status: status,
          matchup: status == null || status.votesToday >= status.cap
              ? null
              : arenaMatchups[code]?.firstOrNull,
          stars: _stars(code, myId),
        );
        if (request.method == 'GET' && path.length == 3) return _json(200, round());
        if (request.method == 'POST' && path.length == 4 && path[3] == 'votes') {
          if (status == null) return _json(409, {'detail': "The Arena isn't open"});
          arenaVotes.add(body!);
          arenaMatchups[code]?.removeAt(0);
          final votes = ++status.votesToday;
          if (votes == status.pack && !status.rewarded) {
            status.rewarded = true;
            arenaStars[(code, myId)] = (arenaStars[(code, myId)] ?? 0) + status.packStars;
          }
          return _json(200, round());
        }
        if (request.method == 'GET' && path.length == 4 && path[3] == 'ranking') {
          final query = request.url.queryParameters;
          if (query['mine'] == 'true') {
            return _json(
              200,
              (query['this_week'] == 'true' ? myOpenArenaRankings : myArenaRankings)[code],
            );
          }
          return _json(200, arenaRankings[code]);
        }
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'ranking') {
        return _json(200, rankings[code]);
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'player-stats') {
        if (speedServers.contains(code)) {
          return _json(404, {'detail': 'Speed mode has no player stats'});
        }
        return _json(200, playerStats[(code, request.url.queryParameters['period'] ?? 'week')]);
      }
      if (request.method == 'GET' &&
          path.length == 4 &&
          path[2] == 'player-stats' &&
          path[3] == 'streak') {
        if (speedServers.contains(code)) {
          return _json(404, {'detail': 'Speed mode has no player stats'});
        }
        return _json(
          200,
          addictStreaks[code] ??
              api.StreakResponse(current: 0, longest: 0, startsOverOn: '2026-11-02'),
        );
      }
      if (request.method == 'GET' &&
          path.length == 5 &&
          path[2] == 'player-stats' &&
          path[3] == 'last-week') {
        if (speedServers.contains(code)) {
          return _json(404, {'detail': 'Speed mode has no player stats'});
        }
        final position = int.parse(path[4]);
        // Week 0 is days 1 to 7, over from day 8 on.
        if ((days[code] ?? 1) < 8) return _json(200, null);
        return _json(
          200,
          api.PlayerWeekResponse(
            fromDay: 1,
            toDay: 7,
            playerPosition: position,
            // All of their fights, won or lost, by day.
            fights: [
              for (final f in [...?fights[code]]..sort((a, b) => a.day.compareTo(b.day)))
                if (f.owner == position && f.day <= 7) _fightJson(f),
            ],
            hurries: [
              for (final (day, sender, _)
                  in receivedHurries[(code, position)] ?? const <(int, int, String?)>[])
                api.ReceivedHurry(day: day, date: _date(day), senderPosition: sender),
            ],
          ),
        );
      }
      // Day 1 is a Monday in the fake: 2026-10-05.
      if (request.method == 'GET' && path.length == 3 && path[2] == 'fights') {
        final today = days[code] ?? 1;
        final fought = {
          for (final f in _yourFights(code, myId))
            if (f.day < today) f.day,
        }.toList()..sort((a, b) => b.compareTo(a));
        return _json(200, [for (final day in fought) api.FightDay(day: day, date: _date(day))]);
      }
      if (request.method == 'GET' && path.length == 4 && path[2] == 'fights') {
        final day = int.parse(path[3]);
        if (day >= (days[code] ?? 1)) {
          return _json(409, {'detail': 'Only the fights of past days replay'});
        }
        return _json(200, [
          for (final f in _yourFights(
            code,
            myId,
          ).where((f) => f.day == day).toList()..sort((a, b) => a.owner.compareTo(b.owner)))
            _fightJson(f),
        ]);
      }
      if (path.length >= 3 && path[2] == 'suggestions') {
        final yours = servers[code]!.seats.indexWhere((s) => s['player'] == myId);
        // Server admins need no seat, but to take part as a player.
        final asPlayer =
            request.method == 'POST' && path.length == 3 ||
            path.length == 5 && const ['vote', 'fixed'].contains(path[4]);
        if (yours < 0 && (asPlayer || !serverManagers.contains(token))) {
          return _json(403, {'detail': "You haven't joined this server"});
        }
        final board = suggestions.putIfAbsent(code, () => []);
        if (request.method == 'GET' && path.length == 3) {
          final ranked = [...board.reversed]
            ..sort((a, b) => b.voters.length.compareTo(a.voters.length));
          return _json(200, [
            for (final s in ranked) _suggestionJson(code, yours, serverManagers.contains(token), s),
          ]);
        }
        if (request.method == 'POST' && path.length == 3) {
          final suggestion = (
            id: 'suggestion-${board.length + 1}',
            kind: body!['kind'] as String,
            title: body['title'] as String,
            description: body['description'] as String,
            author: yours,
            voters: <int>{},
          );
          board.add(suggestion);
          return _json(
            201,
            _suggestionJson(code, yours, serverManagers.contains(token), suggestion),
          );
        }
        if (request.method == 'DELETE' && path.length == 4) {
          final suggestion = board.where((s) => s.id == path[3]).firstOrNull;
          if (suggestion == null) return _json(404, {'detail': 'No such suggestion'});
          if (suggestion.author != yours && !serverManagers.contains(token)) {
            return _json(403, {
              'detail': 'Only its author or a server admin can remove a suggestion',
            });
          }
          board.remove(suggestion);
          return http.Response('', 204);
        }
        if (request.method == 'PUT' && path.length == 5 && path[4] == 'status') {
          final suggestion = board.where((s) => s.id == path[3]).firstOrNull;
          if (suggestion == null) return _json(404, {'detail': 'No such suggestion'});
          if (!serverManagers.contains(token)) {
            return _json(403, {'detail': "Only a server admin can set a suggestion's status"});
          }
          final status = body!['status'] as String;
          if (!const ['open', 'in_progress', 'rejected', 'in_review'].contains(status)) {
            return _json(422, {'detail': 'Not a status to set'});
          }
          if (suggestionStatuses[suggestion.id] == 'done') {
            return _json(409, {'detail': 'This suggestion is done already'});
          }
          suggestionStatuses[suggestion.id] = status;
          return _json(200, _suggestionJson(code, yours, true, suggestion));
        }
        if (request.method == 'POST' && path.length == 5 && path[4] == 'fixed') {
          final suggestion = board.where((s) => s.id == path[3]).firstOrNull;
          if (suggestion == null) return _json(404, {'detail': 'No such suggestion'});
          if (suggestion.author != yours) {
            return _json(403, {'detail': 'Only its author can confirm a suggestion is fixed'});
          }
          if (suggestionStatuses[suggestion.id] != 'in_review') {
            return _json(409, {'detail': "This suggestion isn't in review"});
          }
          suggestionStatuses[suggestion.id] = 'done';
          gifts.add((
            id: 'gift-${gifts.length + 1}',
            message: '${suggestion.title} has been fixed. Thank you for reporting it.',
            pulls: 1,
            serverCode: code,
            positions: [yours],
          ));
          return _json(
            200,
            _suggestionJson(code, yours, serverManagers.contains(token), suggestion),
          );
        }
        if (path.length >= 5 && path[4] == 'comments') {
          final suggestion = board.where((s) => s.id == path[3]).firstOrNull;
          if (suggestion == null) return _json(404, {'detail': 'No such suggestion'});
          final admin = serverManagers.contains(token);
          final comments = suggestionComments.putIfAbsent(suggestion.id, () => []);
          if (request.method == 'GET' && path.length == 5) {
            return _json(200, [for (final c in comments) _commentJson(yours, myId, admin, c)]);
          }
          if (request.method == 'POST' && path.length == 5) {
            final status = suggestionStatuses[suggestion.id] ?? 'open';
            if (status == 'rejected' || status == 'done') {
              return _json(409, {'detail': 'This suggestion takes no more comments'});
            }
            final comment = (
              id: 'comment-${comments.length + 1}',
              author: yours,
              account: yours < 0 ? myId : null,
              name: yours < 0
                  ? me['first_name'] as String
                  : servers[code]!.seats[yours]['name'] as String,
              byAdmin: admin,
              text: body!['text'] as String,
            );
            comments.add(comment);
            return _json(201, _commentJson(yours, myId, admin, comment));
          }
          if (request.method == 'DELETE' && path.length == 6) {
            final comment = comments.where((c) => c.id == path[5]).firstOrNull;
            if (comment == null) return _json(404, {'detail': 'No such comment'});
            if (!_wrote(comment, yours, myId) && !admin) {
              return _json(403, {
                'detail': 'Only its author or a server admin can remove a comment',
              });
            }
            comments.remove(comment);
            return http.Response('', 204);
          }
        }
        if (path.length == 5 && path[4] == 'vote') {
          final suggestion = board.where((s) => s.id == path[3]).firstOrNull;
          if (suggestion == null) return _json(404, {'detail': 'No such suggestion'});
          if (request.method == 'PUT') {
            if (suggestion.author == yours) {
              return _json(422, {'detail': "You can't upvote your own suggestion"});
            }
            suggestion.voters.add(yours);
          } else {
            suggestion.voters.remove(yours);
          }
          return _json(
            200,
            _suggestionJson(code, yours, serverManagers.contains(token), suggestion),
          );
        }
      }
      if (path.length >= 3 && path[2] == 'gifts') {
        final yours = servers[code]!.seats.indexWhere((s) => s['player'] == myId);
        if (request.method == 'POST' && path.length == 5 && path[4] == 'accept') {
          if (!_giftsFor(code, yours).any((g) => g.id == path[3]) &&
              !(acceptedGifts[(code, yours)]?.contains(path[3]) ?? false)) {
            return _json(404, {'detail': 'No such gift for you'});
          }
          (acceptedGifts[(code, yours)] ??= {}).add(path[3]);
          return _json(
            200,
            _withGacha(
              _giftsFor(code, yours),
              code,
              myId,
              (items, gacha) => api.GiftsAccepted(items: items, gacha: gacha),
            ),
          );
        }
        return _json(200, _giftsFor(code, yours));
      }
      if (request.method == 'POST' && path.length == 4 && path[2] == 'stars' && path[3] == 'pull') {
        final count = body?['count'] as int? ?? 1;
        if (_stars(code, myId) < 10 * count) return _json(409, {'detail': 'Not enough stars'});
        starPulls.update((code, myId), (n) => n + count, ifAbsent: () => count);
        return _json(200, _gacha(code, myId));
      }
      if (request.method == 'POST' &&
          path.length == 5 &&
          path[2] == 'challengers' &&
          path[4] == 'stars') {
        final record = _challengers(code, myId).where((r) => r.character.id == path[3]).firstOrNull;
        final yours = servers[code]!.seats.indexWhere((s) => s['player'] == myId);
        if (record == null || record.character.artistPosition != yours) {
          return _json(404, {'detail': "You didn't draw this challenger"});
        }
        collectedChallengers.add((code, path[3]));
        return _json(
          200,
          _withGacha(
            _challengers(code, myId),
            code,
            myId,
            (items, gacha) => api.ChallengersCollected(items: items, gacha: gacha),
          ),
        );
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'achievements') {
        return _json(200, _achievements(code, myId));
      }
      if (request.method == 'POST' &&
          path.length == 5 &&
          path[2] == 'achievements' &&
          path[4] == 'collect') {
        final achievement = _achievements(code, myId).where((a) => a.key == path[3]).firstOrNull;
        if (achievement == null) return _json(409, {'detail': 'No such achievement'});
        if (!achievement.done) return _json(409, {'detail': 'Not achieved yet'});
        collectedAchievements.add((code, myId, path[3]));
        return _json(
          200,
          _withGacha(
            _achievements(code, myId),
            code,
            myId,
            (items, gacha) => api.AchievementsCollected(items: items, gacha: gacha),
          ),
        );
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'challengers') {
        return _json(200, _challengers(code, myId));
      }
      if (path.length >= 3 && (path[2] == 'today' || path[2] == 'days')) {
        return _day(
          code,
          myId,
          request.method,
          path.sublist(2),
          body,
          int.tryParse(request.url.queryParameters['day'] ?? ''),
        );
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'gacha') {
        return _json(200, _gacha(code, myId));
      }
      if (request.method == 'PUT' &&
          path.length == 4 &&
          path[2] == 'gacha' &&
          path[3] == 'standard-rate-up') {
        final id = body!['character_id'] as String;
        final legend = _characters(code).where((c) => c.id == id).firstOrNull;
        if (legend == null) return _json(404, {'detail': 'No such character'});
        if (legend.rarity != 'legend' || legend.day != null) {
          return _json(409, {'detail': 'Only a starter legend can be rated up'});
        }
        if ((_copies(code, myId)[id] ?? 0) > 0) {
          return _json(409, {'detail': "Only a legend you don't own yet can be rated up"});
        }
        if (standardRateUps.containsKey((code, myId))) {
          return _json(409, {'detail': 'You already chose your rate-up'});
        }
        standardRateUps[(code, myId)] = id;
        return _json(200, _gacha(code, myId));
      }
      if (request.method == 'POST' && path.length == 3 && path[2] == 'pulls') {
        final count = body!['count'] as int;
        final banner = body['banner'] as String? ?? 'standard';
        bannersPulled.add(banner);
        final short = count - _tickets(code, myId);
        if (body['top_up'] == true && short > 0) {
          if (_stars(code, myId) < 10 * short) return _json(409, {'detail': 'Not enough stars'});
          starPulls.update((code, myId), (n) => n + short, ifAbsent: () => short);
        }
        if (count > _tickets(code, myId)) return _json(409, {'detail': 'Not enough pulls'});
        if (banner == 'weekly' && _rateUp(code).isEmpty) {
          return _json(409, {'detail': 'The weekly banner opens with the first finale'});
        }
        final pool = _pool(code);
        final pulled = pulls.putIfAbsent((code, myId), () => []);
        final outcomes = <api.PullOutcomeResponse>[];
        for (var i = 0; i < count; i++) {
          // Round-robin through the pool, so tests know what comes next.
          final character = pool[pulled.length % pool.length];
          pulled.add(character.id);
          final copies = _copies(code, myId)[character.id]!;
          outcomes.add(
            api.PullOutcomeResponse(character: character, isNew: copies == 1, copies: copies),
          );
        }
        return _json(200, api.PullsResponse(outcomes: outcomes, gacha: _gacha(code, myId)));
      }
      if (request.method == 'GET' && path.length == 3 && path[2] == 'assignments') {
        return _json(200, [
          for (final a in _assignments(code, myId))
            a..character = drawings[(code, a.id)]?.character,
        ]);
      }
      if (request.method == 'PUT' && path.length == 5 && path[4] == 'drawing') {
        final assignment = _assignments(code, myId).firstWhere((a) => a.id == path[3]);
        final prompt = SetupPrompt.values.byName(assignment.prompt);
        final character = api.CharacterResponse(
          id: 'character-${_nextCharacter++}',
          title: (body!['title'] as String).trim(),
          rarity: prompt.rarity.name,
          prompt: prompt.name,
          artistPosition: servers[code]!.seats.indexWhere((s) => s['player'] == myId),
          subjectPosition: assignment.subjectPosition,
        );
        drawings[(code, assignment.id)] = (character: character, sketch: body['sketch']);
        return _json(200, character);
      }
    }
    if (request.method == 'GET' &&
        path.length == 3 &&
        path[0] == 'characters' &&
        path[2] == 'sketch') {
      final drawing = drawings.values.where((d) => d.character.id == path[1]).firstOrNull;
      if (drawing == null) return _json(404, {'detail': 'No such character'});
      if (missingSketches.contains(path[1])) {
        return _json(404, {'detail': 'The drawing is missing'});
      }
      return _json(200, drawing.sketch);
    }
    if (request.method == 'POST' && request.url.path == '/characters/sketches') {
      if (noSketchBatches) return _json(405, {'detail': 'Method Not Allowed'});
      final ids = (body!['ids'] as List).cast<String>();
      if (ids.isEmpty || ids.length > 100) return _json(422, {'detail': 'Bad ids'});
      return _json(200, {
        for (final d in drawings.values)
          if (ids.contains(d.character.id) && !missingSketches.contains(d.character.id))
            d.character.id: d.sketch,
      });
    }
    return _json(404, {'detail': 'No server with this code'});
  }

  api.ServerResponse _server(String code, String playerId) {
    final server = servers[code]!;
    final yours = server.seats.indexWhere((s) => s['player'] == playerId);
    return api.ServerResponse(
      code: code,
      createdAt: DateTime.utc(2026, 10, 9, 10),
      mode: speedServers.contains(code)
          ? api.ServerResponseModeEnum.speed
          : api.ServerResponseModeEnum.regular,
      setupEndsAt: speedServers.contains(code) && started.contains(code)
          ? DateTime.parse(speedEndsAt)
          : null,
      isTest: server.isTest,
      isAdmin: server.admin == playerId,
      phase: cancelled.containsKey(code)
          ? api.ServerResponsePhaseEnum.cancelled
          : launched.contains(code)
          ? api.ServerResponsePhaseEnum.running
          : started.contains(code)
          ? api.ServerResponsePhaseEnum.setup
          : api.ServerResponsePhaseEnum.lobby,
      cancelledBy: cancelled[code],
      yourPosition: yours < 0 ? null : yours,
      seats: [
        for (final (i, s) in server.seats.indexed)
          api.SeatResponse(
            position: i,
            name: s['name'] as String,
            joined: s['player'] != null,
            setupDone: finished[code]?.contains(i) ?? false,
          ),
      ],
    );
  }

  /// Every character: the setup drawings and the challengers.
  List<api.CharacterResponse> _characters(String code) => [
    for (final MapEntry(:key, :value) in drawings.entries)
      if (key.$1 == code) value.character,
  ];

  /// The gacha pool: the setup drawings only.
  List<api.CharacterResponse> _pool(String code) => [
    for (final character in _characters(code))
      if (character.prompt != 'challenger') character,
  ];

  /// Day 1 is a Monday in the fake: 2026-10-05.
  static String _date(int day) =>
      DateTime.utc(2026, 10, 4 + day).toIso8601String().substring(0, 10);

  static api.ContentItem _contentItem(Map<String, Object?> entry) => api.ContentItem(
    id: entry['id'] as String,
    theme: api.HintPool.fromJson(entry['theme'])!,
    text: entry['text'] as String,
    premadeTitle: entry['premade_title'] as String,
    createdAt: DateTime.parse(entry['created_at'] as String),
  );

  static api.SetupHintItem _setupHintItem(Map<String, Object?> entry) => api.SetupHintItem(
    id: entry['id'] as String,
    prompt: api.SetupPrompt.fromJson(entry['prompt'])!,
    text: entry['text'] as String,
    createdAt: DateTime.parse(entry['created_at'] as String),
  );

  /// Copies by character id: your setup drawings and your pulls.
  Map<String, int> _copies(String code, String playerId) {
    final yours = servers[code]!.seats.indexWhere((s) => s['player'] == playerId);
    final copies = <String, int>{};
    for (final character in _characters(code)) {
      if (character.artistPosition == yours) copies[character.id] = 1;
    }
    for (final id in pulls[(code, playerId)] ?? const <String>[]) {
      copies[id] = (copies[id] ?? 0) + 1;
    }
    return copies;
  }

  api.OwnedCharacterResponse _owned(
    String code,
    String playerId,
    api.CharacterResponse character,
    int copies,
  ) {
    final done = upgrades[(code, playerId, character.id)];
    return api.OwnedCharacterResponse(
      character: character,
      copies: copies,
      upgrades: done?.effects ?? const <String>[],
      element: done?.element,
      hidden: hidden[(code, playerId, character.id)] ?? const <String>[],
    );
  }

  int _tickets(String code, String playerId) {
    final yours = servers[code]!.seats.indexWhere((s) => s['player'] == playerId);
    final challengers = _characters(
      code,
    ).where((c) => c.prompt == 'challenger' && c.artistPosition == yours).length;
    final gifted = [
      for (final g in gifts)
        if (acceptedGifts[(code, yours)]?.contains(g.id) ?? false) g.pulls,
    ].fold(0, (a, b) => a + b);
    return launchBonus +
        challengers +
        _wins(code, yours).length +
        [
          for (final f in fights[code] ?? const <FakeFight>[])
            if (f.owner == yours && _unwinnable(f)) f,
        ].length +
        gifted +
        (starPulls[(code, playerId)] ?? 0) -
        (pulls[(code, playerId)]?.length ?? 0);
  }

  /// Like the real API: 3 stars for each prompt written and challenger
  /// drawn, and the challenger's stars for each fight won.
  int _stars(String code, String playerId) {
    final yours = servers[code]!.seats.indexWhere((s) => s['player'] == playerId);
    final written = prompts.keys.where((k) => k.$1 == code && k.$2 == yours).length;
    final drawn = _characters(
      code,
    ).where((c) => c.prompt == 'challenger' && c.artistPosition == yours).length;
    final won = _wins(code, yours).fold<int>(0, (sum, f) => sum + _outcome(f).challengerStars);
    final collected = [
      for (final r in _challengers(code, playerId)) r.starsCollected,
    ].fold(0, (a, b) => a + b);
    final gifted = [
      for (final g in gifts)
        if (acceptedGifts[(code, yours)]?.contains(g.id) ?? false) giftStars[g.id] ?? 0,
    ].fold(0, (a, b) => a + b);
    final achieved = [
      for (final a in _achievements(code, playerId))
        if (a.collected) a.stars,
    ].fold(0, (a, b) => a + b);
    final arena = arenaStars[(code, playerId)] ?? 0;
    final leastPickedBonus = leastPickedPrompts.where((k) => k.$1 == code && k.$2 == yours).length;
    return 3 * written +
        StarRewards.leastPicked * leastPickedBonus +
        3 * drawn +
        won +
        collected +
        gifted +
        achieved +
        arena -
        10 * (starPulls[(code, playerId)] ?? 0) -
        [
          for (final MapEntry(:key, :value) in challengerRetries.entries)
            if (key.$1 == code && key.$2 == yours) ...value,
        ].fold(0, (a, b) => a + b);
  }

  /// Like the real API, but only the fight achievements: 1, 3 and 10 fights
  /// won, and 3 and 5 in a row, 5 stars each.
  List<api.AchievementResponse> _achievements(String code, String playerId) {
    final yours = servers[code]!.seats.indexWhere((s) => s['player'] == playerId);
    final outcomes = [
      for (final f
          in (fights[code] ?? const <FakeFight>[]).where((f) => f.owner == yours).toList()
            ..sort((a, b) => a.day.compareTo(b.day)))
        _outcome(f).fightersWin,
    ];
    var won = 0, streak = 0, best = 0;
    for (final win in outcomes) {
      streak = win ? streak + 1 : 0;
      if (win) won++;
      if (streak > best) best = streak;
    }
    api.AchievementResponse entry(String kind, int goal, int progress) => api.AchievementResponse(
      key: '$kind:$goal',
      kind: kind,
      playerPosition: null,
      rarity: null,
      goal: goal,
      progress: progress < goal ? progress : goal,
      stars: 5,
      done: progress >= goal,
      collected: collectedAchievements.contains((code, playerId, '$kind:$goal')),
    );
    return [
      for (final n in const [1, 3, 10]) entry('wins', n, won),
      for (final n in const [3, 5]) entry('streak', n, best),
    ];
  }

  /// Like the real API, the fights the player may replay: theirs (the fake
  /// has no chance fights) and the ones against a challenger they drew.
  Iterable<FakeFight> _yourFights(String code, String playerId) {
    final yours = servers[code]!.seats.indexWhere((s) => s['player'] == playerId);
    return [
      for (final f in fights[code] ?? const <FakeFight>[])
        if (f.owner == yours || f.challenger.artistPosition == yours) f,
    ];
  }

  /// The fights [seat] won: each earns a pull and the challenger's stars.
  Iterable<FakeFight> _wins(String code, int seat) => [
    for (final f in fights[code] ?? const <FakeFight>[])
      if (f.owner == seat && _outcome(f).fightersWin) f,
  ];

  api.FightResponse _fightJson(FakeFight f) => api.FightResponse(
    id: f.id,
    day: f.day,
    ownerPosition: f.owner,
    challenger: f.challenger,
    fighters: [
      for (final (i, c) in f.fighters.indexed)
        api.FighterResponse(
          character: c,
          element: null,
          extraStars: extraStars[f.id]?.fighters[i] ?? 0,
        ),
    ],
    byChance: false,
    surrendered: surrendered.contains(f.id),
    unwinnable: _unwinnable(f),
    outcome: _outcome(f),
  );

  static const themes = ['forest', 'beach', 'volcano', 'snow', 'jungle', 'space', 'castle'];

  /// The daily loop, simplified: you write a prompt for the player two seats
  /// on and draw the previous joined player's prompt from the day before.
  http.Response _day(
    String code,
    String playerId,
    String method,
    List<String> path,
    Map<String, Object?>? body,
    int? sentDay,
  ) {
    final server = servers[code]!;
    final joined = [
      for (final (i, s) in server.seats.indexed)
        if (s['player'] != null) i,
    ];
    final yours = server.seats.indexWhere((s) => s['player'] == playerId);
    var day = days[code] ??= 1;
    // Yesterday's drawing still counts just after midnight, nothing else.
    if (sentDay != null && sentDay != day) {
      if (!justPastMidnight || path.last != 'challenger' || sentDay != day - 1) {
        return _json(412, {'detail': 'That day is over, a new day has started'});
      }
      day = sentDay;
    }
    String theme(int day) => themes[(day - 1) % themes.length];
    final author = joined[(joined.indexOf(yours) - 1) % joined.length];
    int subjectOf(int seat) => (seat + 2) % server.seats.length;
    api.CharacterResponse? challenger() =>
        _characters(code).where((c) => c.artistPosition == yours && c.day == day).firstOrNull;
    // The first challenger drawn two days before [day] that isn't yours.
    api.CharacterResponse? fightChallengerOn(int day) => day < 4
        ? null
        : _characters(code).where((c) => c.day == day - 2 && c.artistPosition != yours).firstOrNull;
    api.CharacterResponse? fightChallenger() => fightChallengerOn(days[code]!);

    /// Up to three of the challengers drawn the day before [day] you may
    /// boost: not the one you drew or the one you fight the day after.
    // Skipping yesterday's drawing costs today's boosts.
    bool missedDrawing(int day) =>
        day >= 3 && !_characters(code).any((c) => c.day == day - 1 && c.artistPosition == yours);
    List<api.CharacterResponse> boostTargets(int day) {
      if (day < 3 || missedDrawing(day)) return const [];
      final fought = fightChallengerOn(day + 1)?.id;
      return _characters(code)
          .where((c) => c.day == day - 1 && c.artistPosition != yours && c.id != fought)
          .take(3)
          .toList();
    }

    switch ((method, path)) {
      case ('POST', ['today', 'prompt']):
        if (prompts.containsKey((code, yours, day))) {
          return _json(409, {'detail': "You wrote today's prompt already"});
        }
        final subject = body!['subject_position'] as int;
        if (subject == yours || subject >= server.seats.length) {
          return _json(422, {'detail': 'Choose another player of the server'});
        }
        prompts[(code, yours, day)] = (title: (body['title'] as String).trim(), subject: subject);
        if (leastPicked[code]?.contains(subject) ?? false) {
          leastPickedPrompts.add((code, yours, day));
        }
      case ('PUT', ['today', 'challenger']):
        if (challenger() != null) {
          return _json(409, {'detail': "You drew today's challenger already"});
        }
        final written = prompts[(code, author, day - 1)];
        drawings[(code, 'challenger-$day-$yours')] = (
          character: api.CharacterResponse(
            id: 'challenger-$day-$yours',
            title: written?.title ?? 'Premade prompt',
            rarity: 'hero',
            prompt: 'challenger',
            artistPosition: yours,
            subjectPosition: written?.subject ?? subjectOf(author),
            day: day,
            // A challenger takes the theme of the day it's fought.
            theme: theme(day + 2),
          ),
          sketch: body!['sketch'],
        );
      case ('POST', ['today', 'challenger', 'retry']):
        if (challenger() != null) {
          return _json(409, {'detail': "You drew today's challenger already"});
        }
        final paid = challengerRetries[(code, yours, day)] ?? const <int>[];
        final price = StarRewards.challengerRetries.elementAtOrNull(paid.length);
        if (price == null) {
          return _json(409, {'detail': "You retried today's drawing as often as you can"});
        }
        if (_stars(code, playerId) < price) {
          return _json(409, {'detail': 'A retry costs $price stars'});
        }
        challengerRetries[(code, yours, day)] = [...paid, price];
      case ('PUT', ['today', 'fighters']):
        final challenger = fightChallenger();
        if (challenger == null) {
          return _json(409, {'detail': "There's no challenger to fight today"});
        }
        final list = fights.putIfAbsent(code, () => []);
        if (list.any((f) => f.owner == yours && f.day == day)) {
          return _json(409, {'detail': "You picked today's fighters already"});
        }
        final pool = _characters(code);
        list.add((
          id: 'fight-$day-$yours',
          owner: yours,
          day: day,
          challenger: challenger,
          fighters: [
            for (final id in body!['character_ids'] as List) pool.firstWhere((c) => c.id == id),
          ],
          boostStars: _boostStars(code, challenger.id),
        ));
      case ('POST', ['today', 'surrender']):
        final challenger = fightChallenger();
        if (challenger == null) {
          return _json(409, {'detail': "There's no challenger to fight today"});
        }
        final list = fights.putIfAbsent(code, () => []);
        if (list.any((f) => f.owner == yours && f.day == day)) {
          return _json(409, {'detail': "You picked today's fighters already"});
        }
        list.add((
          id: 'fight-$day-$yours',
          owner: yours,
          day: day,
          challenger: challenger,
          fighters: const [],
          boostStars: _boostStars(code, challenger.id),
        ));
        surrendered.add('fight-$day-$yours');
      case ('PUT', ['today', 'boosts']):
        final targets = {for (final c in boostTargets(day)) c.id};
        final given = {
          for (final b in (body!['boosts'] as List).cast<Map<String, Object?>>())
            b['challenger_id'] as String: b['stars'] as int,
        };
        if (targets.isEmpty || !targets.containsAll(given.keys)) {
          return _json(409, {'detail': "You can't boost that challenger today"});
        }
        if (given.values.any((n) => n < 0 || n > 3) || given.values.fold(0, (a, b) => a + b) > 3) {
          return _json(409, {'detail': 'You have 3 stars to give'});
        }
        boosts[(code, day, yours)] = given;
      case ('POST', ['today', 'hurry']):
        if (hurries.containsKey((code, day + 1, yours))) {
          return _json(409, {'detail': "You sent today's hurry already"});
        }
        hurries[(code, day + 1, yours)] = body!['target_position'] as int;
        if (body['message'] case final String message) {
          hurryMessages[(code, day + 1, yours)] = message;
        }
      case ('POST', ['today', 'end']):
        final ended = dayEnded.putIfAbsent((code, day), () => {})..add(yours);
        if (joined.every(ended.contains)) days[code] = day + 1;
      case ('POST', ['days', 'next']):
        if (server.admin != playerId) {
          return _json(403, {'detail': 'Only the admin can start the next day'});
        }
        days[code] = day + 1;
      case ('GET', ['today']):
        break;
      default:
        return _json(404, {'detail': 'Not found'});
    }
    final today = days[code]!;
    final written = prompts[(code, author, today - 1)];
    return _json(
      200,
      api.TodayResponse(
        day: today,
        theme: theme(today),
        endsAt: speedServers.contains(code) ? DateTime.parse(speedEndsAt) : null,
        prompt: speedServers.contains(code) && today > 3
            ? null
            : api.YourPrompt(
                hint: 'a challenger on a ${theme(today + 3)} day',
                theme: theme(today + 3),
                subjectPosition: prompts[(code, yours, today)]?.subject,
                title: prompts[(code, yours, today)]?.title,
                leastPicked: [
                  for (final p in leastPicked[code] ?? const <int>[])
                    if (p != yours) p,
                ],
              ),
        toDraw: today == 1
            ? null
            : api.PromptToDrawResponse(
                authorPosition: author,
                subjectPosition: written?.subject ?? subjectOf(author),
                title: written?.title ?? 'Premade prompt',
                theme: theme(today + 2),
                // The hint the author got yesterday.
                hint: written == null ? null : 'a challenger on a ${theme(today + 2)} day',
                premade: written == null,
                challenger: _characters(
                  code,
                ).where((c) => c.artistPosition == yours && c.day == today).firstOrNull,
                retries: challengerRetries[(code, yours, today)]?.length ?? 0,
                retryStars:
                    _characters(code).any((c) => c.artistPosition == yours && c.day == today) ||
                        speedServers.contains(code)
                    ? null
                    : StarRewards.challengerRetries.elementAtOrNull(
                        challengerRetries[(code, yours, today)]?.length ?? 0,
                      ),
              ),
        fight: switch (fightChallenger()) {
          null => null,
          final challenger => api.FightStep(
            challenger: challenger,
            yours: [
              for (final f in fights[code] ?? const <FakeFight>[])
                if (f.owner == yours && f.day == today) _fightJson(f),
            ].firstOrNull,
          ),
        },
        // After a fight, a character rests 1 to 4 days, by its rarity: sent
        // every day, with a fight or not.
        restDays: {
          for (final f in fights[code] ?? const <FakeFight>[])
            if (f.owner == yours && f.day <= today)
              for (final c in f.fighters)
                if (f.day + Rarity.values.byName(c.rarity).restDays + 1 - today case final left
                    when left > 0)
                  c.id: left,
        },
        boost: switch (boostTargets(today)) {
          [] => null,
          final targets => api.BoostStep(
            targets: [
              for (final c in targets)
                api.BoostTarget(challenger: c, stars: boosts[(code, today, yours)]?[c.id] ?? 0),
            ],
            stars: boostBalances[code]?.stars ?? 3,
            maxPerChallenger: boostBalances[code]?.stars ?? 3,
            balance: boostBalances[code],
            nextWeek: boostNextWeek.contains(code),
          ),
        },
        boostForfeited: missedDrawing(today),
        results: [
          for (final f in fights[code] ?? const <FakeFight>[])
            if (f.day == today - 1 && (f.owner == yours || f.challenger.artistPosition == yours))
              _fightJson(f),
        ],
        hurrySentTo: hurries[(code, today + 1, yours)],
        hurryMessage: hurryMessages[(code, today + 1, yours)],
        incomingHurries: [
          for (final MapEntry(:key, :value) in hurries.entries)
            if (key.$1 == code && key.$2 == today && value == yours)
              api.IncomingHurry(byPosition: key.$3, leftSeconds: 39.0, message: hurryMessages[key]),
        ],
        dayEnded: [...?dayEnded[(code, today)]]..sort(),
        weeklyHeroes: [...?weeklyHeroes[code]],
        arena: arenaStatus[code],
        arenaHeroes: [...?arenaWinners[code]],
        gacha:
            !oldBackend &&
                method != 'GET' &&
                const {'prompt', 'challenger', 'fighters', 'surrender', 'retry'}.contains(path.last)
            ? _gacha(code, playerId)
            : null,
      ),
    );
  }

  /// A list an action answers with, and your pulls and stars, unless
  /// [oldBackend].
  Object? _withGacha<T>(
    List<T> items,
    String code,
    String playerId,
    Object Function(List<T> items, api.GachaResponse gacha) answer,
  ) => oldBackend ? items : answer(items, _gacha(code, playerId));

  /// The challengers you drew, fought or boosted; fights count once their
  /// day is over.
  /// Pulls bought with stars, by server code and player.
  final Map<(String, String), int> starPulls = {};

  /// The stars paid for retries of a day's challenger drawing, by server,
  /// seat and day.
  final Map<(String, int, int), List<int>> challengerRetries = {};

  /// The challengers whose stars their artist collected, by server code.
  final Set<(String, Object?)> collectedChallengers = {};

  /// Achievements whose stars a player collected: (code, player id, key).
  /// The fake has the fight ones only: wins and wins in a row.
  final Set<(String, String, String)> collectedAchievements = {};

  List<api.ChallengerResponse> _challengers(String code, String playerId) {
    final yours = servers[code]!.seats.indexWhere((s) => s['player'] == playerId);
    final all = fights[code] ?? const <FakeFight>[];
    // Like the real API, only the ones you drew (for now).
    bool encountered(api.CharacterResponse c) => c.artistPosition == yours;
    return [
      for (final c in _characters(code).reversed)
        if (c.prompt == 'challenger' && encountered(c))
          () {
            final decided = all.where((f) => f.challenger.id == c.id && f.day < days[code]!);
            final wins = decided.where((f) => !_outcome(f).fightersWin);
            // Like the real API: its artist collects its stars in each win.
            final stars = c.artistPosition == yours
                ? wins.fold<int>(0, (sum, f) => sum + _outcome(f).challengerStars)
                : 0;
            final collected = collectedChallengers.contains((code, c.id));
            return api.ChallengerResponse(
              character: c,
              fights: decided.length,
              wins: wins.length,
              starsToCollect: collected ? 0 : stars,
              starsCollected: collected ? stars : 0,
            );
          }(),
    ];
  }

  api.GachaResponse _gacha(String code, String playerId) {
    final total = pulls[(code, playerId)]?.length ?? 0;
    return api.GachaResponse(
      tickets: _tickets(code, playerId),
      totalPulls: total,
      pullsUntilLegend: 50 - total,
      beginnerPullsLeft: total < 10 ? 10 - total : null,
      rateUp: _rateUp(code),
      arenaRateUp: [
        for (final winner in arenaWinners[code] ?? const <api.ArenaHeroResponse>[])
          winner.character.id,
      ],
      standardRateUp: _standardRateUpPulled(code, playerId)
          ? null
          : standardRateUps[(code, playerId)],
      standardRateUpPulled: _standardRateUpPulled(code, playerId)
          ? standardRateUps[(code, playerId)]
          : null,
      canChooseStandardRateUp: !standardRateUps.containsKey((code, playerId)),
      stars: _stars(code, playerId),
      victoryStars: _stars(code, playerId),
    );
  }

  /// Like the real API: the chosen legend's rate-up is used up once pulled.
  bool _standardRateUpPulled(String code, String playerId) =>
      (pulls[(code, playerId)] ?? const <String>[]).contains(standardRateUps[(code, playerId)]);

  /// Like the real API: the latest finale's heroes.
  List<String> _rateUp(String code) => [
    for (final hero in weeklyHeroes[code] ?? const <api.WeeklyHeroResponse>[]) hero.character.id,
  ];

  /// Planned like the real API does, with ids made up from seat and prompt.
  List<api.AssignmentResponse> _assignments(String code, String playerId) {
    final server = servers[code]!;
    final seats = [
      for (final (i, s) in server.seats.indexed) Player(id: '$i', name: s['name'] as String),
    ];
    final artist = server.seats.indexWhere((s) => s['player'] == playerId);
    // Seeded, so the same artist keeps the same random subjects.
    final planned = server.isTest
        ? SetupPlan.testAssignmentsFor(seats, artist, Random(int.parse(code) + artist))
        : speedServers.contains(code)
        ? SetupPlan.speedAssignmentsFor(seats, artist)
        : SetupPlan.assignmentsFor(seats, artist);
    String id(DrawingAssignment a) => 'assignment-uuid-${seats[artist].id}-${a.prompt.name}';
    return [
      for (final a in planned)
        api.AssignmentResponse(
          id: id(a),
          prompt: a.prompt.name,
          subjectPosition: int.parse(a.subject.id),
          basedOn: a.basedOn == null ? null : id(planned.firstWhere((b) => b.id == a.basedOn)),
          hint: 'Starter prompt of the ${a.prompt.name}',
          character: null,
        ),
    ];
  }

  http.Response _setupHints(http.Request request, List<String> path, Map<String, Object?>? body) {
    switch ((request.method, path.length)) {
      case ('GET', 2):
        final prompt = request.url.queryParameters['prompt'];
        return _json(200, [
          for (final e in setupHints)
            if (e['retired'] != true && (prompt == null || e['prompt'] == prompt))
              _setupHintItem(e),
        ]);
      case ('POST', 2):
        final added = <Map<String, Object?>>[];
        final skipped = <String>[];
        for (final text in (body!['texts'] as List).cast<String>().map((t) => t.trim())) {
          final known = setupHints.any(
            (e) => e['retired'] != true && e['prompt'] == body['prompt'] && e['text'] == text,
          );
          if (known) {
            skipped.add(text);
            continue;
          }
          final entry = {
            'id': 'setup-hint-${setupHints.length + 1}',
            'prompt': body['prompt'],
            'text': text,
            'created_at': '2026-10-12T10:00:00Z',
          };
          setupHints.add(entry);
          added.add(entry);
        }
        return _json(
          201,
          api.SetupHintAdded(added: [for (final e in added) _setupHintItem(e)], skipped: skipped),
        );
      case ('POST', 3) when path[2] == 'batch':
        // Like the real API: all or none, a repeated row rejects the batch.
        final drafts = (body!['hints'] as List).cast<Map<String, Object?>>();
        final keys = [
          for (final d in drafts) '${d['prompt']} ${(d['text'] as String).trim().toLowerCase()}',
        ];
        if (keys.toSet().length < keys.length) {
          return _json(422, {
            'detail': ['A row repeats another one'],
          });
        }
        final added = <Map<String, Object?>>[];
        final skipped = <String>[];
        for (final draft in drafts) {
          final text = (draft['text'] as String).trim();
          final known = setupHints.any(
            (e) => e['retired'] != true && e['prompt'] == draft['prompt'] && e['text'] == text,
          );
          if (known) {
            skipped.add(text);
            continue;
          }
          final entry = {
            'id': 'setup-hint-${setupHints.length + 1}',
            'prompt': draft['prompt'],
            'text': text,
            'created_at': '2026-10-12T10:00:00Z',
          };
          setupHints.add(entry);
          added.add(entry);
        }
        return _json(
          201,
          api.SetupHintAdded(added: [for (final e in added) _setupHintItem(e)], skipped: skipped),
        );
      case ('DELETE', 3):
        final entry = setupHints
            .where((e) => e['id'] == path[2] && e['retired'] != true)
            .firstOrNull;
        if (entry == null) return _json(404, {'detail': 'No such starter prompt'});
        entry['retired'] = true;
        return http.Response('', 204);
    }
    return _json(404, {'detail': 'Not found'});
  }

  static http.Response _json(int status, Object? body) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}
