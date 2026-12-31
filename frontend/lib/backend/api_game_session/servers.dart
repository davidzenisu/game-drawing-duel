part of '../api_game_session.dart';

/// Servers and setup: your servers, entering one, joining, cancelling, and the
/// setup drawings.
mixin _Servers on _ApiSessionBase {
  /// The server [moderation] was loaded for when you entered it.
  String? _moderationLoadedFor;

  /// Back to the server this device was on last, else your newest one, or
  /// to creating or joining one.
  @override
  Future<void> _loadServer() async {
    final servers = _servers(await _get('/servers/mine'));
    _myServers = [for (final server in servers) _summary(server)];
    if (servers.isEmpty) return _setPhase(GamePhase.server);
    final last = _localCache.read(_lastServerKey);
    await _enter(servers.firstWhere((server) => server.code == last, orElse: () => servers.first));
  }

  @override
  List<ServerSummary> get myServers => _myServers;

  @override
  String? get returnServerCode => _returnServerCode;

  @override
  Future<void> refreshMyServers() async {
    _myServers = [for (final server in _servers(await _get('/servers/mine'))) _summary(server)];
    notifyListeners();
  }

  /// [refreshMyServers], quietly: the list only adds to what's shown.
  @override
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
  @override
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
        _entered(
          response.phase == api.ServerResponsePhaseEnum.finished
              ? ServerPhase.finished
              : ServerPhase.running,
        );
        _setPhase(GamePhase.daily);
      case api.ServerResponsePhaseEnum.cancelled:
        // Seen: from now on it's no longer one of your servers.
        await _post('/servers/${server.code}/dismiss');
        final by = response.cancelledBy;
        _leaveServer(
          by != null
              ? '$by cancelled server ${server.code}.'
              : 'Server ${server.code} was cancelled.',
        );
      default:
        throw FormatException('Unexpected server phase ${response.phase}.');
    }
  }

  /// On [server], in [phase]: this device opens it again next time, and
  /// [myServers] catch up with a server just created or joined, or one that
  /// moved on.
  void _entered(ServerPhase phase) {
    if (_moderationLoadedFor != server.code) {
      _moderationLoadedFor = server.code;
      unawaited(_loadModerationQuietly());
    }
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
    _moderation = const Moderation();
    _moderationLoadedFor = null;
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
    final json = await _put(
      '/servers/${server.code}/assignments/${_assignmentKey(assignment)}/drawing',
      {'title': title.trim(), 'sketch': SketchJson.encode(sketch)},
    );
    _setupDrawings[assignment.id] = await _loadCharacter(
      server,
      _read(
        'character response',
        json,
        api.CharacterResponse.fromJson,
        api.CharacterResponse.requiredKeys,
      ),
      known: sketch,
    );
    notifyListeners();
  }

  @override
  List<String> get suggestedPlayerNames => const [];

  @override
  Future<void> launch() async => _enterServer(await _post('/servers/${server.code}/setup/done'));
}

api.ServerResponse _serverResponse(Object? json) =>
    _read('server response', json, api.ServerResponse.fromJson, api.ServerResponse.requiredKeys);

List<api.ServerResponse> _servers(Object? json) => _readList(
  'server response',
  json,
  api.ServerResponse.fromJson,
  api.ServerResponse.requiredKeys,
);

/// Where the code of the server this device was on last is kept.
const _lastServerKey = 'last-server';

ServerSummary _summary(api.ServerResponse server) => ServerSummary(
  code: server.code,
  phase:
      ServerPhase.values.asNameMap()[server.phase.toJson()] ??
      (throw FormatException('Unknown server phase ${server.phase}.')),
  playerCount: server.seats.length,
  isSpeed: server.mode == api.ServerResponseModeEnum.speed,
  isTest: server.isTest,
  waitingOnYou: server.waitingOnYou,
);

String _seatId(int position) => 'seat-$position';

int _seatPosition(Player seat) => int.parse(seat.id.substring('seat-'.length));

/// Every seat becomes a player; yours is marked with `isYou`.
ServerSession _parseServer(api.ServerResponse server) {
  final players = <Player>[];
  final joined = <String>{};
  final setupDone = <String>{};
  for (final seat in server.seats) {
    final player = Player(
      id: _seatId(seat.position),
      name: seat.name,
      isYou: seat.position == server.yourPosition,
    );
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

String _assignmentId(String id) => 'assignment-$id';

/// The API's id of [assignment].
String _assignmentKey(DrawingAssignment assignment) =>
    assignment.id.substring('assignment-'.length);
