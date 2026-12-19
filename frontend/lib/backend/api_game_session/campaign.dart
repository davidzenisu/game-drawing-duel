part of '../api_game_session.dart';

/// The campaign.
mixin _Campaign on _ApiSessionBase {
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

  @override
  CampaignSharing get campaignSharing => _campaignSharing;

  @override
  Future<CampaignSharing> shareCampaignHero(OwnedCard? hero) async {
    final server = this.server;
    final json = await _put('/servers/${server.code}/campaign/shared-hero', {
      'character_id': hero?.card.id,
    });
    _campaignSharing = await _sharing(server, _campaign(json));
    notifyListeners();
    return _campaignSharing;
  }

  @override
  Future<CampaignWorld> campaignSupport(
    CampaignWorld world,
    CampaignStage stage,
    SharedHero? support,
  ) async {
    final server = this.server;
    return _campaignWorld(
      server,
      _world(
        await _put(
          '/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/support',
          {'owner_position': support == null ? null : _seatPosition(support.owner)},
        ),
      ),
    );
  }

  /// The shared heroes of a campaign response.
  Future<CampaignSharing> _sharing(ServerSession server, api.CampaignResponse campaign) async =>
      CampaignSharing(
        yours: await _sharedHero(server, campaign.sharedHero),
        others: [for (final other in campaign.sharedHeroes) (await _sharedHero(server, other))!],
      );

  /// A shared hero, with its owner's upgrades; null for none.
  Future<SharedHero?> _sharedHero(ServerSession server, api.CampaignSharedHero? shared) async =>
      switch (shared) {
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
  Future<CampaignFightResult> campaignFight(
    CampaignWorld world,
    CampaignStage stage,
    List<OwnedCard> fighters,
  ) async {
    final server = this.server;
    final json = await _post(
      '/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/fights',
      {
        'fighter_ids': [for (final o in fighters) o.card.id],
      },
    );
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
      cardPack: result.cardPack,
    );
  }

  @override
  Future<CampaignWorld> campaignRetry(CampaignWorld world, CampaignStage stage) async {
    final server = this.server;
    return _campaignWorld(
      server,
      _world(
        await _post('/servers/${server.code}/campaign/${world.week}/stages/${stage.number}/retry'),
      ),
    );
  }

  Future<CampaignWorld> _campaignWorld(
    ServerSession server,
    api.CampaignWorldResponse world,
  ) async {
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
        attempt: [
          for (final fight in stage.attempt)
            await _campaignFight(server, fight, foes, campaignStage),
        ],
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

  /// A fight of [stage], its challengers among [foes].
  Future<FightSetup> _campaignFight(
    ServerSession server,
    api.CampaignFightResponse fight,
    Map<String, CampaignFoe> foes,
    CampaignStage stage,
  ) async {
    final ids = fight.challengerIds;
    final challengers = [
      for (final id in ids) foes[id] ?? (throw FormatException('Unknown challenger $id.')),
    ];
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
      boostStars: lead.starParts.boost,
      challengerExtraStars: fight.challengerExtraStars,
      arenaStars: lead.starParts.arena,
      companions: [for (final c in challengers.skip(1)) c.card],
      companionStarList: [for (final c in challengers.skip(1)) c.starParts],
      campaign: true,
      bossAbilityStars: fight.bossAbilityStars,
    );
  }
}

api.CampaignResponse _campaign(Object? json) =>
    _read('campaign', json, api.CampaignResponse.fromJson, api.CampaignResponse.requiredKeys);

api.CampaignWorldResponse _world(Object? json) => _read(
  'campaign world',
  json,
  api.CampaignWorldResponse.fromJson,
  api.CampaignWorldResponse.requiredKeys,
);

/// The upgrades a response lists for a hero, by name.
List<UpgradeEffect> _effects(List<String> upgrades) => [
  for (final effect in upgrades)
    UpgradeEffect.values.asNameMap()[effect] ?? (throw FormatException('Unknown upgrade $effect.')),
];

/// The element a response gives a hero, by name; null for none.
ElementKind? _element(Object? element) => switch (element) {
  final String element => ElementKind.values.asNameMap()[element],
  _ => null,
};

/// The value of [values] whose name is [wire] in snake case: "giant_slayer"
/// for `giantSlayer`.
T _byWireName<T extends Enum>(List<T> values, Object? wire) {
  String snake(String name) =>
      name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');
  return values.firstWhere(
    (v) => snake(v.name) == wire,
    orElse: () => throw FormatException('Unknown $wire.'),
  );
}
