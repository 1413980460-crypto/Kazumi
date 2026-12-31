import 'package:flutter/material.dart';

/// Use the available window, so the cover screen, landscape phones and
/// narrow split-screen windows keep the existing phone layout.
bool useTabletLayout(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android &&
    MediaQuery.sizeOf(context).shortestSide >= 560;

class TabletTitle extends StatelessWidget {
  const TabletTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -.35),
  );
}

/// The visible surface is small, while the padded button remains easy to tap.
class TabletAction extends StatelessWidget {
  const TabletAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tooltip,
    this.badge = 0,
  });
  final IconData icon;
  final String label;
  final String? tooltip;
  final int badge;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip ?? label,
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          backgroundColor: colors.surfaceContainer,
          foregroundColor: colors.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          minimumSize: const Size(48, 34),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        icon: Badge(
          isLabelVisible: badge > 0,
          label: Text('$badge'),
          child: Icon(icon, size: 17, color: onPressed == null ? null : colors.primary),
        ),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        onPressed: onPressed,
      ),
    );
  }
}
