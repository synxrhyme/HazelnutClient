import 'package:flutter/material.dart';
import 'package:hazelnut_ui/theme.dart';

/// Kopf der Haupt-Tabs (Nebel Stein): großer Titel links, optionale Aktion rechts, keine Linie.
class StandardAppBar extends StatelessWidget implements PreferredSizeWidget {
  const StandardAppBar({
    super.key,
    required this.theme,
    required this.title,
    required this.leading,
    this.trailing,
  });

  final CustomColors theme;
  final String title;
  final Widget? leading;
  final Widget? trailing;

  @override
  Size get preferredSize => const Size.fromHeight(84);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 28, 12, 4),
        // Feste Höhe, damit eine Aktion rechts den Titel nicht verschiebt.
        child: SizedBox(
          height: 48,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leading != null) leading!,
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}
