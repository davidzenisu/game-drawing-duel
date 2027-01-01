import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'rules/campaign.dart';
import 'rules/christmas.dart';
import 'rules/content.dart';
import 'rules/achievements.dart';
import 'rules/daily_loop.dart';
import 'rules/gacha.dart';
import 'rules/models.dart';
import 'rules/moderation.dart';
import 'rules/progress.dart';
import 'rules/season_recap.dart';
import 'rules/seasons.dart';
import 'rules/setup_plan.dart';
import 'rules/themes.dart';
import 'rules/trading_post.dart';
import 'rules/upgrades.dart';

enum GamePhase {
  /// Restoring a previous sign-in.
  loading,

  /// Loading the player failed, e.g. offline: see [GameSession.loadProblem].
  loadFailed,
  signIn,
  signup,

  /// Signed up, but the terms of use are new or changed: see
  /// [GameSession.acceptTerms].
  terms,
  server,
  lobby,
  setup,
  daily,
}

class ServerSession {
  ServerSession({
    required this.code,
    required this.players,
    required this.isAdmin,
    required this.joined,
    this.isTest = false,
    this.isSpeed = false,
    this.setupEndsAt,
    Set<String>? setupDone,
  }) : setupDone = setupDone ?? {};

  final String code;
  final List<Player> players;
  final bool isAdmin;

  /// A test session: starts without everyone, uses [SetupPlan.testPrompts]
  /// and lets the day be advanced on demand.
  final bool isTest;

  /// A speed mode session: a one-off on timers, see [SpeedMode].
  final bool isSpeed;

  /// Speed mode: when the setup launches at the latest, once it started.
  final DateTime? setupEndsAt;

  /// Ids of the players that already joined the server.
  final Set<String> joined;

  /// Ids of the players that finished their setup drawings.
  final Set<String> setupDone;

  bool get everyoneJoined => joined.length == players.length;

  /// The admin starts the setup for everyone: in regular servers once
  /// everyone joined, in test sessions any time.
  bool get canStart => isAdmin && (everyoneJoined || isTest);

  /// Who draws during the setup: everyone, or in a test session only the
  /// players who joined.
  List<Player> get artists => isTest
      ? [
          for (final p in players)
            if (joined.contains(p.id)) p,
        ]
      : players;
}

/// Where one of [GameSession.myServers] stands.
enum ServerPhase {
  lobby(label: 'Lobby'),
  setup(label: 'Setup'),
  running(label: 'Running'),
  finished(label: 'Finished'),
  cancelled(label: 'Cancelled');

  const ServerPhase({required this.label});

  final String label;
}

/// One of the servers you're on, to switch to ([GameSession.switchServer]).
class ServerSummary {
  const ServerSummary({
    required this.code,
    required this.phase,
    required this.playerCount,
    this.isSpeed = false,
    this.isTest = false,
    this.waitingOnYou = false,
  });

  final String code;
  final ServerPhase phase;
  final int playerCount;
  final bool isSpeed;
  final bool isTest;

  /// Whether the server waits on you: your setup drawings, or today's
  /// challenger title or drawing.
  final bool waitingOnYou;

  /// Whether it counts towards [SetupPlan.maxServers]: speed mode sessions
  /// and test sessions don't, nor cancelled servers.
  bool get counts => !isSpeed && !isTest && phase != ServerPhase.cancelled;
}

/// Another player secretly sent a hurry against your next challenger
/// drawing. Every hurry you receive counts.
/// It takes away `Hurries.cut` of the time left when it hits.
class HurryPlan {
  const HurryPlan({required this.by, required this.left, this.message});

  final String by;

  /// When the hurry hits: the drawing time left then (see `Hurries.hits`).
  final Duration left;

  /// The sender's short message, shown when it hits, if they added one.
  final String? message;
}

/// Pulls and stars an admin gave you outside the regular rewards, with a
/// message, or just a message. They count once you accept it
/// ([GameSession.acceptGift]); gifts don't expire.
class Gift {
  const Gift({
    required this.id,
    required this.message,
    required this.pulls,
    this.stars = 0,
    required this.sentAt,
  });

  final String id;
  final String message;
  final int pulls;
  final int stars;
  final DateTime sentAt;

  /// Neither pulls nor stars: just a message.
  bool get justMessage => pulls == 0 && stars == 0;
}

/// What a [Suggestion] is about.
enum SuggestionKind {
  idea(label: 'Idea'),
  bug(label: 'Bug');

  const SuggestionKind({required this.label});

  final String label;
}

/// Where a [Suggestion] stands: server admins set it (see
/// [GameSession.setSuggestionStatus]), but [done] is up to its author
/// ([GameSession.confirmFixed]).
enum SuggestionStatus {
  open(label: 'Open', apiName: 'open'),
  inProgress(label: 'In progress', apiName: 'in_progress'),
  inReview(label: 'In review', apiName: 'in_review'),
  rejected(label: 'Rejected', apiName: 'rejected'),
  done(label: 'Done', apiName: 'done');

  const SuggestionStatus({required this.label, required this.apiName});

  final String label;

  /// Its name in the backend's API.
  final String apiName;

  /// The statuses server admins can pick.
  static const settable = [open, inProgress, inReview, rejected];

  /// The ones the board shows unless you ask for all, and the ones that
  /// take new comments.
  bool get active => this == open || this == inProgress || this == inReview;

  static SuggestionStatus fromApi(String name) => values.firstWhere((s) => s.apiName == name);
}

/// An idea or a bug report on a server's feedback board
/// ([GameSession.suggestions]): its players and server admins see it, and its
/// players upvote it.
class Suggestion {
  const Suggestion({
    required this.id,
    required this.serverCode,
    required this.kind,
    required this.title,
    required this.description,
    required this.author,
    required this.createdAt,
    required this.votes,
    required this.voted,
    required this.yours,
    this.removable = false,
    this.status = SuggestionStatus.open,
    this.comments = 0,
  });

  final String id;

  /// The server whose board it's on.
  final String serverCode;
  final SuggestionKind kind;
  final String title;
  final String description;

  /// Who posted it: their name on the server.
  final String author;
  final DateTime createdAt;
  final int votes;

  /// Whether you upvoted it.
  final bool voted;

  /// Whether you posted it: you can't upvote your own.
  final bool yours;

  /// Whether you can remove it: your own, or any for server admins.
  final bool removable;

  /// Where it stands; open until a server admin sets it.
  final SuggestionStatus status;

  /// How many comments it has ([GameSession.suggestionComments]).
  final int comments;

  /// Whether you can confirm it's fixed: your own, in review.
  bool get confirmable => yours && status == SuggestionStatus.inReview;

  /// Whether it takes new comments: not once rejected or done.
  bool get commentable => status.active;

  /// The same suggestion, with [comments] comments.
  Suggestion withComments(int comments) => Suggestion(
    id: id,
    serverCode: serverCode,
    kind: kind,
    title: title,
    description: description,
    author: author,
    createdAt: createdAt,
    votes: votes,
    voted: voted,
    yours: yours,
    removable: removable,
    status: status,
    comments: comments,
  );

  /// The most a title and a description can hold, as the backend allows.
  static const maxTitleLength = 80;
  static const maxDescriptionLength = 2000;
}

/// A player's comment on a [Suggestion], to add to it. Never edited; its
/// author or a server admin removes it.
class SuggestionComment {
  const SuggestionComment({
    required this.id,
    required this.author,
    required this.text,
    required this.createdAt,
    required this.yours,
    this.removable = false,
    this.byAdmin = false,
    this.reportable = true,
  });

  final String id;

  /// Who wrote it: their name on the server, or the account's first name of
  /// a server admin who isn't on it.
  final String author;
  final String text;
  final DateTime createdAt;

  /// Whether you wrote it.
  final bool yours;

  /// Whether you can remove it: your own, or any for server admins.
  final bool removable;

  /// Whether a server admin wrote it ([GameSession.canManageServers]).
  final bool byAdmin;

  /// Whether you can report it: not your own, nor one of a server admin who
  /// isn't on the server.
  final bool reportable;

  /// The most a comment can hold, as the backend allows.
  static const maxLength = 500;
}

/// A server with its players, for server admins to pick: a gift's, a feedback
/// board's.
class GiftServer {
  const GiftServer({
    required this.code,
    required this.speed,
    required this.launched,
    required this.players,
  });

  final String code;
  final bool speed;
  final bool launched;

  /// Its seats in roster order: position, name, and whether someone joined.
  final List<({int position, String name, bool joined})> players;
}

/// A drawing of a server, for admins to look at ([GameSession.serverDrawings]):
/// an initial setup drawing (no [day]) or a day's challenger.
class AdminDrawing {
  const AdminDrawing({
    required this.id,
    required this.day,
    required this.date,
    required this.artist,
    required this.subject,
    required this.title,
    required this.rarity,
  });

  final String id;

  /// The day a challenger was drawn and the calendar day it was played on;
  /// both null for setup drawings.
  final int? day;
  final DateTime? date;
  final String artist;
  final String subject;
  final String title;
  final Rarity rarity;
}

/// Every drawing of a server with every detail the game has on it so far
/// ([GameSession.drawingExport]), for server admins to download: [json] as
/// the API sends it (`GET /manage/servers/{code}/drawings/export`).
class DrawingExport {
  const DrawingExport(this.json);

  final Map<String, Object?> json;

  String get code => json['code'] as String;

  /// The drawings, in the order of [GameSession.serverDrawings].
  List<Map<String, Object?>> get drawings => [
    for (final drawing in json['drawings'] as List) (drawing as Map).cast<String, Object?>(),
  ];
}

class PullOutcome {
  const PullOutcome({required this.card, required this.isNew, required this.copies});

  final CharacterCard card;
  final bool isNew;
  final int copies;
}

/// An action failed because the server rejected your sign-in. You stay
/// where you are; if it keeps happening, [signOut] and sign in again.
class SignInRejected implements Exception {
  const SignInRejected(this.message, {required this.signOut});

  final String message;

  /// Signs out, see [GameSession.signOut].
  final Future<void> Function() signOut;

  @override
  String toString() => message;
}

/// Everything the game screens need from a game, wherever it is played.
///
/// State is read synchronously and kept up to date through [notifyListeners].
/// Actions return futures so an implementation can talk to a server; they
/// complete with an error when an action is rejected.
abstract class GameSession extends ChangeNotifier {
  // State --------------------------------------------------------------------

  GamePhase get phase;

  /// Why signing in doesn't work right now, e.g. a missing configuration.
  String? get signInProblem;

  /// Why loading the player failed in [GamePhase.loadFailed], e.g. no
  /// connection. The sign-in itself is kept: [retryLoading] tries again.
  String? get loadProblem;

  /// Whether the installed app is too old for the game to go on. Once it is,
  /// it stays so until the app is updated.
  bool get updateNeeded => false;

  /// First name to prefill on signup, e.g. from the social login.
  String get suggestedFirstName;

  /// The signed-in player. Only available after signing up. On a server,
  /// your seat there, under the name it has on that server.
  Player get you;

  /// Your account's first name, the default for your name on new servers.
  /// Only available after signing up.
  String get accountName;

  /// The server you created or joined. Only available from the lobby on.
  ServerSession get server;

  /// Why you are back at creating or joining a server, e.g. because another
  /// player cancelled the server.
  String? get serverNotice;

  /// Every server you're on, newest first, the one you're on included; see
  /// [refreshMyServers].
  List<ServerSummary> get myServers => const [];

  /// Whether another of [myServers] than the one you're on waits on you.
  bool get otherServerWaiting =>
      myServers.any((s) => s.waitingOnYou && s.code != _currentServerCode);

  String? get _currentServerCode => switch (phase) {
    GamePhase.lobby || GamePhase.setup || GamePhase.daily => server.code,
    _ => null,
  };

  /// Whether you're on [SetupPlan.maxServers] regular servers already: you
  /// can only create or join speed mode sessions until one is cancelled.
  bool get atServerLimit => myServers.where((s) => s.counts).length >= SetupPlan.maxServers;

  /// The server you came from while creating or joining another one
  /// ([addServer]), or the one to go back to after one was cancelled: the
  /// create or join screen offers to go back to it ([switchServer]).
  String? get returnServerCode => null;

  /// Names to prefill when creating a server.
  List<String> get suggestedPlayerNames;

  /// Your drawings for the initial setup.
  List<DrawingAssignment> get assignments;

  CharacterCard? setupDrawing(DrawingAssignment assignment);

  /// All characters of the server, which the gacha pulls from.
  List<CharacterCard> get pool;

  /// Available gacha pulls.
  int get tickets;

  /// Your stars, the currency you collect: for writing a challenger title
  /// and drawing a challenger ([StarRewards]), and the victory stars of a
  /// fight you picked the fighters for and won ([FightSetup.victoryStars]).
  int get stars;

  /// The pulls a pull of [count] buys with stars: the ones you're short of.
  int pullsToBuy(int count) => count > tickets ? count - tickets : 0;

  /// Whether you have the pulls for a pull of [count], or the stars to top
  /// them up ([StarRewards.pullPrice] stars a pull).
  bool canAffordPull(int count) => stars >= pullsToBuy(count) * StarRewards.pullPrice;

  GachaStatus get gachaStatus;

  /// This week's rate-up characters' ids: the latest finale's weekly
  /// heroes. A pull landing on their
  /// rarity picks one of them [GachaMachine.rateUp] percent of the time.
  Set<String> get rateUp;

  /// Your roster, rarest first.
  List<OwnedCard> get collection;

  int get day;

  DailyTheme get theme;

  /// The theme of the challenger you choose today: the theme of the day it's
  /// fought, three days from now. Today's [theme] is the one of the
  /// challengers fought today.
  DailyTheme get promptTheme;

  /// The description to choose a person and write a title for today. A
  /// server uses every description once only; null once the theme's are
  /// used up ("NO PROMPT").
  String? get promptHint;

  /// Who you can choose for today's prompt: anyone but yourself.
  List<Player> get promptCandidates => [
    for (final player in server.players)
      if (!player.isYou) player,
  ];

  /// The players of [promptCandidates] picked least this week so far, whom
  /// today's prompt earns [StarRewards.leastPicked] more for: up to
  /// [StarRewards.leastPickedMax] of them, see [StarRewards.leastPickedOf].
  /// None on a week's first day or in speed mode.
  Set<Player> get leastPicked;

  ChallengerPrompt? get yourPrompt;

  /// Whether challenger prompts are written today: every day, but only on
  /// the first days of a speed mode session.
  bool get promptsToday;

  /// Speed mode: when today ends at the latest; null otherwise.
  DateTime? get dayEndsAt;

  /// Speed mode: the session is over, after its last day.
  bool get sessionOver;

  /// The prompt you draw today, written by someone else yesterday.
  ChallengerPrompt? get promptToDraw;

  CharacterCard? get yourChallenger;

  /// The challenger to pick fighters against today, drawn two days ago and
  /// boosted yesterday. Its stars stay secret until you picked them.
  CharacterCard? get fightChallenger;

  FightSetup? get yourFight;

  /// Your One more fights after [yourFight] today.
  List<FightSetup> get oneMoreFights;

  /// The challenger One more offers, while today's fights are all held wins.
  CharacterCard? get oneMoreChallenger;

  /// Whether you accepted One more and must fight it now.
  bool get oneMoreAccepted;

  /// Today's wins whose rewards wait until you stop.
  List<FightSetup> get heldWins => [?yourFight, ...oneMoreFights].where((f) => f.held).toList();

  bool get rewardsHeld => heldWins.isNotEmpty;

  int get heldPulls => heldWins.fold(0, (sum, f) => sum + pullsForWin(f));
  int get heldStars => heldWins.fold(0, (sum, f) => sum + f.victoryStars);

  /// Your characters that rest after a fight, by id, with how many days
  /// each still rests from today on (1: back tomorrow). After a fight, a
  /// character rests [Rarity.restDays] days, from 1 for a basic one to 4 for
  /// a legend; today's fighters rest from tomorrow on, so a day more.
  Map<String, int> get restDays;

  /// Yesterday's challengers you may boost today, with the boost stars you
  /// gave them: up to [Boost.challengers], never the one you drew or the one
  /// you fight tomorrow.
  List<BoostTarget> get boostTargets;

  /// You skipped yesterday's challenger drawing, so you can't boost today.
  bool get boostForfeited;

  /// Why the week of today's boosted challengers' fights has [boostStars]:
  /// the week before's fights balance them ([WeeklyBoost]). Null in the
  /// first week and in speed mode.
  BoostBalance? get boostBalance;

  /// Whether [boostStars] are next week's: on Sunday, as the challengers
  /// boosted today are fought on Monday.
  bool get boostNextWeek;

  /// The challengers you drew, newest first (for now only your own, not the
  /// ones you fought or boosted). They don't join the gacha [pool].
  List<ChallengerRecord> get challengers;

  /// Collects the stars [challenger], one you drew, won in its fights (see
  /// [ChallengerRecord.starsToCollect]): they add to your [stars].
  Future<void> collectChallengerStars(ChallengerRecord challenger);

  /// Your achievements: summoning every starter hero of a player, as artist
  /// or portrayed, or of a rarity, and winning fights (in a row, or by a
  /// single star), every level of each, see [Achievement].
  List<Achievement> get achievements;

  /// Collects the stars of an achievement you reached
  /// ([Achievement.collectable]): they add to your [stars], once.
  Future<void> collectAchievement(Achievement achievement);

  /// The days before today with fights of yours to replay, newest first.
  /// Kept on the device for the day, unless [refresh].
  Future<List<FightDay>> fightDays({bool refresh = false});

  /// Your fights of [day], a day before today, to replay: the one you picked
  /// the fighters for and the one against the challenger you drew. Kept on
  /// the device, as they're over.
  Future<List<FightSetup>> fightsOn(int day);

  /// The hurries sent yesterday against your challenger drawing today, in the order
  /// they hit.
  List<HurryPlan> get incomingHurries;

  /// The player you sent today's free hurry to: it hits their drawing
  /// tomorrow.
  Player? get hurrySentTo;

  /// The short message you added to today's hurry, if any.
  String? get hurryMessage;

  /// Whether you can still send today's free hurry: once a day, when
  /// there's a drawing tomorrow, i.e. on prompt days.
  bool get canSendHurry => !sessionOver && promptsToday && hurrySentTo == null;

  /// The latest finale's weekly heroes, by place, now in the gacha [pool];
  /// empty before the first finale and after a week without any.
  List<WeeklyHero> get weeklyHeroes;

  /// Loads the latest finished week's ranking, see [Finale]; null before the
  /// first week is over. Kept on the device until the next week is over,
  /// unless [refresh].
  ///
  /// With [reveal], for server admins ([canManageServers]) to debug: this
  /// week's ranking so far instead (a speed session's while it runs),
  /// without weekly heroes yet; always asked anew, never kept.
  Future<WeekRanking?> weekRanking({bool refresh = false, bool reveal = false});

  /// The Arena open today, with your votes ([Arena]); null in the first
  /// week and in speed mode. Loaded with the day.
  ArenaStatus? get arena;

  /// The latest Arena's winners, by place, now in the gacha [pool]; empty
  /// before the first Arena is decided and after one without any.
  List<ArenaWinner> get arenaWinners;

  /// The Arena banner's rate-up characters' ids: the latest Arena's
  /// winners. Empty, and the Arena banner closed, until the first Arena
  /// crowns some.
  Set<String> get arenaRateUp;

  /// The id of the starter legend you rate up on the standard banner
  /// ([chooseStandardRateUp]), or null: then every legend is equally
  /// likely. It holds until you pull it.
  String? get standardRateUp;

  /// The id of the legend you chose and pulled since, which used your
  /// standard rate-up up; null until then.
  String? get standardRateUpPulled;

  /// Whether you can still choose the standard banner's rate-up: once,
  /// never in speed mode.
  bool get canChooseStandardRateUp;

  /// The legends you can rate up on the standard banner: the starter
  /// heroes, drawn during the setup, that you don't own yet.
  List<CharacterCard> get starterLegends {
    final owned = {
      for (final o in collection)
        if (o.copies > 0) o.card.id,
    };
    return [
      for (final card in pool)
        if (card.day == 0 && card.rarity == Rarity.legend && !owned.contains(card.id)) card,
    ];
  }

  /// Rates up [legend], one of the [starterLegends] you don't own yet, on
  /// your standard banner until you pull it: when a standard pull lands on a
  /// legend, it's that one [GachaMachine.rateUp] percent of the time. Once,
  /// with no second choice.
  Future<void> chooseStandardRateUp(CharacterCard legend);

  /// The rate-up characters' ids of [banner]: on the standard banner, the
  /// legend you chose, until you pull it.
  Set<String> rateUpOf(GachaBanner banner) => switch (banner) {
    GachaBanner.standard => {?standardRateUp},
    GachaBanner.weekly => rateUp,
    GachaBanner.arena => arenaRateUp,
  };

  /// Whether [banner] is open: the standard one always, the others once
  /// they have rate-up characters.
  bool bannerOpen(GachaBanner banner) =>
      banner == GachaBanner.standard || rateUpOf(banner).isNotEmpty;

  /// When the weekly and Arena banners' rate-up rotates: the next Monday at
  /// midnight UTC, when the finale crowns new weekly heroes and the Arena
  /// its winners (the banner closes if they crown nobody). Today's weekday
  /// is the one of its [theme]. Null in speed mode, which has neither, and
  /// in test sessions, whose days move on by hand.
  DateTime? rateUpEndsAt([DateTime? now]) {
    if (server.isSpeed || server.isTest) return null;
    final utc = (now ?? DateTime.now()).toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day + DateTime.daysPerWeek - theme.weekday);
  }

  /// Loads your Arena today, with the next matchup to vote on.
  Future<ArenaRound> arenaRound();

  /// Votes on today's matchup of [first] and [second]: for [winner], one of
  /// them, or a draw without one ("can't decide"). Completes with the next
  /// round; the day's pack stars add to your [stars] with its last vote.
  Future<ArenaRound> arenaVote(CharacterCard first, CharacterCard second, {CharacterCard? winner});

  /// Loads the latest decided Arena, best first, each challenger with its
  /// standing in your own ranking too; null before the first one is decided
  /// and in speed mode. Kept on the device until the next one is decided,
  /// unless [refresh].
  ///
  /// With [mine], your own ranking of it instead ([ArenaRanking.mine]),
  /// from your votes alone, each challenger with its standing in everyone's
  /// ranking. With [thisWeek] too, your ranking of the Arena open today, so
  /// far, everyone's secret; always asked anew, as your votes change it.
  ///
  /// With [reveal], for server admins ([canManageServers]) to debug: the
  /// Arena open today instead, ranked by its votes so far, without winners
  /// yet (your own, with everyone's standings, with [mine]); null in the
  /// first week. Always asked anew, never kept.
  Future<ArenaRanking?> arenaRanking({
    bool refresh = false,
    bool reveal = false,
    bool mine = false,
    bool thisWeek = false,
  });

  /// Loads every player's stats and trophies for [period], and who its
  /// challengers portray, see [PlayerStats]; null in speed mode, which has
  /// none, and for last week before the first week is over. Kept on the
  /// device unless [refresh]: this week's for the day, last week's until the
  /// next week is over.
  ///
  /// With [reveal], for server admins ([canManageServers]) to debug, this
  /// week's secret stats show like the others; always asked anew, never
  /// kept.
  Future<PlayerStats?> playerStats(StatPeriod period, {bool refresh = false, bool reveal = false});

  /// Loads what [player]'s counts of the latest finished week are made of
  /// ([PlayerWeekDetails]): the fights Giant Slayer counted and who sent
  /// the hurries Hurry Crew counted, never their messages. Null in speed
  /// mode and before the first week is over. Kept on the device until the
  /// next week is over, unless [refresh].
  Future<PlayerWeekDetails?> playerWeek(Player player, {bool refresh = false});

  /// Loads this week's win rates, from last week's Arena (see [WinRates]);
  /// null in speed mode, which has none. Kept on the device for the week,
  /// unless [refresh].
  Future<WeekWinRates?> winRates({bool refresh = false});

  /// Loads [season]'s recap ([SeasonRecap]), once it's open
  /// ([recapSeasons]): its last weeks' Arena winners and bosses fill in as
  /// they come, so it's loaded afresh each time.
  ///
  /// With [preview], for server admins ([canManageServers]) to test it on a
  /// live server: the season going on too, with its numbers up to today.
  Future<SeasonRecap> seasonRecap(int season, {bool preview = false});

  /// Whether this game has the campaign (`docs/concept/campaign.md`): never
  /// in speed mode.
  bool get hasCampaign => false;

  /// The campaign's worlds, newest first, with your progress.
  Future<List<CampaignWorld>> campaignWorlds() => Future.error(UnsupportedError(_noCampaign));

  /// Fights the next fight of [stage] in [world] with [fighters]: the first
  /// of a new attempt when none is running.
  Future<CampaignFightResult> campaignFight(
    CampaignWorld world,
    CampaignStage stage,
    List<OwnedCard> fighters,
  ) => Future.error(UnsupportedError(_noCampaign));

  /// Ends the current attempt at [stage] in [world], so a new one starts
  /// with every hero back; completes with the world after it.
  Future<CampaignWorld> campaignRetry(CampaignWorld world, CampaignStage stage) =>
      Future.error(UnsupportedError(_noCampaign));

  /// Who shares which hero in the campaign, as of the last
  /// [campaignWorlds] or [shareCampaignHero].
  CampaignSharing get campaignSharing => CampaignSharing.none;

  /// Shares [hero], one of yours, with the other players, for them to
  /// borrow as a supporting hero; null shares none. Attempts that borrowed
  /// the one before keep it.
  Future<CampaignSharing> shareCampaignHero(OwnedCard? hero) =>
      Future.error(UnsupportedError(_noCampaign));

  /// Borrows [support], another player's shared hero, as the supporting
  /// hero of your next attempt at [stage] in [world], or none; only before
  /// the attempt's first fight. Completes with the world after it.
  Future<CampaignWorld> campaignSupport(
    CampaignWorld world,
    CampaignStage stage,
    SharedHero? support,
  ) => Future.error(UnsupportedError(_noCampaign));

  static const _noCampaign = 'This game has no campaign.';

  /// The Trading Post today (`docs/concept/trading-post.md`), loaded with
  /// the day; null in speed mode, which has none.
  TradingPostStatus? get tradingPost => null;

  /// Loads your cards from the Trading Post.
  Future<TradingPostCards> tradingPostCards() => Future.error(UnsupportedError(_noTradingPost));

  /// Opens today's pack; completes with your cards and the ones it held.
  Future<TradingPostCards> openCardPack() => Future.error(UnsupportedError(_noTradingPost));

  /// Answers [call] with an [army] of your cards: uses them up and brings
  /// the hero to your collection; completes with your cards and the hero
  /// ([TradingPostCards.recruited]).
  Future<TradingPostCards> sendArmy(CallToArms call, List<TradingCard> army) =>
      Future.error(UnsupportedError(_noTradingPost));

  /// Loads the card album: every card, crowned hero and setup drawing,
  /// numbered by season, in its order (season 0 first, then oldest first).
  Future<List<AlbumEntry>> cardAlbum() => Future.error(UnsupportedError(_noTradingPost));

  /// Sleeves album [day] ([AlbumDay.day]), whose every card and crowned
  /// hero you have: a copy of each card stays yours for good and no longer
  /// trades or goes in an army, for [TradingPost.sleeveStars] stars. A trade
  /// holding your last copy of one is withdrawn. Completes with the album.
  Future<SleevedDay> sleeveDay(int day) => Future.error(UnsupportedError(_noTradingPost));

  /// Loads the cards an army for [call] could take that you don't have, as
  /// [cardAlbum] shows them.
  Future<List<AlbumEntry>> missingCards(CallToArms call) =>
      Future.error(UnsupportedError(_noTradingPost));

  /// Loads the trades of your server, and your cards.
  Future<TradeBoard> trades() => Future.error(UnsupportedError(_noTradingPost));

  /// Loads how many of the players who could give [wanted] don't have each
  /// of your cards, to put up one they need.
  Future<TradeNeeds> tradeNeeds(AlbumEntry wanted) =>
      Future.error(UnsupportedError(_noTradingPost));

  /// Puts up your card [offered] for a copy of [wanted], a card of the
  /// album; completes with the trades.
  Future<TradeBoard> offerTrade(TradingCard offered, AlbumEntry wanted) =>
      Future.error(UnsupportedError(_noTradingPost));

  /// Accepts another player's trade, giving a copy of the card they want
  /// for theirs at once, or withdraws or renews one of yours ([answer]);
  /// completes with the trades.
  Future<TradeBoard> answerTrade(Trade trade, TradeAnswer answer) =>
      Future.error(UnsupportedError(_noTradingPost));

  /// Marks [trades] of yours that were accepted as seen: they leave
  /// [TradingPostStatus.acceptedTrades].
  Future<void> seeTrades(List<AcceptedTrade> trades) =>
      Future.error(UnsupportedError(_noTradingPost));

  static const _noTradingPost = 'This game has no Trading Post.';

  /// Loads how far another [player]'s collection has come, per rarity: only
  /// the totals, not which characters they own. Yours is worked out from
  /// your [collection] instead, see [Progress.byRarity].
  Future<Map<Rarity, Progress>> playerProgress(Player player);

  /// The keys of the intros you saw (see `Tutorial`), so each shows once.
  /// Online they're kept with your account, on every device.
  Set<String> get tutorialsSeen;

  /// Whether you may manage the prompt hints, each a description with its
  /// premade title: online, with the content permission.
  bool get canEditContent => false;

  /// Whether you may manage servers, which also lets you try the offline
  /// mockup from the app (`MockupButton`).
  bool get canManageServers => false;

  /// Whether this is the offline mockup: the other players are simulated,
  /// the day can be ended early and upgrades can be unlocked on credit.
  bool get isMockup;

  // Derived state ------------------------------------------------------------

  List<Player> get otherPlayers => server.players.where((p) => !p.isYou).toList();

  /// The theme of [day]: the one of its weekday in its season, as today's
  /// [theme] is. Speed mode has no seasons and mixes them
  /// ([DailyTheme.ofSpeedDay]).
  DailyTheme themeOfDay(int day) {
    final weekday = (theme.weekday + day - this.day) % DateTime.daysPerWeek;
    return server.isSpeed
        ? DailyTheme.ofSpeedDay(day, weekday)
        : DailyTheme.of(season: seasonOf(day), weekday: weekday);
  }

  /// The calendar day (UTC, like the days' changes at midnight UTC) [day]
  /// falls on, for [dayLabel]. Counted from today's date, moved to the
  /// closest one on the weekday of today's [theme]: a day loaded before
  /// midnight or a wrong clock doesn't shift it.
  DateTime dateOf(int day) {
    const week = DateTime.daysPerWeek;
    final now = clock.now().toUtc();
    final ahead = (theme.weekday - (now.weekday - DateTime.monday)) % week;
    final off = ahead > week ~/ 2 ? ahead - week : ahead;
    return DateTime.utc(now.year, now.month, now.day + off + day - this.day);
  }

  /// [day] as players know it, to tell when something comes: "Monday, 28
  /// December". Where days don't follow the calendar, "day 26": speed mode
  /// plays them all on one date, and in test sessions they move on by hand.
  String dayLabel(int day) =>
      server.isSpeed || server.isTest ? 'day $day' : weekdayDate(dateOf(day));

  /// The first day after this week, a Monday: when the finale and the Arena
  /// are decided, and the next Arena and campaign world open.
  int get nextWeekStart => day + DateTime.daysPerWeek - theme.weekday;

  /// The next day an Arena is decided: the end of this week's, or without
  /// one the end of next week's.
  int get arenaDecidedOn => arena == null ? nextWeekStart + Arena.votingDays : nextWeekStart;

  /// When a character that rests [days] more days is back, in a sentence:
  /// "back tomorrow" or "back on Monday, 28 December".
  String backOn(int days) => days <= 1 ? backIn(days) : 'back on ${dayLabel(day + days)}';

  /// Whether [day] is one of the [Christmas] days, which hand out festive
  /// prompts. A speed session plays all of its days on one date.
  bool isChristmas(int day) {
    final today = clock.now().toUtc();
    final daysOn = server.isSpeed ? 0 : day - this.day;
    return Christmas.isOn(DateTime.utc(today.year, today.month, today.day + daysOn));
  }

  /// Whether [challenger]'s prompt was written on a Christmas day: the
  /// steps it goes through are decorated, up to its fight.
  bool isChristmasChallenger(CharacterCard challenger) => isChristmas(challenger.day - 1);

  /// The week [day] falls in: week 0 is the launch week. Weeks run from
  /// Monday to Sunday, so the first one may be short. Today's theme tells
  /// its weekday ([DailyTheme] runs Monday to Sunday).
  int weekOf(int day) {
    // This week's Monday, then the launch week's: on or before day 1.
    final weekStart = this.day - theme.weekday;
    final firstWeekStart = weekStart - ((weekStart + 5) ~/ 7) * 7;
    return (day - firstWeekStart) ~/ 7;
  }

  /// The season [day] falls in ([Seasons]): season 1 is weeks 0 to 6.
  int seasonOf(int day) => Seasons.of(weekOf(day));

  /// The first day of [season]: the Monday of its first week, day 1 for
  /// season 1.
  int seasonStart(int season) {
    // This week's Monday, back to the launch week's.
    final launchWeekStart = day - theme.weekday - weekOf(day) * 7;
    return max(1, launchWeekStart + Seasons.firstWeek(season) * 7);
  }

  /// The seasons whose recap is open ([SeasonRecap]), oldest first: every
  /// season before today's. None in speed mode, which has no seasons.
  List<int> get recapSeasons =>
      server.isSpeed ? const [] : [for (var s = 1; s < seasonOf(day); s++) s];

  /// The [recapSeasons] whose recap you haven't closed yet, oldest first:
  /// closing one earns its [Seasons.recapPulls] pulls ([seenRecap]). Loaded
  /// with the day.
  List<int> get unseenRecaps;

  /// You closed [season]'s recap: the first time, its [Seasons.recapPulls]
  /// pulls are yours; again, nothing changes.
  Future<void> seenRecap(int season);

  bool isUnlocked(DrawingAssignment assignment) {
    final basedOn = assignment.basedOn;
    return basedOn == null || assignments.any((a) => a.id == basedOn && setupDrawing(a) != null);
  }

  bool get setupComplete => assignments.every((a) => setupDrawing(a) != null);

  /// Whether you finished your setup and wait for the others to launch.
  bool get waitingForLaunch => server.setupDone.contains(you.id);

  bool get challengerDrawn => yourChallenger != null;

  bool isResting(OwnedCard owned) => restDays.containsKey(owned.card.id);

  /// How many days [owned] still rests from today on: 0 when it can fight.
  int restDaysLeft(OwnedCard owned) => restDays[owned.card.id] ?? 0;

  /// Whether [owned] portrays [challenger]'s player (today's by default): it
  /// can't fight it.
  bool portraysChallenger(OwnedCard owned, [CharacterCard? challenger]) =>
      owned.card.subject == (challenger ?? fightChallenger)?.subject;

  /// Your characters that can fight [challenger] now.
  List<OwnedCard> fightersAgainst(CharacterCard? challenger) =>
      collection.where((o) => !isResting(o) && !portraysChallenger(o, challenger)).toList();

  /// Your characters that can fight today's challenger.
  List<OwnedCard> get availableFighters => fightersAgainst(fightChallenger);

  /// The boost stars you give a day this week; one challenger takes all of
  /// them at most.
  int get boostStars => boostBalance?.stars ?? Boost.stars;

  /// The boost stars you have left to give today.
  int get boostStarsLeft => boostStars - boostTargets.fold(0, (sum, t) => sum + t.stars);

  /// Whether you have boost stars left to give today.
  bool get canBoost => boostTargets.isNotEmpty && boostStarsLeft > 0;

  /// The pulls a won [fight] earns: one, or in speed mode one per star of
  /// the challenger.
  int pullsForWin(FightSetup fight) => server.isSpeed ? fight.challengerStars : 1;

  /// Whether [owned]'s next upgrade can be unlocked; the mockup unlocks on credit.
  bool canUpgrade(OwnedCard owned) => owned.canUpgrade(onCredit: isMockup);

  /// Switches an unlocked effect of [owned] off, or back on. Fights set up
  /// from then on leave the switched off ones out.
  Future<void> setEffectShown(OwnedCard owned, UpgradeEffect effect, {required bool shown});

  /// Changes the element of [owned]'s unlocked element upgrade, for free.
  Future<void> changeElement(OwnedCard owned, ElementKind element);

  /// Characters with duplicates waiting to be spent on upgrades.
  int get upgradesAvailable => collection.where((o) => o.hasUnspentPoints).length;

  /// Your challengers with stars to collect, see [collectChallengerStars].
  int get challengersToCollect => challengers.where((r) => r.starsToCollect > 0).length;

  /// Your achievements with stars to collect, as the rewards screen shows
  /// them (only the next level of each kind), see [collectAchievement].
  int get achievementsToCollect =>
      AchievementRewards.nextLevels(achievements).where((a) => a.collectable).length;

  /// Whether there is still something to do on the current day.
  bool get hasOpenSteps =>
      !sessionOver &&
      ((promptsToday && yourPrompt == null) ||
          (promptToDraw != null && !challengerDrawn) ||
          (fightChallenger != null && yourFight == null && availableFighters.isNotEmpty) ||
          canBoost);

  // Actions ------------------------------------------------------------------

  /// Signs in and loads the player. On the web, this leaves for the login page.
  /// Cancelled, nothing changes.
  Future<void> signIn();

  /// Signs out of the account. Not available in the mockup, see [isMockup].
  ///
  /// Besides [deleteAccount], the only way the sign-in ends: errors never
  /// sign you out.
  Future<void> signOut();

  /// Deletes your account for good, and signs you out. Running games go on
  /// for the others. Not available in the mockup, see [isMockup].
  Future<void> deleteAccount();

  /// Loads the player again after [GamePhase.loadFailed].
  Future<void> retryLoading();

  /// Finishes the account by picking a first name, and accepts the terms of
  /// use.
  Future<void> signUp(String firstName);

  /// Accepts the terms of use in [GamePhase.terms], and goes on to the game.
  Future<void> acceptTerms();

  /// Changes your account's first name. Your name on servers you already
  /// joined stays as it is.
  Future<void> rename(String firstName);

  /// Mockup only, see [isMockup]: signs up as [firstName] and plays a
  /// regular server through its first week, everyone taking every step, so
  /// the game starts on day 8 with a week ranking and win rates.
  Future<void> startOnDayEight(String firstName) =>
      throw UnsupportedError('Only the mockup simulates a first week.');

  /// Mockup only, like [startOnDayEight] two weeks on: the game starts on
  /// day 15, with the first Arena decided and week 0's campaign world open.
  Future<void> startOnDayFifteen(String firstName) =>
      throw UnsupportedError('Only the mockup simulates the first weeks.');

  /// Mockup only, like [startOnDayFifteen] a week on: the game starts on
  /// day 22, the Monday of week 3, with the Trading Post open with week 0's
  /// cards, and weeks 1 and 2's campaign worlds.
  Future<void> startOnDayTwentyTwo(String firstName) =>
      throw UnsupportedError('Only the mockup simulates the first weeks.');

  /// Mockup only, like [startOnDayTwentyTwo] four weeks on: the game starts
  /// on day 50, the Monday of week 7 and season 2's first day, with season
  /// 2's themes.
  Future<void> startOnSeasonTwo(String firstName) =>
      throw UnsupportedError('Only the mockup simulates the first weeks.');

  /// Mockup only, see [isMockup]: hands you the cards of an army that
  /// answers [call], from its hero's week, and returns them, to try sending
  /// an army without collecting it first.
  Future<List<TradingCard>> mockupArmy(CallToArms call) =>
      throw UnsupportedError('Only the mockup hands out armies.');

  /// Mockup only, see [isMockup]: hands you a card of each of album
  /// [day]'s cards and a copy of each of its crowned heroes you don't have
  /// yet, to try sleeving it ([sleeveDay]) without collecting it first.
  Future<void> mockupCompleteDay(int day) =>
      throw UnsupportedError('Only the mockup hands out days.');

  /// Creates a server with a prepopulated roster; the creator is the admin,
  /// named [yourName] there (by default [accountName]). A [speed] server is
  /// a one-off session on timers, see [SpeedMode]. Test sessions ([isTest])
  /// are for accounts with the admin permission.
  Future<void> createServer(
    List<String> otherNames, {
    String? yourName,
    bool isTest = false,
    bool speed = false,
  });

  /// Looks up a server by its 6-digit code: its roster and who already
  /// joined, so the joining player can claim a free seat.
  Future<ServerSession> previewServer(String code);

  /// Joins [server] (from [previewServer]) as the player at [seat].
  Future<void> joinServer(ServerSession server, Player seat);

  /// How often a speed day refreshes on its own. The lobby and the setup only
  /// refresh on demand.
  Duration get refreshInterval;

  /// Updates the server: who joined the lobby, whether the admin started the
  /// setup, or whether someone cancelled it.
  Future<void> refreshServer();

  /// Loads [myServers] again.
  Future<void> refreshMyServers() async {}

  /// Your Addict streak on the server you're on, for the account menu; see
  /// [refreshAddictStreak]. Null until it's loaded, and in speed mode, which
  /// has no player stats.
  AddictStreak? get addictStreak => null;

  /// Loads [addictStreak] again.
  Future<void> refreshAddictStreak() async {}

  /// Goes to another of [myServers]. This device opens it again next time.
  Future<void> switchServer(String code) =>
      Future.error(UnsupportedError('There are no other servers.'));

  /// To creating or joining another server, staying on the ones you're on:
  /// [returnServerCode] leads back to the one you're on.
  Future<void> addServer() =>
      Future.error(UnsupportedError("Can't create or join another server here."));

  /// Cancels the server for everyone and deletes its drawings and everything
  /// played so far, at any point of the game; anyone who joined can, e.g.
  /// when dropping out. Everyone returns to creating or joining a server, the
  /// others with a [serverNotice] once they return.
  Future<void> cancelServer();

  /// Starts the setup for everyone. Only the admin can, see [ServerSession.canStart].
  Future<void> startSetup();

  Future<void> submitSetupDrawing(DrawingAssignment assignment, Sketch sketch, String title);

  /// Finishes your setup drawings. Once everyone finished, the game launches:
  /// the pool fills with everyone's setup drawings and day 1 starts.
  Future<void> launch();

  /// Step 1: choose the person who fits today's description best, one of
  /// [promptCandidates], and write their challenger title.
  Future<void> submitPrompt(String title, Player subject);

  /// Step 2: draw the challenger for the prompt you were given.
  /// [day] is the day it was started on, today unless given: a drawing
  /// finished just after midnight still counts for its own day and prompt.
  /// Throws [DayOver] once it's too late for that.
  Future<void> submitChallenger(Sketch sketch, {int? day});

  /// How many times you paid to draw today's challenger again
  /// ([StarRewards.challengerRetries]).
  int get challengerRetries;

  /// What drawing today's challenger again costs now, in stars: null once
  /// the day's retries are used, once it's sent, and in speed mode.
  int? get challengerRetryStars;

  /// Pays [challengerRetryStars] of your [stars] to throw away the drawing
  /// you haven't sent yet and draw today's prompt again. Throws [DayOver]
  /// if [day], the day it was started on, is over.
  Future<void> retryChallenger({int? day});

  /// Step 3: gives [boostTargets]' challengers these boost stars, by
  /// challenger id, replacing the ones you gave today. Up to [boostStars]
  /// in all, and on one.
  Future<void> setBoosts(Map<String, int> stars);

  /// Step 4: lock in up to four fighters against today's challenger. The
  /// stars decide right away: see [yourFight].
  Future<void> submitFighters(List<OwnedCard> fighters);

  /// Step 4, giving up: instead of picking fighters, gives up today's fight
  /// ([yourFight] is then [FightSetup.surrendered]). The challenger wins, and
  /// its artist gets its stars. Against an unwinnable challenger
  /// ([Stars.isUnwinnable]) it still earns the win's pull, without the
  /// stars. Not in speed mode.
  Future<void> surrender();

  /// Accepts the One more offered: it must be fought now.
  Future<void> acceptOneMore();

  /// Leaves the accepted One more unfought: the held rewards are lost.
  Future<void> abandonOneMore();

  /// Fights the accepted One more: a win is held with the others, a loss
  /// loses them all.
  Future<void> fightOneMore(List<OwnedCard> fighters);

  /// Stops without (another) One more: the held rewards are paid.
  Future<void> declineOneMore();

  /// Whether you can give up today's fight: there is one, you haven't
  /// fought it yet, and it isn't speed mode.
  bool get canSurrender => !server.isSpeed && fightChallenger != null && yourFight == null;

  /// Remembers that you saw the intro with [key]. Never fails: if it can't
  /// be stored, the intro just shows again another time.
  Future<void> markTutorialSeen(String key);

  /// The gifts waiting for you to accept, oldest first: on the
  /// notification board. Loaded with the day, no live updates.
  List<Gift> get gifts;

  /// Accepts [gift]: its pulls are yours now.
  Future<void> acceptGift(Gift gift);

  /// The feedback board of the server you're on: its players' ideas and bug
  /// reports, most upvoted first, then newest first. Loaded on demand. With
  /// [serverCode], for server admins ([canManageServers]), that of any server:
  /// they read it, set statuses, comment and remove there.
  Future<List<Suggestion>> suggestions({String? serverCode});

  /// The servers whose feedback boards server admins can open, see
  /// [suggestions].
  Future<List<GiftServer>> boardServers() => giftServers();

  /// Posts an idea or a bug report on the board; completes with it.
  Future<Suggestion> suggest({
    required SuggestionKind kind,
    required String title,
    required String description,
  });

  /// Upvotes [suggestion] (not your own), or takes your upvote back;
  /// completes with it updated.
  Future<Suggestion> voteOn(Suggestion suggestion, {required bool up});

  /// Removes [suggestion] and its upvotes: your own, or any for server
  /// admins (see [Suggestion.removable]).
  Future<void> removeSuggestion(Suggestion suggestion);

  /// Sets [suggestion]'s status, for server admins (see [canManageServers]):
  /// one of [SuggestionStatus.settable]; a done one keeps its status.
  /// Completes with it updated.
  Future<Suggestion> setSuggestionStatus(Suggestion suggestion, SuggestionStatus status) =>
      Future.error(UnsupportedError("Only server admins can set a suggestion's status."));

  /// [suggestion]'s comments, oldest first. Loaded on demand.
  Future<List<SuggestionComment>> suggestionComments(Suggestion suggestion);

  /// Comments on [suggestion], while it takes comments
  /// ([Suggestion.commentable]); completes with the comment.
  Future<SuggestionComment> commentOn(Suggestion suggestion, String text);

  /// Removes [comment] from [suggestion]: your own, or any for server admins
  /// (see [SuggestionComment.removable]).
  Future<void> removeComment(Suggestion suggestion, SuggestionComment comment);

  /// Confirms your [suggestion] in review is fixed ([Suggestion.confirmable]):
  /// it's done, and you get a pull as a gift to accept. Completes with it
  /// updated.
  Future<Suggestion> confirmFixed(Suggestion suggestion);

  /// Reporting and blocking on the server you're on, as last loaded: with the
  /// server, and by [refreshModeration].
  Moderation get moderation;

  Future<void> refreshModeration();

  /// Hides what [player] writes from you, on every server you share, or
  /// shows it again. The game itself goes on as before.
  Future<void> setBlocked(Player player, {required bool blocked});

  /// Reports something another player made or wrote to the admins, who can
  /// remove it.
  Future<void> report(ReportTarget target, {String reason = ''});

  /// What waits for you to decide as the server's admin
  /// ([Moderation.canReview]), newest first; with [everywhere], the latest
  /// reports of all servers, decided ones too, see [canManageServers].
  Future<List<ReportedContent>> reports({bool everywhere = false}) =>
      Future.error(UnsupportedError('Only admins see reports.'));

  /// Removes what was reported for everyone, or keeps it.
  Future<void> decideReport(
    ReportedContent content, {
    required bool remove,
    bool everywhere = false,
  }) => Future.error(UnsupportedError('Only admins decide about reports.'));

  /// The drawing of a reported character, as it is now.
  Future<Sketch> reportedSketch(ReportedContent content, {bool everywhere = false}) =>
      Future.error(UnsupportedError('Only admins see reports.'));

  /// The servers a gift can go to, see [canManageServers].
  Future<List<GiftServer>> giftServers() =>
      Future.error(UnsupportedError('Only server admins can send gifts.'));

  /// Gives [pulls] and [stars] with [message] (or just the message, with
  /// neither) to everyone on every server without [serverCode], else to
  /// everyone on that server, or the players at [positions]. Completes with
  /// how many players got it.
  Future<int> sendGift({
    required String message,
    required int pulls,
    int stars = 0,
    String? serverCode,
    List<int>? positions,
  }) => Future.error(UnsupportedError('Only server admins can send gifts.'));

  /// Every drawing of the server with [serverCode], setup drawings first, for
  /// server admins (see [canManageServers]).
  Future<List<AdminDrawing>> serverDrawings(String serverCode) =>
      Future.error(UnsupportedError('Only server admins can see every drawing.'));

  /// Every drawing of the server with [serverCode] with all its details,
  /// for server admins to download.
  Future<DrawingExport> drawingExport(String serverCode) =>
      Future.error(UnsupportedError('Only server admins can see every drawing.'));

  /// The strokes of any server's drawing with [id], for server admins.
  Future<Sketch> drawingSketch(String id) =>
      Future.error(UnsupportedError('Only server admins can see every drawing.'));

  /// Sends today's free hurry, against [target]'s drawing tomorrow, with an
  /// optional short [message] they see when it hits (blank is none, at most
  /// `Hurries.messageMaxLength` characters). Completes with false if it was
  /// already used.
  Future<bool> sendHurry(Player target, {String? message});

  /// The hints of [pool] in use, see [canEditContent].
  Future<List<ContentEntry>> contentEntries(HintPool pool) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Adds hints to [pool], used from tomorrow on.
  Future<ContentAddResult> addContent(HintPool pool, List<HintDraft> hints) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Adds hints to several themes at once, e.g. from a CSV file, used from
  /// tomorrow on: all of them or none.
  Future<ContentAddResult> addContentBatch(List<ThemedHintDraft> hints) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Retires a hint; it's still used for the rest of the day.
  Future<void> retireContent(ContentEntry entry) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// The starter prompts of [prompt] in use, see [canEditContent].
  Future<List<SetupHintEntry>> setupHints(SetupPrompt prompt) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Adds starter prompts to [prompt], given out from the next setup on.
  Future<SetupHintAddResult> addSetupHints(SetupPrompt prompt, List<String> texts) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Adds starter prompts to several setup prompt types at once, e.g. from a
  /// CSV file, given out from the next setup on: all of them or none.
  Future<SetupHintAddResult> addSetupHintsBatch(List<SetupHintDraft> hints) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Retires a starter prompt: setups started from now on don't get it.
  Future<void> retireSetupHint(SetupHintEntry entry) =>
      Future.error(UnsupportedError('Only content editors can manage the content.'));

  /// Spends [count] pulls on [banner]; the weekly one opens with the first
  /// finale, see [rateUp], the Arena one with the first Arena's winners, see
  /// [arenaRateUp]. With [topUp], stars buy the pulls you're short of
  /// first ([pullsToBuy]), in the same step.
  Future<List<PullOutcome>> pull(
    int count, {
    GachaBanner banner = GachaBanner.standard,
    bool topUp = false,
  });

  Future<void> unlockNextUpgrade(OwnedCard owned, {ElementKind? element});

  /// Whether you can start the next day for everyone: in the mockup, and
  /// for the admin of a test session.
  bool get canAdvanceDay;

  /// Starts the next day for everyone, see [canAdvanceDay].
  Future<void> advanceDay();

  /// Whether you can start the Christmas days early, to try them: only in
  /// the mockup, unless they're on already.
  bool get canStartChristmas => false;

  /// Starts the next day, the first of the Christmas days, see
  /// [canStartChristmas].
  Future<void> startChristmas() => throw UnsupportedError('Only in the mockup.');

  /// Whether you end your day yourself: in test sessions the next day starts
  /// once everyone ended theirs.
  bool get canEndDay;

  /// Ids of the players who ended today, see [canEndDay].
  Set<String> get dayEnded;

  Future<void> endDay();

  /// Reloads today: who ended the day, or a new day that started.
  Future<void> refreshDay();

  /// Checks today only, as a speed day does on its own: everything else
  /// reloads only once the day has moved on, and listeners only hear of a
  /// change.
  Future<void> pollDay();
}

/// E.g. "Monday, 28 December".
String weekdayDate(DateTime date) {
  const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${weekdays[date.weekday - 1]}, ${date.day} ${months[date.month - 1]}';
}

/// When a character that rests [days] more days is back, for a short label:
/// "back tomorrow" or "back in 3 days". Sentences give the date
/// ([GameSession.backOn]).
String backIn(int days) => days <= 1 ? 'back tomorrow' : 'back in $days days';

/// What you sent was made for a day that's over, so it doesn't count: the
/// session moved on to the new day.
class DayOver implements Exception {
  const DayOver(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Your answer to a trade ([GameSession.answerTrade]): accept another
/// player's, or withdraw one you put up or renew it
/// ([TradeBoard.canRenew]).
enum TradeAnswer { accept, withdraw, renew }
