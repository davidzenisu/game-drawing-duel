import 'package:flutter/material.dart';

import 'game_session.dart';
import 'rules/campaign.dart';
import 'rules/trading_post.dart';
import 'rules/daily_loop.dart';
import 'rules/gacha.dart';
import 'rules/models.dart';
import 'rules/seasons.dart';
import 'rules/upgrades.dart';

/// A page of a [Tutorial].
class TutorialPage {
  const TutorialPage({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;
}

String _stars(int count) => '★' * count;

/// Short intros to the parts of the game, shown the first time a player
/// reaches each one and replayable from "How to play". Which ones a player
/// saw is stored with their account under [key], see
/// [GameSession.tutorialsSeen].
enum Tutorial {
  welcome('welcome', 'Welcome', Icons.waving_hand_rounded),
  prompt('prompt', 'Choosing a challenger', Icons.edit_note_rounded),
  draw('draw', 'Drawing a challenger', Icons.brush_rounded),
  boost('boost', 'Boosting challengers', Icons.keyboard_double_arrow_up_rounded),
  fight('fight', 'Fights and results', Icons.groups_rounded),
  finale('finale', 'The weekly ranking', Icons.emoji_events_rounded),
  arena('arena', 'The Arena', Icons.stadium_rounded),
  gacha('gacha', 'Summoning', Icons.auto_awesome_rounded),
  upgrades('upgrades', 'Duplicates and upgrades', Icons.collections_rounded),
  campaign('campaign', 'The campaign', Icons.map_rounded),
  tradingPost('trading-post', 'The Trading Post', Icons.storefront_rounded),
  trading('trading', 'Trading cards', Icons.swap_horiz_rounded),
  callsToArms('calls-to-arms', 'Calls to arms', Icons.flag_rounded),
  seasonRecap('season-recap', 'Season recaps', Icons.auto_awesome_rounded);

  const Tutorial(this.key, this.title, this.icon);

  /// Stored with the account once seen; lowercase letters, digits and dashes.
  final String key;
  final String title;
  final IconData icon;

  List<TutorialPage> get pages => switch (this) {
    welcome => [
      const TutorialPage(
        icon: Icons.today_rounded,
        title: 'A few minutes a day',
        text:
            'Every day you write a challenger title for a friend, draw the one someone wrote for you, '
            'boost a few of yesterday\'s challengers and send fighters against another. New steps unlock '
            'over the first days.',
      ),
      const TutorialPage(
        icon: Icons.star_rounded,
        title: 'Stars decide the fights',
        text:
            'Your fighters\' stars against the challenger\'s and the boosts it got the day before. You see '
            'the result as soon as you lock in your fighters.',
      ),
      const TutorialPage(
        icon: Icons.auto_awesome_rounded,
        title: 'Pull and collect',
        text:
            'Drawing a challenger earns a pull. The gacha pool holds everyone\'s setup drawings and the '
            'weekly heroes.',
      ),
      TutorialPage(
        icon: Icons.stars_rounded,
        title: 'Earn stars',
        text:
            'Writing a title earns ${StarRewards.prompt} stars, drawing a challenger ${StarRewards.challenger}, '
            'and beating a challenger the stars you beat it by. Tap your pulls at the top to see yours. Short of pulls when '
            'you summon? Stars top them up, ${StarRewards.pullPrice} stars a pull. Open "How to play" '
            'any time to see these intros again.',
      ),
    ],
    prompt => [
      const TutorialPage(
        icon: Icons.person_search_rounded,
        title: 'Who fits best?',
        text:
            'You get a description, e.g. "Who is a sauna regular?". Choose the friend who fits it best: '
            'anyone but you, and others may choose the same one.',
      ),
      TutorialPage(
        icon: Icons.title_rounded,
        title: 'Give them a title',
        text:
            'Up to ${CharacterCard.maxTitleLength} characters, for ${StarRewards.prompt} stars, and '
            '${StarRewards.leastPicked} more for a friend with a +${StarRewards.leastPicked} ★ badge: '
            'one of the players picked least this week. Tomorrow another player, picked at random, '
            'draws your challenger. If you skip, you draw a premade title yourself tomorrow.',
      ),
    ],
    draw => [
      TutorialPage(
        icon: Icons.timer_rounded,
        title:
            '${challengerDrawTime.inMinutes}:${(challengerDrawTime.inSeconds % 60).toString().padLeft(2, '0')} to draw',
        text:
            'Draw the title someone wrote for you yesterday, or a premade one if you wrote none. It becomes a ${_stars(Stars.challengerBase)} '
            'challenger for the others to fight, and earns you a pull and ${StarRewards.challenger} stars. '
            'Skip it, and you can\'t boost tomorrow.',
      ),
      TutorialPage(
        icon: Icons.bolt_rounded,
        title: 'Watch out for hurries',
        text:
            'Once a day every player can send a free hurry. When it hits, it takes '
            '${Hurries.cut.inSeconds}s of the time left, somewhere between ${Hurries.firstLeft.inSeconds}s and ${Hurries.lastLeft.inSeconds}s before the end. '
            'You only find out while drawing. '
            'Send yours from the hub.',
      ),
    ],
    boost => [
      TutorialPage(
        icon: Icons.keyboard_double_arrow_up_rounded,
        title: 'Boost the challengers',
        text:
            'From day ${LoopStep.boost} of the game, spread ${_stars(Boost.stars)} across up to ${Boost.challengers} of '
            'yesterday\'s challengers, never your own or the one you fight tomorrow. One can take them all.',
      ),
      TutorialPage(
        icon: Icons.shield_rounded,
        title: 'Make them tough',
        text:
            'Boost stars add to a challenger\'s ${_stars(Stars.challengerBase)}, and tomorrow someone fights '
            'it. Move your stars until the day is over; the ones you leave are spread evenly.',
      ),
      TutorialPage(
        icon: Icons.balance_rounded,
        title: 'A balance every week',
        text:
            'Each week, the boost stars change with how last week\'s fights went from Monday to Saturday. '
            'Heroes winning '
            '${[for (final (share, n) in WeeklyBoost.more) 'at least ${_percent(share)} give +$n ★'].join(', ')}; '
            '${[for (final (share, n) in WeeklyBoost.fewer) 'under ${_percent(share)} −$n ★'].join(', ')}. '
            'It takes ${WeeklyBoost.minFights} fights, and it adds up week after week, between '
            '${WeeklyBoost.minStars} and ${WeeklyBoost.maxStars} ★ a day. The new stars start on Sunday, as '
            'Sunday\'s challengers are fought in the new week. The week ranking shows this week\'s.',
      ),
    ],
    fight => [
      TutorialPage(
        icon: Icons.groups_rounded,
        title: 'Up to ${FightSetup.maxFighters} fighters',
        text:
            'From day ${LoopStep.fight} of the game, send fighters from your collection against a challenger drawn two '
            'days ago. Each brings its rarity\'s stars: '
            '${Rarity.values.map((r) => '${r.label} ${_stars(r.stars)}').join(', ')}.',
      ),
      TutorialPage(
        icon: Icons.balance_rounded,
        title: 'Beat its stars',
        text:
            'You need more stars than the challenger\'s ${_stars(Stars.challengerBase)} plus its boosts, '
            'which stay secret until you lock in; ties go to the challenger. The fight plays out right away, '
            'and a win earns a pull (one per challenger star in speed mode) and the stars you won by '
            '(up to ${Stars.victoryMax}) as stars of yours, shown under your pulls. When the challenger wins, '
            'its artist gets the stars it won by.',
      ),
      const TutorialPage(
        icon: Icons.replay_rounded,
        title: 'One more?',
        text:
            'After a win, press One more to fight another of today\'s challengers right away: double or '
            'nothing. Win and keep both wins, lose and both are lost, with their rewards. Twice a day at most, '
            'and the rewards wait until you stop. Once you go, you have to fight: leave and the rewards are '
            'lost. Not in speed mode.',
      ),
      const TutorialPage(
        icon: Icons.bedtime_rounded,
        title: 'Rest days',
        text:
            'After a fight a character rests: a day for a basic one, two for an adventurer, three for a '
            'hero and four for a legend. Their card shows when they\'re back.',
      ),
      const TutorialPage(
        icon: Icons.casino_rounded,
        title: 'Missed a day?',
        text:
            'Pick nobody and your strongest ready team goes for you once the day is over, but its wins earn nothing.',
      ),
    ],
    finale => const [
      TutorialPage(
        icon: Icons.emoji_events_rounded,
        title: 'Every week',
        text:
            'Once a week is over, its challengers are ranked by their stars: their own and the boost stars '
            'they got.',
      ),
      TutorialPage(
        icon: Icons.auto_awesome_rounded,
        title: 'A new hero',
        text:
            'On Monday the challenger with the most stars joins the gacha pool as a hero. Everyone can see the '
            'whole ranking from the hub.',
      ),
      TutorialPage(
        icon: Icons.people_alt_rounded,
        title: 'Player trophies',
        text:
            'Players are ranked too: Giant Slayer (fights won), Grand Artist (boost stars of your challengers), '
            'Addict (days in a row with every step done), Hurry Crew (hurries received) and Prompt Engineer '
            '(boost stars of the challengers drawn from your titles). Grand Artist and Prompt Engineer stay '
            'secret until the week is over. On Monday, every '
            'first place wins a trophy worth '
            '${StarRewards.weekStat} stars.',
      ),
    ],
    arena => [
      const TutorialPage(
        icon: Icons.stadium_rounded,
        title: "Last week's challengers",
        text:
            "Every week, the Arena holds last week's challengers, all but its weekly hero. Pick the better "
            'drawing of two, whatever their boosts were: drag the card toward it and let go. Can\'t decide? '
            "That's a draw.",
      ),
      TutorialPage(
        icon: Icons.star_rounded,
        title: 'Stars for voting',
        text:
            'Your first ${Arena.pack} votes of a day earn ${Arena.packStars} stars. Keep voting after them if you '
            'like, as long as matchups stay for every day\'s stars until Sunday. You never get a drawing of '
            'your own, and nobody sees who drew them.',
      ),
      TutorialPage(
        icon: Icons.emoji_events_rounded,
        title: 'Arena winners',
        text:
            "On Monday, the top ${Arena.maxWinners} by everyone's votes become Arena winners: "
            '${[for (final r in Arena.rarities) _stars(r.stars)].join(', ')}. They join the pool, rated up on '
            'the Arena banner for a week; the other challengers leave the Arena.',
      ),
      TutorialPage(
        icon: Icons.percent_rounded,
        title: 'Win rates',
        text:
            'The votes also set the next week\'s win rates: a vote for a challenger showing Sam over one showing '
            'Alex is a matchup Sam won against Alex. Clearly win your matchups against a player, with votes from '
            'at least ${WinRates.minVoters} players, for +${WinRates.stars} ★ in fights against them.',
      ),
    ],
    gacha => [
      TutorialPage(
        icon: Icons.confirmation_number_rounded,
        title: 'Pulls',
        text:
            'You start with ${GachaMachine.launchBonus} pulls and earn one for every challenger you draw and '
            'every fight you win. '
            'Each pull adds a character of the pool to your collection: the standard banner has the '
            'characters drawn during the setup and every crowned challenger, the weekly one from the first '
            'finale on the whole pool, with this week\'s heroes rated up, and the Arena one the same with the '
            'latest Arena winners.',
      ),
      TutorialPage(
        icon: Icons.percent_rounded,
        title: 'Rates and pity',
        text:
            '${Rarity.values.map((r) => '${_stars(r.stars)} ${GachaMachine.rates[r]}%').join(' · ')}. '
            'A ${_stars(Rarity.legend.stars)} is guaranteed within your first ${GachaMachine.beginnerWindow} '
            'pulls on the standard banner, and at the latest every ${GachaMachine.legendPity} pulls on any.',
      ),
    ],
    upgrades => [
      TutorialPage(
        icon: Icons.copy_all_rounded,
        title: 'Duplicates',
        text:
            'Pulling a character you own already gives you a duplicate. Spend them on the next upgrade of '
            'that character in your collection: each one costs more than the last, and the common characters '
            'take the most, up to ${UpgradeTree.costsFor(Rarity.basic).fold(0, (a, b) => a + b)} duplicates to '
            'max out.',
      ),
      TutorialPage(
        icon: Icons.auto_fix_high_rounded,
        title: 'Upgrades',
        text:
            '${UpgradeEffect.values.map((e) => e.label).join(', ')}: each rarity unlocks more of them, in '
            'that order, and for the element you choose fire, ice or storm.',
      ),
    ],
    campaign => [
      const TutorialPage(
        icon: Icons.public_rounded,
        title: 'A world a week',
        text:
            'Every finished week becomes a world once its Arena is decided: a stage per day of fights, against '
            "that week's challengers, presented by its Arena winner. Your heroes take them on, any time.",
      ),
      const TutorialPage(
        icon: Icons.flag_rounded,
        title: 'Clear the stages',
        text:
            'A stage is a row of fights, harder stage by stage. Win them all in a row to clear it and open the '
            'next. Ties go to the challengers, and a lost fight means trying the stage again, every hero back. '
            "A challenger's stars show where they come from: purple ones it was drawn with, yellow boost stars "
            'and red Arena stars.',
      ),
      TutorialPage(
        icon: Icons.groups_rounded,
        title: 'Pick your team',
        text:
            'Up to ${FightSetup.maxFighters} heroes a fight, no two portraying the same player, none a player '
            "the challengers portray, and each hero once per stage. The world's win rates count. Tap a "
            "greyed-out hero to see why it can't fight. Before a stage, you can borrow a hero another player "
            'shares; share one of yours on the Campaign screen: a first clear with it gets you '
            '${Campaign.supportStars} ★.',
      ),
      const TutorialPage(
        icon: Icons.whatshot_rounded,
        title: 'The boss',
        text:
            "A stage's last fight is its boss's: its top-rated challenger in the Arena, with an ability that "
            'changes it: Crowd, for one, gets +1 ★ for each hero you send. The stage page shows it, and the '
            'win rates, before you start.',
      ),
      TutorialPage(
        icon: Icons.military_tech_rounded,
        title: 'Pulls and medals',
        text:
            "A stage's first clear earns ${Campaign.stagePulls} pull. Its three medals earn stars once each: "
            'Photo Finish, every fight won by exactly 1 ★ (${CampaignMedal.photoFinish.stars} ★), its twist '
            '(${CampaignMedal.twist.stars} ★) and Thrifty, few heroes (${CampaignMedal.thrifty.stars} ★). Earn all '
            "three and the stage gives one card pack of its world's cards at the Trading Post: a single pack, "
            'none for one or two medals. Play a cleared stage again for the ones missing.',
      ),
    ],
    tradingPost => [
      const TutorialPage(
        icon: Icons.storefront_rounded,
        title: 'Every challenger a card',
        text:
            "A week after its campaign world opens, a week's challengers reach the Trading Post as cards: the "
            'bosses of its stages, the enemies they fight and the duds no stage uses.',
      ),
      TutorialPage(
        icon: Icons.inventory_2_rounded,
        title: 'A pack a day',
        text:
            'Every day brings a free pack of ${TradingPost.packSize} cards of the newest week that reached '
            'the Trading Post: the more stars a card has, the less often it comes. A pack waits ${TradingPost.packsKept} days for you, so you can '
            'skip a few days without losing any. Find your cards under Heroes, Cards.',
      ),
      TutorialPage(
        icon: Icons.workspace_premium_rounded,
        title: 'Duds, enemies and bosses',
        text:
            "A card's rarity is its type, what its challenger was in its world: a dud in a grey frame, an "
            'enemy in blue, a boss in red, the rarest. Its star marker shows its stars there, drawn, boost and '
            'Arena stars together: black up to ${StarBand.silver.from - 1} ★, silver from '
            '${StarBand.silver.from} ★, gold from ${StarBand.gold.from} ★ and orange silver from '
            '${StarBand.orange.from} ★.',
      ),
      const TutorialPage(
        icon: Icons.flag_rounded,
        title: 'Raise an army, trade cards',
        text:
            "Each week's crowned heroes send calls to arms: assemble the army one asks for with your cards, "
            'and the hero joins you. Trade cards with the other players for the ones you miss.',
      ),
    ],
    trading => [
      const TutorialPage(
        icon: Icons.swap_horiz_rounded,
        title: 'One card for one',
        text:
            'Missing a card? Tap New trade under Trades, or put up a trade for a wanted card from its call '
            "to arms: pick the card you want, then one of yours to give for it. Your trade joins the "
            "server's open trades.",
      ),
      TutorialPage(
        icon: Icons.handshake_rounded,
        title: 'Accept a trade',
        text:
            "Every player sees the open trades. Anyone who has the card wanted can accept: the two cards "
            'change hands at once, and accepting earns ${TradingPost.tradeAcceptStars} ★. The bell at the top tells you when someone wants a card you have, '
            'and when your trade was accepted.',
      ),
      TutorialPage(
        icon: Icons.timer_outlined,
        title: 'Open for ${TradingPost.tradeHours} hours',
        text:
            'A trade expires after ${TradingPost.tradeHours} hours. You can withdraw yours before, or renew '
            'it for another ${TradingPost.tradeHours}. You take part in up to ${TradingPost.tradesPerDay} trades '
            'a day, putting them up, renewing or accepting them. A card '
            'in one of your trades stays yours until '
            "it's traded: if it goes into an army first, the trade is cancelled.",
      ),
    ],
    callsToArms => [
      const TutorialPage(
        icon: Icons.flag_rounded,
        title: 'Heroes raising an army',
        text:
            "Three weeks after a week, its crowned heroes, the weekly hero and the Arena's top 3, send "
            "calls to arms. A call is for players who don't have its hero yet: assemble the army it asks "
            'for, and the hero joins you.',
      ),
      TutorialPage(
        icon: Icons.style_rounded,
        title: 'The army',
        text:
            '${Army.sizes[2]} to ${Army.sizes[4]} cards, the rarer the hero the more, all of the '
            "hero's own week and each of a different theme. Their stars add up to at least the "
            "call's target, and at least one boss leads them. Tap a slot to pick one of your cards for it.",
      ),
      const TutorialPage(
        icon: Icons.person_search_rounded,
        title: 'Wanted cards and orders',
        text:
            "Two wanted cards, the hero's comrades from its week, must join the army. The ones you have "
            'are in it from the start; missing one? Put up a trade for it. The orders ask for more, like cards portraying many different players or '
            'drawn by the hero\'s artist. Each rule ticks once your army meets it, and Find cards shows the '
            'cards that help with an order, yours and those to trade for.',
      ),
      const TutorialPage(
        icon: Icons.emoji_events_rounded,
        title: 'Send the army',
        text:
            "Once every rule is met, send it: its cards are used up, it beats the hero in a fight, and "
            'the hero joins your roster as a new hero. You answer each call once, and there\'s no deadline.',
      ),
    ],
    seasonRecap => [
      const TutorialPage(
        icon: Icons.auto_awesome_rounded,
        title: 'Your season, wrapped',
        text:
            'Every season is six weeks (season 1 has the launch week on top). Once the next one starts, '
            "the season's recap opens for good: your own season as a story. Your drawings, the boost "
            'stars they got and your biggest fan, your most boosted, your best win, your nemesis, who '
            "hurried you most and what's coming next. Tap the right of the screen to go on, the left to "
            'go back. Closing it the first time earns ${Seasons.recapPulls} pulls, as a thank-you.',
      ),
      const TutorialPage(
        icon: Icons.emoji_events_rounded,
        title: 'Season champions',
        text:
            "At the end, your season at a glance, and every player's season totals of the player stats "
            '(Addict: their longest streak of the season), the trophies they won in it, and its '
            'champions: the first places. Tap a drawing for its details. Every season\'s recap stays in '
            'the heroes menu, under Season highlights.',
      ),
    ],
  };
}

/// A share as a percentage, e.g. 60%.
String _percent(double share) => '${(share * 100).round()}%';
