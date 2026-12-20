import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../screens/trades_screen.dart';
import '../tutorials.dart';
import 'game_action.dart';
import 'tutorial_dialog.dart';
import 'ticket_chip.dart';

/// App bar button opening the notification board; its badge counts the
/// gifts waiting to be accepted and the trades you can accept.
class NotificationBoardButton extends StatelessWidget {
  const NotificationBoardButton({super.key, required this.session});

  final GameSession session;

  @override
  Widget build(BuildContext context) {
    final waiting = session.gifts.length + _tradeOffers(session);
    return IconButton(
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => NotificationBoard(session: session),
      ),
      tooltip: waiting == 0 ? 'Notifications' : 'Notifications ($waiting new)',
      icon: Badge(
        isLabelVisible: waiting > 0,
        label: Text('$waiting'),
        child: Icon(
          waiting > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
        ),
      ),
    );
  }
}

/// The other players' trades you can accept.
int _tradeOffers(GameSession session) => session.tradingPost?.tradeOffers ?? 0;

/// What's new for you: the other players' trades you can accept (the way
/// to them), and the gifts waiting to be accepted, each with its message,
/// pulls and stars (or just a message, to mark as read). Their pulls and
/// stars count once accepted.
class NotificationBoard extends StatelessWidget {
  const NotificationBoard({super.key, required this.session});

  final GameSession session;

  Future<void> _acceptAll(BuildContext context) async {
    for (final gift in [...session.gifts]) {
      if (!context.mounted || !await runGameAction(context, () => session.acceptGift(gift))) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final gifts = session.gifts;
        final offers = _tradeOffers(session);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Row(
                    children: [
                      Expanded(child: Text('Notifications', style: textTheme.titleLarge)),
                      if (gifts.length > 1)
                        BusyButton.text(
                          onPressed: () => _acceptAll(context),
                          icon: const Icon(Icons.done_all_rounded),
                          child: const Text('Accept all'),
                        ),
                    ],
                  ),
                ),
                if (offers > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Theme.of(context).colorScheme.tertiary,
                          foregroundColor: Theme.of(context).colorScheme.onTertiary,
                          child: const Icon(Icons.swap_horiz_rounded),
                        ),
                        title: Text(
                          offers == 1 ? 'A trade you can accept' : '$offers trades you can accept',
                        ),
                        subtitle: const Text('Someone wants a card you have.'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          final navigator = Navigator.of(context)..pop();
                          await showTutorialOnce(navigator.context, session, Tutorial.trading);
                          navigator.push(
                            MaterialPageRoute<void>(
                              builder: (_) => TradesScreen(controller: session),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                if (gifts.isEmpty && offers == 0)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 32),
                    child: Text(
                      'Nothing new. Gifts and news show up here.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: gifts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _GiftCard(session: session, gift: gifts[i]),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GiftCard extends StatelessWidget {
  const _GiftCard({required this.session, required this.gift});

  final GameSession session;
  final Gift gift;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: gift.justMessage
                  ? Theme.of(context).colorScheme.primary
                  : AppPalette.ticket,
              foregroundColor: Colors.white,
              child: Icon(gift.justMessage ? Icons.mail_rounded : Icons.card_giftcard_rounded),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(gift.message, style: textTheme.bodyLarge),
                  if (!gift.justMessage) ...[
                    const SizedBox(height: 2),
                    Text(
                      PullsReceived.label(pulls: gift.pulls, stars: gift.stars),
                      style: textTheme.labelLarge?.copyWith(
                        color: AppPalette.ticket,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            BusyButton(
              onPressed: () => runGameAction(context, () => session.acceptGift(gift)),
              child: Text(gift.justMessage ? 'OK' : 'Accept'),
            ),
          ],
        ),
      ),
    );
  }
}
