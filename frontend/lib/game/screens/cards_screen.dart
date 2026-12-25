import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/models.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../tutorials.dart';
import '../widgets/collectible_card.dart';
import '../widgets/tutorial_dialog.dart';
import 'album_detail_screen.dart';
import 'trade_offer_screen.dart';
import 'trades_screen.dart';

/// The card album (`docs/concept/trading-post.md`): every card of every
/// week that reached the Trading Post, its crowned heroes and the setup
/// drawings, each with its number (`#season-number`), by day, the newest
/// first or the oldest. The ones you have show with their drawing, the
/// others as blanks with their number, name and type; tapping a blank card
/// opens a trade for it (`TradeOfferScreen`), and shows how many players
/// have it. With [onPick], it picks
/// the card a trade wants: any card, had or not. A day whose every card and
/// crowned hero you have can be sleeved from below its header (`sleeveDay`).
/// It filters by who a card portrays and who drew it ([AlbumFilter]); the
/// details then step through the matching ones only. Its search finds cards
/// by their title among those; opening one steps through all of them again,
/// and coming back ends the search, at the card last looked at.
class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, required this.controller, this.onPick});

  final GameSession controller;

  /// Picks a card ([AlbumKind.card]) for a trade, in place of opening its
  /// details; the crowned heroes and setup drawings don't trade.
  final Future<void> Function(BuildContext context, AlbumEntry entry)? onPick;

  /// The title while picking.
  static const pickTitle = 'Pick the card you want';

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  List<AlbumEntry>? _album;
  bool _loading = true;
  bool _newestFirst = true;
  AlbumFilter _filter = const AlbumFilter();
  final _scroll = ScrollController();

  /// Whether the search field is open, and what's typed in it.
  bool _searching = false;
  final _search = TextEditingController();

  /// Where each day's header and its cards' grid start in the list, as last
  /// laid out, and how many columns the grids have.
  List<(AlbumDay, double, double)> _offsets = const [];
  int _columns = 1;

  // The list's layout, fixed or measured so where a day starts can be
  // worked out without building it: the summary and each day's header (as
  // high as their lines, with their padding), the grid.
  static const _summaryPadding = 16.0;
  static const _headerPadding = 16.0 + 8;
  static const _minHeaderHeight = 32.0;

  /// Between a header's title and its count.
  static const _headerGap = 8.0;

  /// The row below a day's header with its sleeve button or seal
  /// ([_dayBadge]), when it has one.
  static const _badgeHeight = 36.0;
  static const _tileExtent = 240.0;
  static const _maxTileWidth = 170.0;
  static const _spacing = 12.0;
  static const _padding = 16.0;

  /// Room on the right for the [TimelineScrubber].
  static const _rightPadding = 24.0;

  @override
  void initState() {
    super.initState();
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Sleeves [day] once you confirm: says which of your trades it
  /// withdraws (those whose card is your last copy of one of its cards).
  Future<void> _sleeve(AlbumDay day) async {
    final c = widget.controller;
    final board = await runGameQuery(context, c.trades);
    if (!mounted || board == null) return;
    final withdrawn = day.tradesWithdrawn(board);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sleeve day ${day.day}?'),
        content: Text(
          [
            [
              'You have all ${day.cards.length} of its cards',
              if (day.heroes.isNotEmpty) ' and its crowned heroes',
              '. Sleeving keeps a copy of each card yours for good, '
                  'for ${TradingPost.sleeveStars} stars.',
            ].join(),
            'Sleeved cards no longer trade or go in an army: only their duplicates do. '
                "You can't take them out of their sleeve.",
            if (withdrawn == 1)
              'Your only copy of one of them is up in a trade: that trade is withdrawn.'
            else if (withdrawn > 1)
              'Your only copies of $withdrawn of them are up in trades: those trades are withdrawn.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('sleeve-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Sleeve for ${TradingPost.sleeveStars} ★'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final sleeved = await runGameQuery(context, () => c.sleeveDay(day.day), sends: true);
    if (sleeved == null || !mounted) return;
    setState(() => _album = sleeved.album);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            [
              'Day ${day.day} sleeved: +${sleeved.stars} ★.',
              if (sleeved.withdrawn > 0)
                sleeved.withdrawn == 1
                    ? 'A trade was withdrawn.'
                    : '${sleeved.withdrawn} trades were withdrawn.',
            ].join(' '),
          ),
        ),
      );
  }

  /// The row below a day's header: its button to sleeve it once complete,
  /// or its seal once sleeved; null for none.
  Widget? _dayBadge(AlbumDay day) {
    if (day.season == 0 || widget.onPick != null) return null;
    if (day.sleeved) {
      return Chip(
        key: ValueKey('day-sleeved-${day.day}'),
        avatar: const Icon(Icons.verified_rounded, size: 16, color: CardSleeve.shine),
        label: const Text('Sleeved'),
        labelStyle: const TextStyle(color: CardSleeve.shine, fontSize: 12),
        backgroundColor: CardSleeve.seal,
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      );
    }
    if (!day.complete && widget.controller.isMockup) {
      return OutlinedButton(
        key: ValueKey('mockup-complete-${day.day}'),
        onPressed: () async {
          await runGameAction(context, () => widget.controller.mockupCompleteDay(day.day));
          await _load();
        },
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 30),
        ),
        child: const Text('Mockup: complete'),
      );
    }
    if (!day.sleevable) return null;
    return FilledButton.tonalIcon(
      key: ValueKey('sleeve-day-${day.day}'),
      onPressed: () => _sleeve(day),
      icon: const Icon(Icons.verified_outlined, size: 16),
      label: Text('Sleeve +${TradingPost.sleeveStars} ★'),
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(0, 30),
      ),
    );
  }

  /// Whether a tapped blank's trade is opening, so a double tap opens one.
  bool _trading = false;

  /// Puts up a trade for [wanted], a card you don't have, then comes back
  /// here.
  Future<void> _trade(AlbumEntry wanted) async {
    if (_trading) return;
    _trading = true;
    try {
      final c = widget.controller;
      await showTutorialOnce(context, c, Tutorial.trading);
      if (!mounted) return;
      final board = await runGameQuery(context, c.trades);
      if (!mounted || board == null) return;
      final sent = await Navigator.of(context).push(
        MaterialPageRoute<TradeBoard>(
          builder: (_) => TradeOfferScreen(controller: c, board: board, wanted: wanted),
        ),
      );
      if (!mounted || sent == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Your trade for ${wanted.title} is up.'),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(label: 'See trades', onPressed: _openTrades),
          ),
        );
    } finally {
      _trading = false;
    }
  }

  Future<void> _openTrades() async {
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => TradesScreen(controller: widget.controller)));
    // Your cards changed with the trades you made.
    if (mounted) await _load();
  }

  Future<void> _load() async {
    final album = await runGameQuery(context, widget.controller.cardAlbum);
    if (!mounted) return;
    setState(() {
      _album = album ?? _album;
      _loading = false;
    });
  }

  String _header(AlbumDay day) {
    if (day.season == 0) return 'Season 0 · Setup drawings';
    return [
      'Season ${day.season}',
      'Week ${widget.controller.weekOf(day.week)}',
      'Day ${day.day}',
      // Breaks lines before the theme, not within it.
      if (day.theme case final theme?) theme.label.replaceAll(' ', '\u00A0'),
    ].join(' · ');
  }

  /// How many of the day's cards you have: "3/12".
  static String _count(AlbumDay day) =>
      '${day.shown.where((e) => e.owned).length}/${day.shown.length}';

  /// How high [day]'s header is in [width], without its padding: its title
  /// wraps beside its count.
  double _headerHeight(
    BuildContext context,
    AlbumDay day,
    double width,
    TextStyle titleStyle,
    TextStyle countStyle,
  ) {
    final count = _sizeOf(context, _count(day), countStyle, width).width;
    final title = _sizeOf(context, _header(day), titleStyle, width - count - _headerGap);
    return max(_minHeaderHeight, title.height);
  }

  /// How many columns the grids have in a list [width] wide, as
  /// `SliverGridDelegateWithMaxCrossAxisExtent` lays them out.
  static int _columnsIn(double width) =>
      max(1, ((width - _padding - _rightPadding) / (_maxTileWidth + _spacing)).ceil());

  /// Where each of [days] starts in a list with [columns], and the grid with
  /// its cards.
  /// The summary above them is [summaryHeight] high, and each day's header
  /// [headerHeight], without its padding.
  /// [badged] says which days have a row below their header ([_dayBadge]).
  static List<(AlbumDay, double, double)> offsetsOf(
    List<AlbumDay> days,
    int columns, {
    required double summaryHeight,
    required double Function(AlbumDay day) headerHeight,
    bool Function(AlbumDay day)? badged,
  }) {
    var offset = _summaryPadding + summaryHeight;
    final offsets = <(AlbumDay, double, double)>[];
    for (final day in days) {
      final grid =
          offset +
          _headerPadding +
          headerHeight(day) +
          (badged?.call(day) ?? false ? _badgeHeight : 0);
      offsets.add((day, offset, grid));
      final rows = (day.shown.length / columns).ceil();
      offset = grid + rows * _tileExtent + max(0, rows - 1) * _spacing;
    }
    return offsets;
  }

  /// How large [text] is, wrapped to [width].
  static Size _sizeOf(BuildContext context, String text, TextStyle style, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: max(0, width));
    final size = painter.size;
    painter.dispose();
    return size;
  }

  /// Scrolls to [day]'s header.
  void _jumpTo(AlbumDay day) {
    final offset = _offsets
        .where((o) => o.$1.season == day.season && o.$1.day == day.day)
        .firstOrNull
        ?.$2;
    if (offset == null || !_scroll.hasClients) return;
    _scroll.animateTo(
      min(offset, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
  }

  /// Shows [entry] at the top of the list, below its day's header if it's in
  /// the first row.
  void _showEntry(AlbumEntry entry) {
    if (!_scroll.hasClients) return;
    for (final (day, start, grid) in _offsets) {
      final index = day.shown.indexOf(entry);
      if (index < 0) continue;
      final row = index ~/ _columns;
      final offset = row == 0 ? start : grid + row * (_tileExtent + _spacing) - _spacing;
      _scroll.jumpTo(min(offset, _scroll.position.maxScrollExtent));
      return;
    }
  }

  /// The day shown at the top of the list.
  AlbumDay? _dayAt(double offset) {
    AlbumDay? shown;
    for (final (day, start, _) in _offsets) {
      if (start > offset + 1) break;
      shown = day;
    }
    return shown ?? _offsets.firstOrNull?.$1;
  }

  /// The sheet to jump to a season, a week or one of its days.
  Future<void> _showJumpTo(List<AlbumDay> days) async {
    final day = await showModalBottomSheet<AlbumDay>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => JumpToSheet(
        days: days,
        current: _scroll.hasClients ? _dayAt(_scroll.offset) : null,
        weekOf: widget.controller.weekOf,
      ),
    );
    if (day != null) _jumpTo(day);
  }

  /// Filters the album, back at its top.
  void _setFilter(AlbumFilter filter) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _filter = filter);
  }

  /// Shows what the search finds, from the top.
  void _onSearch(String _) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {});
  }

  void _closeSearch() => setState(() {
    _searching = false;
    _search.clear();
  });

  Future<void> _showFilter() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => AlbumFilterSheet(
      players: widget.controller.server.players,
      initial: _filter,
      onChanged: _setFilter,
    ),
  );

  /// The filters that are on, each removed with a tap.
  Widget _filterChips() => Padding(
    padding: const EdgeInsets.fromLTRB(_padding, 8, _padding, 0),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        if (_filter.subject case final subject?)
          InputChip(
            label: Text('Drawing of $subject'),
            onPressed: () => _setFilter(_filter.withSubject(null)),
            onDeleted: () => _setFilter(_filter.withSubject(null)),
          ),
        if (_filter.artist case final artist?)
          InputChip(
            label: Text('Drawn by $artist'),
            onPressed: () => _setFilter(_filter.withArtist(null)),
            onDeleted: () => _setFilter(_filter.withArtist(null)),
          ),
      ],
    ),
  );

  Widget _noMatch() {
    final search = _search.text.trim();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              search.isEmpty
                  ? 'No cards match this filter.'
                  : 'No card has “$search” in its title'
                        '${_filter.isEmpty ? '' : ' and matches this filter'}.',
              textAlign: TextAlign.center,
            ),
            if (!_filter.isEmpty)
              FilledButton.tonal(
                onPressed: () => _setFilter(const AlbumFilter()),
                child: const Text('Clear filter'),
              ),
          ],
        ),
      ),
    );
  }

  /// Opens [entry]'s details, to step from through all the ones that match
  /// the filter, whatever the search. Coming back ends the search, at the
  /// card last looked at.
  Future<void> _open(AlbumEntry entry) async {
    final entries = [
      for (final day in AlbumDay.group(_album!, newestFirst: _newestFirst, filter: _filter))
        for (final e in day.shown)
          if (e.opens) e,
    ];
    var shown = entry;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumDetailScreen(
          entries: entries,
          initial: max(0, entries.indexOf(entry)),
          weekOf: widget.controller.weekOf,
          onShown: (entry) => shown = entry,
        ),
      ),
    );
    if (!mounted || !_searching) return;
    _closeSearch();
    // Once the whole album is laid out again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showEntry(shown);
    });
  }

  /// The field to search the album, in place of its title.
  Widget _searchField() => TextField(
    key: const ValueKey('album-search'),
    controller: _search,
    autofocus: true,
    textInputAction: TextInputAction.search,
    onChanged: _onSearch,
    decoration: const InputDecoration(hintText: 'Search by title', border: InputBorder.none),
  );

  /// The title; while picking, on two lines where the buttons leave little
  /// room, smaller where that's still too long.
  Widget _title(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      widget.onPick == null
          ? 'Cards'
          : MediaQuery.sizeOf(context).width < 520
          ? CardsScreen.pickTitle.replaceFirst('card ', 'card\n')
          : CardsScreen.pickTitle,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final album = _album;
    final text = Theme.of(context).textTheme;
    final seasons = <int, (int, int)>{};
    final search = _search.text;
    final matching = [
      ...?album?.where((entry) => _filter.matches(entry) && entry.titleMatches(search)),
    ];
    for (final entry in matching) {
      final (owned, all) = seasons[entry.season] ?? (0, 0);
      seasons[entry.season] = (owned + (entry.owned ? 1 : 0), all + 1);
    }
    final summaryStyle = DefaultTextStyle.of(context).style.merge(text.bodyMedium);
    final titleStyle = DefaultTextStyle.of(context).style.merge(text.titleMedium);
    final countStyle = DefaultTextStyle.of(context).style.merge(text.labelLarge);
    final summary = [
      'Collected ${matching.where((e) => e.owned).length} of ${matching.length}',
      // Breaks lines between the seasons, not within one.
      for (final MapEntry(key: season, value: (owned, all)) in seasons.entries)
        'Season $season: $owned of $all'.replaceAll(' ', '\u00A0'),
    ].join(' · ');
    final days = album == null
        ? const <AlbumDay>[]
        : AlbumDay.group(album, newestFirst: _newestFirst, filter: _filter, search: search);
    final scaffold = Scaffold(
      appBar: AppBar(
        leading: _searching
            ? IconButton(
                icon: const BackButtonIcon(),
                tooltip: 'Close search',
                onPressed: _closeSearch,
              )
            : null,
        title: _searching ? _searchField() : _title(context),
        actions: [
          if (_searching && search.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close_rounded),
              tooltip: 'Clear search',
              onPressed: () {
                _search.clear();
                _onSearch('');
              },
            ),
          if (!_searching && album != null && album.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.search_rounded),
              tooltip: 'Search',
              onPressed: () => setState(() => _searching = true),
            ),
          if (album != null && album.isNotEmpty)
            IconButton(
              icon: Badge(
                isLabelVisible: !_filter.isEmpty,
                child: const Icon(Icons.filter_list_rounded),
              ),
              tooltip: 'Filter',
              onPressed: _showFilter,
            ),
          if (!_searching && days.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.calendar_month_rounded),
              tooltip: 'Jump to',
              onPressed: () => _showJumpTo(days),
            ),
          if (!_searching)
            IconButton(
              icon: Icon(_newestFirst ? Icons.arrow_downward : Icons.arrow_upward),
              tooltip: _newestFirst ? 'Newest first' : 'Oldest first',
              onPressed: () => setState(() => _newestFirst = !_newestFirst),
            ),
        ],
      ),
      body: _loading && album == null
          ? const Center(child: CircularProgressIndicator())
          : album == null || album.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No cards yet. Open a pack at the Trading Post every day: its cards show here.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_filter.isEmpty) _filterChips(),
                Expanded(
                  child: days.isEmpty
                      ? _noMatch()
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth - _padding - _rightPadding;
                            double headerHeight(AlbumDay day) =>
                                _headerHeight(context, day, width, titleStyle, countStyle);
                            _columns = _columnsIn(constraints.maxWidth);
                            _offsets = offsetsOf(
                              days,
                              _columns,
                              summaryHeight: _sizeOf(context, summary, summaryStyle, width).height,
                              headerHeight: headerHeight,
                              badged: (day) => _dayBadge(day) != null,
                            );
                            return Stack(
                              children: [
                                ScrollConfiguration(
                                  behavior: ScrollConfiguration.of(
                                    context,
                                  ).copyWith(scrollbars: false),
                                  child: CustomScrollView(
                                    controller: _scroll,
                                    // Out of the way of what the search finds.
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior.onDrag,
                                    slivers: [
                                      SliverPadding(
                                        padding: const EdgeInsets.fromLTRB(
                                          _padding,
                                          16,
                                          _rightPadding,
                                          0,
                                        ),
                                        sliver: SliverToBoxAdapter(
                                          child: Text(summary, style: summaryStyle),
                                        ),
                                      ),
                                      for (final day in days) ...[
                                        SliverPadding(
                                          padding: const EdgeInsets.fromLTRB(
                                            _padding,
                                            16,
                                            _rightPadding,
                                            8,
                                          ),
                                          sliver: SliverToBoxAdapter(
                                            child: SizedBox(
                                              height: headerHeight(day),
                                              child: Row(
                                                spacing: _headerGap,
                                                children: [
                                                  Expanded(
                                                    child: Text(_header(day), style: titleStyle),
                                                  ),
                                                  Text(_count(day), style: countStyle),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Below the header, so it stays readable.
                                        if (_dayBadge(day) case final badge?)
                                          SliverPadding(
                                            padding: const EdgeInsets.fromLTRB(
                                              _padding,
                                              0,
                                              _rightPadding,
                                              0,
                                            ),
                                            sliver: SliverToBoxAdapter(
                                              child: SizedBox(
                                                height: _badgeHeight,
                                                child: Align(
                                                  alignment: Alignment.topLeft,
                                                  child: badge,
                                                ),
                                              ),
                                            ),
                                          ),
                                        SliverPadding(
                                          padding: const EdgeInsets.fromLTRB(
                                            _padding,
                                            0,
                                            _rightPadding,
                                            0,
                                          ),
                                          sliver: SliverGrid.builder(
                                            gridDelegate:
                                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                                  maxCrossAxisExtent: _maxTileWidth,
                                                  // Room for a card at its widest.
                                                  mainAxisExtent: _tileExtent,
                                                  crossAxisSpacing: _spacing,
                                                  mainAxisSpacing: _spacing,
                                                ),
                                            itemCount: day.shown.length,
                                            itemBuilder: (context, index) {
                                              final entry = day.shown[index];
                                              final tile = AlbumTile(
                                                key: ValueKey('album-${entry.id}'),
                                                entry: entry,
                                                week: widget.controller.weekOf(entry.week),
                                                forTrade:
                                                    entry.kind == AlbumKind.card &&
                                                    (widget.onPick != null || !entry.owned),
                                                onTap: switch (widget.onPick) {
                                                  final pick? when entry.kind == AlbumKind.card =>
                                                    () => pick(context, entry),
                                                  null when entry.opens => () => _open(entry),
                                                  null
                                                      when !entry.owned &&
                                                          entry.kind == AlbumKind.card =>
                                                    () => _trade(entry),
                                                  _ => null,
                                                },
                                              );
                                              // Only cards trade.
                                              return widget.onPick != null &&
                                                      entry.kind != AlbumKind.card
                                                  ? Opacity(opacity: 0.35, child: tile)
                                                  : tile;
                                            },
                                          ),
                                        ),
                                      ],
                                      const SliverToBoxAdapter(child: SizedBox(height: 16)),
                                    ],
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  bottom: 0,
                                  right: 0,
                                  child: TimelineScrubber(
                                    controller: _scroll,
                                    labelAt: (offset) => switch (_dayAt(offset)) {
                                      final day? => _header(day),
                                      null => '',
                                    },
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
    );
    // Going back closes the search first.
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: scaffold,
    );
  }
}

/// The sheet to filter the album by who a card portrays and who drew it,
/// each one of the [players] or anyone. The album follows each choice at
/// once ([onChanged]).
class AlbumFilterSheet extends StatefulWidget {
  const AlbumFilterSheet({
    super.key,
    required this.players,
    required this.initial,
    required this.onChanged,
  });

  final List<Player> players;
  final AlbumFilter initial;
  final ValueChanged<AlbumFilter> onChanged;

  @override
  State<AlbumFilterSheet> createState() => _AlbumFilterSheetState();
}

class _AlbumFilterSheetState extends State<AlbumFilterSheet> {
  late AlbumFilter _filter = widget.initial;

  void _set(AlbumFilter filter) {
    setState(() => _filter = filter);
    widget.onChanged(filter);
  }

  Widget _choices(String name, String? chosen, ValueChanged<String?> onChosen) => Wrap(
    key: ValueKey('filter-$name'),
    spacing: 8,
    runSpacing: 4,
    children: [
      ChoiceChip(
        label: const Text('Anyone'),
        selected: chosen == null,
        onSelected: (_) => onChosen(null),
      ),
      for (final player in widget.players)
        ChoiceChip(
          label: Text(player.isYou ? '${player.name} (you)' : player.name),
          selected: chosen == player.name,
          onSelected: (_) => onChosen(player.name),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Filter', style: text.titleLarge),
            const SizedBox(height: 12),
            Text('Drawing of', style: text.labelLarge),
            const SizedBox(height: 4),
            _choices('subject', _filter.subject, (name) => _set(_filter.withSubject(name))),
            const SizedBox(height: 12),
            Text('Drawn by', style: text.labelLarge),
            const SizedBox(height: 4),
            _choices('artist', _filter.artist, (name) => _set(_filter.withArtist(name))),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sheet to jump to a part of the album: its seasons as a segmented
/// row, the chosen season's weeks as chips, and the chosen week's days,
/// each with its day number and theme. A day, or **Go to week N**, pops
/// with the day to scroll to (a week's first, in the album's order).
class JumpToSheet extends StatefulWidget {
  const JumpToSheet({super.key, required this.days, required this.current, required this.weekOf});

  /// The album's days, in its order.
  final List<AlbumDay> days;

  /// The day shown at the top, to start from.
  final AlbumDay? current;
  final int Function(int day) weekOf;

  @override
  State<JumpToSheet> createState() => _JumpToSheetState();
}

class _JumpToSheetState extends State<JumpToSheet> {
  late int _season = widget.current?.season ?? widget.days.first.season;
  late int? _week = widget.current?.week;

  List<int> get _seasons => {for (final d in widget.days) d.season}.toList()..sort();

  List<int> _weeks(int season) => {
    for (final d in widget.days)
      if (d.season == season) d.week,
  }.toList()..sort();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final weeks = _weeks(_season);
    final week = weeks.contains(_week) ? _week : null;
    final days = [
      for (final d in widget.days)
        if (d.season == _season && (_season == 0 || d.week == week)) d,
    ]..sort((a, b) => a.day.compareTo(b.day));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Jump to', style: text.titleLarge),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<int>(
                segments: [
                  for (final season in _seasons)
                    ButtonSegment(value: season, label: Text('Season $season')),
                ],
                selected: {_season},
                showSelectedIcon: false,
                onSelectionChanged: (selected) => setState(() {
                  _season = selected.single;
                  _week = null;
                }),
              ),
            ),
            if (_season != 0) ...[
              const SizedBox(height: 12),
              Text('Weeks', style: text.labelLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final w in weeks)
                    ChoiceChip(
                      label: Text('Week ${widget.weekOf(w)}'),
                      selected: w == week,
                      onSelected: (_) => setState(() => _week = w),
                    ),
                ],
              ),
            ],
            if (days.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Days', style: text.labelLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final d in days)
                    ActionChip(
                      label: Text(
                        d.season == 0
                            ? 'Setup drawings'
                            : [
                                'Day ${d.day}',
                                if (d.theme case final theme?) theme.label,
                              ].join(' · '),
                      ),
                      onPressed: () => Navigator.of(context).pop(d),
                    ),
                ],
              ),
              if (_season != 0) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  // The week's first day in the album's order.
                  onPressed: () => Navigator.of(
                    context,
                  ).pop(widget.days.firstWhere((d) => d.season == _season && d.week == week)),
                  child: Text('Go to week ${widget.weekOf(week!)}'),
                ),
              ],
            ] else if (_season != 0) ...[
              const SizedBox(height: 12),
              Text('Pick a week to see its days.', style: text.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

/// A thumb on the right edge to drag through the album, like a photo
/// timeline: while it's dragged, a bubble beside it says where you are
/// ([labelAt] the list's offset).
class TimelineScrubber extends StatefulWidget {
  const TimelineScrubber({super.key, required this.controller, required this.labelAt});

  final ScrollController controller;
  final String Function(double offset) labelAt;

  @override
  State<TimelineScrubber> createState() => _TimelineScrubberState();
}

class _TimelineScrubberState extends State<TimelineScrubber> {
  bool _dragging = false;
  static const _thumbHeight = 48.0;

  /// Where the drag started: the finger's y on screen and the thumb's top.
  double _startY = 0;
  double _startTop = 0;

  /// Moves the thumb with the finger, one for one: its top follows how far
  /// the finger moved since the drag started, and the list follows the
  /// thumb.
  void _drag(double y, double height) {
    final position = widget.controller.position;
    final top = (_startTop + y - _startY).clamp(0.0, height - _thumbHeight);
    widget.controller.jumpTo(top / (height - _thumbHeight) * position.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            if (!widget.controller.hasClients || widget.controller.position.maxScrollExtent <= 0) {
              return const SizedBox(width: 24);
            }
            final position = widget.controller.position;
            final top =
                (position.pixels / position.maxScrollExtent).clamp(0.0, 1.0) *
                (height - _thumbHeight);
            return SizedBox(
              width: _dragging ? 320 : 24,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    right: 0,
                    top: top,
                    width: 24,
                    height: _thumbHeight,
                    child: Semantics(
                      label: 'Drag to scroll through the album',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: (details) => setState(() {
                          _dragging = true;
                          _startY = details.globalPosition.dy;
                          _startTop = top;
                        }),
                        onVerticalDragUpdate: (details) => _drag(details.globalPosition.dy, height),
                        onVerticalDragEnd: (_) => setState(() => _dragging = false),
                        onVerticalDragCancel: () => setState(() => _dragging = false),
                        child: Center(
                          child: Container(
                            width: 8,
                            height: _thumbHeight,
                            decoration: BoxDecoration(
                              color: _dragging ? colors.primary : colors.outline,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_dragging)
                    Positioned(
                      right: 32,
                      top: top + _thumbHeight / 2 - 18,
                      child: Material(
                        color: colors.primaryContainer,
                        elevation: 2,
                        borderRadius: BorderRadius.circular(18),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text(
                            widget.labelAt(position.pixels),
                            style: TextStyle(color: colors.onPrimaryContainer),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// An album entry: the card, crowned hero or setup drawing if you have
/// it, as a reduced collectible card, or a blank with its number, name and
/// type.
class AlbumTile extends StatelessWidget {
  const AlbumTile({
    super.key,
    required this.entry,
    required this.week,
    this.forTrade = false,
    this.onTap,
  });

  final AlbumEntry entry;

  /// Shown to trade for it: with how many players have it.
  final bool forTrade;

  /// Opens its details, or a trade for a blank card; null for neither.
  final VoidCallback? onTap;

  /// Its week number.
  final int week;

  @override
  Widget build(BuildContext context) {
    final holders = forTrade ? entry.holders : null;
    final tile = switch (entry.card) {
      null => _Blank(entry: entry, trades: onTap != null, holders: holders),
      final card => Center(
        child: Stack(
          children: [
            CollectibleCardTile(
              face: CardFace.ofEntry(entry, card, week: week),
              copies: entry.copies,
            ),
            if (holders != null)
              Positioned(
                left: 0,
                right: 0,
                // Over the drawing, clear of the number and stars.
                bottom: 48,
                child: Center(child: _Holders(holders)),
              ),
          ],
        ),
      ),
    };
    return switch (onTap) {
      null => tile,
      final onTap => Semantics(
        button: true,
        label: [
          entry.owned && !forTrade ? 'Show ${entry.label} in full' : 'Trade for ${entry.label}',
          if (forTrade) ?entry.holdersText,
        ].join(' · '),
        child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: tile),
      ),
    };
  }
}

/// A card you don't have yet: only its number and name, who drew it, its
/// type and a card's stars, with a trade icon if tapping it [trades], and how
/// many players have it ([holders]), if given.
class _Blank extends StatelessWidget {
  const _Blank({required this.entry, this.trades = false, this.holders});

  final AlbumEntry entry;
  final bool trades;
  final int? holders;

  /// Its frame once you have it, for its type's colours.
  CardFrame get _frame => switch (entry.kind) {
    AlbumKind.card => CardFrame.of(entry.cardRarity ?? CardRarity.dud),
    _ => CardFrame.ofRarity(entry.rarity ?? Rarity.basic),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.colorScheme.onSurface.withValues(alpha: 0.5);
    final frame = _frame;
    final stars = entry.kind == AlbumKind.card ? entry.stars : null;
    final blank = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: faint, width: 1.5),
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(entry.label, style: theme.textTheme.headlineSmall?.copyWith(color: faint)),
            const SizedBox(height: 8),
            // Its title gives way first where the tile is short.
            Flexible(
              child: Text(
                entry.title,
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (entry.subject case final subject?)
              Text(
                subject,
                style: theme.textTheme.labelSmall?.copyWith(color: faint),
                textAlign: TextAlign.center,
              ),
            if (entry.artist case final artist?)
              Text(
                'by $artist',
                key: const ValueKey('blank-artist'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: faint,
                  fontStyle: FontStyle.italic,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            const SizedBox(height: 6),
            // Its type, and a card's stars, to know what to give for it in a
            // trade.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    key: const ValueKey('blank-type'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: frame.colors[1],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      AlbumDetails.typeText(entry),
                      style: theme.textTheme.labelMedium?.copyWith(color: frame.ink),
                    ),
                  ),
                  if (stars != null) ...[
                    const SizedBox(width: 6),
                    Semantics(
                      label: '$stars stars',
                      child: ExcludeSemantics(
                        child: Row(
                          key: const ValueKey('blank-stars'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded, size: 16, color: AppPalette.star),
                            const SizedBox(width: 2),
                            Text('$stars', style: theme.textTheme.titleSmall),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!trades && holders == null) return blank;
    return Stack(
      fit: StackFit.expand,
      children: [
        blank,
        if (holders case final holders?) Positioned(top: 6, left: 6, child: _Holders(holders)),
        if (trades)
          Positioned(
            top: 8,
            right: 8,
            child: Icon(Icons.swap_horiz_rounded, size: 18, color: theme.colorScheme.primary),
          ),
      ],
    );
  }
}

/// How many other players have a card to trade, in short; its tile says it
/// in full to screen readers.
class _Holders extends StatelessWidget {
  const _Holders(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface.withValues(alpha: count == 0 ? 0.6 : 1);
    return ExcludeSemantics(
      child: Container(
        key: const ValueKey('tile-holders'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.people_alt_rounded, size: 14, color: ink),
            const SizedBox(width: 4),
            Text('$count', style: theme.textTheme.labelMedium?.copyWith(color: ink)),
          ],
        ),
      ),
    );
  }
}
