import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

void tapFeedback() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    unawaited(SystemSound.play(SystemSoundType.click));
  }
}

VoidCallback? withFeedback(VoidCallback? action) => action == null
    ? null
    : () {
        tapFeedback();
        action();
      };

Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

class DetailPage extends StatelessWidget {
  const DetailPage({
    required this.title,
    required this.children,
    this.actions = const [],
    super.key,
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => FScaffold(
    header: FHeader.nested(
      title: Text(title),
      suffixes: actions,
      prefixes: [
        FHeaderAction.back(
          onPress: withFeedback(() => Navigator.of(context).pop()),
        ),
      ],
    ),
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: children,
        ),
      ),
    ),
  );
}
