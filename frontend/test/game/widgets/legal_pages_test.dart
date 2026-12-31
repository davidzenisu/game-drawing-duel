import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/widgets/account_menu.dart';
import 'package:frontend/game/widgets/terms.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../helpers.dart';

class _Launcher extends UrlLauncherPlatform {
  final opened = <String>[];
  bool works = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return works;
  }
}

void main() {
  late _Launcher launcher;

  setUp(() {
    final before = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher = _Launcher();
    addTearDown(() => UrlLauncherPlatform.instance = before);
  });

  const pages = {
    'Terms of use': 'https://drawing.zeni-su.com/terms',
    'Privacy policy': 'https://drawing.zeni-su.com/privacy',
  };

  testWidgets('the account menu leads to the terms and the privacy policy', (tester) async {
    final game = await launchedGame();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [AccountMenu(session: game)]),
        ),
      ),
    );
    for (final MapEntry(key: title, value: address) in pages.entries) {
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(launcher.opened.last, address);
    }
  });

  testWidgets('both can be read before accepting, or found when nothing opens them', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AcceptTerms(accepted: false, onChanged: (_) {})),
      ),
    );
    await tester.tap(find.text('Read the terms of use'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [pages['Terms of use']]);

    launcher.works = false;
    await tester.tap(find.text('Read the privacy policy'));
    await tester.pumpAndSettle();
    expect(find.text('The privacy policy is at ${pages['Privacy policy']}'), findsOneWidget);
  });

  test('the website has every page', () {
    for (final address in pages.values) {
      expect(File('web/${Uri.parse(address).path.substring(1)}.html').existsSync(), isTrue);
    }
  });
}
