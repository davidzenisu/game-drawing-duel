import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

final _termsPage = Uri.parse('https://drawing.zeni-su.com/terms');

/// Opens the terms of use in the browser.
Future<void> openTerms(BuildContext context) async {
  var opened = false;
  try {
    opened = await launchUrl(_termsPage, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Nothing can open it: say where it is.
  }
  if (opened || !context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('The terms of use are at $_termsPage')));
}

/// Leads to the terms of use, and asks to accept them and to confirm being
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
        onPressed: () => openTerms(context),
        icon: const Icon(Icons.open_in_new_rounded),
        label: const Text('Read the terms of use'),
      ),
    ],
  );
}
