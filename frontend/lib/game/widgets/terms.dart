import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// The website's pages the game leads to.
enum LegalPage {
  terms('The terms of use are', 'https://drawing.zeni-su.com/terms'),
  privacy('The privacy policy is', 'https://drawing.zeni-su.com/privacy');

  const LegalPage(this._subject, this._address);

  final String _subject;
  final String _address;
}

/// Opens [page] in the browser.
Future<void> openLegalPage(BuildContext context, LegalPage page) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(page._address), mode: LaunchMode.externalApplication);
  } catch (_) {
    // Nothing can open it: say where it is.
  }
  if (opened || !context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('${page._subject} at ${page._address}')));
}

/// Leads to the terms of use and the privacy policy, and asks to accept them and to confirm being
/// old enough. Never ticked on its own.
class AcceptTerms extends StatelessWidget {
  const AcceptTerms({super.key, required this.accepted, required this.onChanged});

  final bool accepted;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CheckboxListTile(
        value: accepted,
        onChanged: (value) => onChanged(value ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text("I'm 16 or older, and I accept the terms of use."),
      ),
      TextButton.icon(
        onPressed: () => openLegalPage(context, LegalPage.terms),
        icon: const Icon(Icons.open_in_new_rounded),
        label: const Text('Read the terms of use'),
      ),
      TextButton.icon(
        onPressed: () => openLegalPage(context, LegalPage.privacy),
        icon: const Icon(Icons.open_in_new_rounded),
        label: const Text('Read the privacy policy'),
      ),
    ],
  );
}
