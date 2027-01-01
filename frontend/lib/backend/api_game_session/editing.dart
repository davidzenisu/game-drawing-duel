part of '../api_game_session.dart';

/// Editing the game: hints and setup hints, suggestions, and the admin tools
/// (a server's drawings, exports, gifts).
mixin _Editing on _ApiSessionBase {
  ContentEntry _contentEntry(api.ContentItem entry) => ContentEntry(
    id: entry.id,
    pool: HintPool.values.byName(entry.theme.toJson()),
    text: entry.text,
    premadeTitle: entry.premadeTitle,
    createdAt: entry.createdAt,
  );

  ContentAddResult _contentAdded(Object? json) {
    final added = _read(
      'content response',
      json,
      api.ContentAdded.fromJson,
      api.ContentAdded.requiredKeys,
    );
    return ContentAddResult(
      added: [for (final entry in added.added) _contentEntry(entry)],
      skipped: added.skipped,
    );
  }

  @override
  Future<List<ContentEntry>> contentEntries(HintPool pool) async => [
    for (final entry in _readList(
      'content entry',
      await _get('/content/hints?theme=${pool.name}'),
      api.ContentItem.fromJson,
      api.ContentItem.requiredKeys,
    ))
      _contentEntry(entry),
  ];

  @override
  Future<ContentAddResult> addContent(HintPool pool, List<HintDraft> hints) async {
    final json = await _post('/content/hints', {
      'theme': pool.name,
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
        for (final hint in hints)
          {'theme': hint.pool.name, 'text': hint.text, 'premade_title': hint.premadeTitle},
      ],
    });
    return _contentAdded(json);
  }

  @override
  Future<void> retireContent(ContentEntry entry) async {
    await _delete('/content/hints/${entry.id}');
  }

  SetupHintAddResult _setupHintsAdded(Object? json) {
    final added = _read(
      'starter prompts response',
      json,
      api.SetupHintAdded.fromJson,
      api.SetupHintAdded.requiredKeys,
    );
    return SetupHintAddResult(
      added: [for (final entry in added.added) _setupHintEntry(entry)],
      skipped: added.skipped,
    );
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

  @override
  Future<List<Suggestion>> suggestions({String? serverCode}) async {
    final code = serverCode ?? server.code;
    return [
      for (final suggestion in _readList(
        'suggestion',
        await _get('/servers/$code/suggestions'),
        api.SuggestionResponse.fromJson,
        api.SuggestionResponse.requiredKeys,
      ))
        _suggestion(code, suggestion),
    ];
  }

  @override
  Future<Suggestion> suggest({
    required SuggestionKind kind,
    required String title,
    required String description,
  }) async {
    final code = server.code;
    return _parseSuggestion(
      code,
      await _post('/servers/$code/suggestions', {
        'kind': kind.name,
        'title': title.trim(),
        'description': description.trim(),
      }),
    );
  }

  @override
  Future<Suggestion> voteOn(Suggestion suggestion, {required bool up}) async {
    final path = '/servers/${suggestion.serverCode}/suggestions/${suggestion.id}/vote';
    return _parseSuggestion(
      suggestion.serverCode,
      up ? await _put(path, const {}) : await _delete(path),
    );
  }

  @override
  Future<void> removeSuggestion(Suggestion suggestion) async {
    await _delete('/servers/${suggestion.serverCode}/suggestions/${suggestion.id}');
  }

  @override
  Future<Suggestion> setSuggestionStatus(Suggestion suggestion, SuggestionStatus status) async =>
      _parseSuggestion(
        suggestion.serverCode,
        await _put('/servers/${suggestion.serverCode}/suggestions/${suggestion.id}/status', {
          'status': status.apiName,
        }),
      );

  @override
  Future<List<SuggestionComment>> suggestionComments(Suggestion suggestion) async => [
    for (final comment in _readList(
      'comment',
      await _get('/servers/${suggestion.serverCode}/suggestions/${suggestion.id}/comments'),
      api.SuggestionCommentResponse.fromJson,
      api.SuggestionCommentResponse.requiredKeys,
    ))
      _comment(comment),
  ];

  @override
  Future<SuggestionComment> commentOn(Suggestion suggestion, String text) async => _comment(
    _read(
      'comment',
      await _post('/servers/${suggestion.serverCode}/suggestions/${suggestion.id}/comments', {
        'text': text.trim(),
      }),
      api.SuggestionCommentResponse.fromJson,
      api.SuggestionCommentResponse.requiredKeys,
    ),
  );

  @override
  Future<void> removeComment(Suggestion suggestion, SuggestionComment comment) async {
    await _delete(
      '/servers/${suggestion.serverCode}/suggestions/${suggestion.id}/comments/${comment.id}',
    );
  }

  @override
  Future<Suggestion> confirmFixed(Suggestion suggestion) async {
    final code = suggestion.serverCode;
    final confirmed = _parseSuggestion(
      code,
      await _post('/servers/$code/suggestions/${suggestion.id}/fixed'),
    );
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
  Future<Sketch> drawingSketch(String id) async =>
      _sketches[id] ??= await _sketch(id, () => _getRetrying('/manage/characters/$id/sketch'));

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
          for (final player in server.players)
            (position: player.position, name: player.name, joined: player.joined),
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
    final sent = _read(
      'gift response',
      json,
      api.GiftSent.fromJson,
      api.GiftSent.requiredKeys,
    ).recipients;
    // You may be one of them.
    if (_phase == GamePhase.daily) await refreshDay();
    return sent;
  }
}

SetupHintEntry _setupHintEntry(api.SetupHintItem entry) => SetupHintEntry(
  id: entry.id,
  prompt: _setupPrompt(entry.prompt.toJson()),
  text: entry.text,
  createdAt: entry.createdAt,
);

SetupPrompt _setupPrompt(String name) =>
    SetupPrompt.values.asNameMap()[name] ?? (throw FormatException('Unknown prompt $name.'));

Suggestion _suggestion(String serverCode, api.SuggestionResponse suggestion) => Suggestion(
  id: suggestion.id,
  serverCode: serverCode,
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
  comments: suggestion.comments,
);

SuggestionComment _comment(api.SuggestionCommentResponse comment) => SuggestionComment(
  id: comment.id,
  author: comment.author,
  text: comment.text,
  createdAt: comment.createdAt,
  yours: comment.yours,
  removable: comment.removable,
  byAdmin: comment.byAdmin,
  reportable: comment.reportable,
);

Suggestion _parseSuggestion(String serverCode, Object? json) => _suggestion(
  serverCode,
  _read('suggestion', json, api.SuggestionResponse.fromJson, api.SuggestionResponse.requiredKeys),
);
