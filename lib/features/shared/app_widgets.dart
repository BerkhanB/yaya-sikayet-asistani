import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';

/// Scrolling page content with the same edges everywhere and, if needed, the
/// main button always in reach at the bottom.
class AppPageBody extends StatelessWidget {
  final List<Widget> children;
  final Widget? bottom;

  /// Stays in place above the scrolling part, e.g. the photo.
  final Widget? top;

  /// Builds only what is on screen. Not for forms: a field that is not built is
  /// not checked either.
  final bool isLongList;

  /// Free space at the end, so the round camera button covers nothing.
  final bool isUnderCameraButton;

  /// The part that waits for the user. An arrow shows the way while it is out
  /// of view.
  final GlobalKey? nextStep;

  const AppPageBody({
    super.key,
    required this.children,
    this.bottom,
    this.top,
    this.isLongList = false,
    this.isUnderCameraButton = false,
    this.nextStep,
  });

  EdgeInsets get _edges => EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.gap,
        AppSpacing.page,
        isUnderCameraButton ? 56 : 24,
      );

  @override
  Widget build(BuildContext context) => Column(
        children: [
          ?top,
          Expanded(
            child: isLongList
                ? ListView.separated(
                    padding: _edges,
                    itemCount: children.length,
                    itemBuilder: (_, i) => children[i],
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.gap),
                  )
                : NextStepArrow(
                    step: nextStep,
                    child: SizedBox(
                      width: double.infinity,
                      child: SingleChildScrollView(
                        padding: _edges,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpacing.gap,
                          children: children,
                        ),
                      ),
                    ),
                  ),
          ),
          if (bottom != null)
            Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.gap,
                  AppSpacing.page,
                  AppSpacing.gap,
                ),
                child: SizedBox(width: double.infinity, child: bottom),
              ),
            ),
        ],
      );
}

/// Goes around a [Scaffold]. Messages appear at its lower edge; where
/// [hasButton] the main button is there, they stay just above it, so that it
/// can be tapped again at once.
class MessagePlace extends StatelessWidget {
  final bool hasButton;
  final Widget child;

  const MessagePlace({super.key, required this.hasButton, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          insetPadding: EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.gap,
            AppSpacing.page,
            hasButton ? 84 : AppSpacing.gap,
          ),
        ),
      ),
      child: child,
    );
  }
}

/// A page of its own with a title and [AppPageBody].
class AppPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? bottom;
  final Widget? top;
  final GlobalKey? nextStep;

  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.bottom,
    this.top,
    this.nextStep,
  });

  @override
  Widget build(BuildContext context) => MessagePlace(
        hasButton: bottom != null,
        child: Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            top: false,
            child: AppPageBody(
              top: top,
              bottom: bottom,
              nextStep: nextStep,
              children: children,
            ),
          ),
        ),
      );
}

/// The one question a step asks, with an optional explanation.
class PageQuestion extends StatelessWidget {
  final String text;
  final String? hint;

  const PageQuestion(this.text, {super.key, this.hint});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: theme.textTheme.headlineSmall),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              hint!,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// Where [part] lies in the visible part of its page.
({double top, double bottom, double height})? _placeOf(BuildContext part) {
  final page = Scrollable.maybeOf(part)?.context.findRenderObject();
  final box = part.findRenderObject();
  if (page is! RenderBox || box is! RenderBox) return null;
  if (!page.hasSize || !box.hasSize) return null;
  final top = box.localToGlobal(Offset.zero, ancestor: page).dy;
  return (top: top, bottom: top + box.size.height, height: page.size.height);
}

/// Scrolls the page to the part the user has to look at, unless all of it can
/// be seen already.
void scrollToPart(BuildContext? part) {
  if (part == null) return;
  final place = _placeOf(part);
  if (place != null && place.top >= 0 && place.bottom <= place.height) return;
  // Answers alone are shown with what they are about above them.
  final isSmall =
      place != null && place.bottom - place.top < place.height * 0.35;
  Scrollable.ensureVisible(
    part,
    alignment: isSmall ? 0.5 : 0.05,
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeInOut,
  );
}

/// Small arrow at the edge of a page while [step] is out of view, as on the map
/// of a game. [step] is best the answers themselves, not the text above them.
class NextStepArrow extends StatefulWidget {
  final GlobalKey? step;
  final Widget child;

  const NextStepArrow({super.key, required this.step, required this.child});

  @override
  State<NextStepArrow> createState() => _NextStepArrowState();
}

class _NextStepArrowState extends State<NextStepArrow> {
  /// -1 above the screen, 1 below it, 0 in view.
  int _side = 0;
  bool _isScrolling = false;

  @override
  void initState() {
    super.initState();
    _lookLater();
  }

  @override
  void didUpdateWidget(NextStepArrow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _lookLater();
  }

  /// Asks for a frame: when a page stops scrolling, none is coming by itself.
  void _lookLater() => WidgetsBinding.instance
    ..addPostFrameCallback((_) => _look())
    ..ensureVisualUpdate();

  void _look() {
    if (!mounted) return;
    final part = widget.step?.currentContext;
    final place = part == null ? null : _placeOf(part);
    final side = place == null
        ? 0
        : place.top > place.height - 48
            ? 1
            : (place.bottom < 48 ? -1 : 0);
    // While the page moves, the arrow may go away but not come up.
    if (side == _side || (_isScrolling && side != 0)) return;
    setState(() => _side = side);
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    // Others also come after the end, so only these two count.
    if (notification is ScrollStartNotification) _isScrolling = true;
    if (notification is ScrollEndNotification) _isScrolling = false;
    _lookLater();
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned.fill(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                _lookLater();
                return false;
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: widget.child,
              ),
            ),
          ),
          if (_side != 0)
            Positioned(
              left: AppSpacing.page,
              right: AppSpacing.page,
              top: _side < 0 ? AppSpacing.gap : null,
              bottom: _side > 0 ? AppSpacing.gap : null,
              child: Center(
                // Comes up slowly, so it never flashes before the page scrolls.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 600),
                  curve: const Interval(0.6, 1),
                  builder: (_, opacity, child) =>
                      Opacity(opacity: opacity, child: child),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      // Blue like the bars that ask for something, so it is
                      // not taken for the button of the page.
                      backgroundColor: Theme.of(context).colorScheme.tertiary,
                      foregroundColor: Theme.of(context).colorScheme.onTertiary,
                      shape: const StadiumBorder(),
                      elevation: 4,
                    ),
                    onPressed: () =>
                        scrollToPart(widget.step?.currentContext),
                    icon: Icon(
                      _side > 0 ? Icons.arrow_downward : Icons.arrow_upward,
                    ),
                    label: const Text('Sonraki adım'),
                  ),
                ),
              ),
            ),
        ],
      );
}

/// The answer under [text]. When marked, it gets a frame around it, as on the
/// official forms. The text stays plain, so only the answer looks like a button.
class MarkedAnswer extends StatelessWidget {
  final bool isMarked;

  /// Its line is kept when it is empty, so nothing moves once it is marked.
  final String text;
  final TextAlign textAlign;

  /// Corners of [child].
  final double radius;
  final Widget child;

  const MarkedAnswer({
    super.key,
    required this.isMarked,
    required this.text,
    required this.radius,
    required this.child,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.tertiary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Semantics(
          liveRegion: isMarked,
          child: Text(
            text,
            textAlign: textAlign,
            style: isMarked
                ? theme.textTheme.titleSmall?.copyWith(color: color)
                : null,
          ),
        ),
        DecoratedBox(
          decoration: !isMarked
              ? const BoxDecoration()
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  // Drawn outside with a small gap, so it takes no room.
                  border: Border.all(color: color, width: 3, strokeAlign: 3),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.22),
                      spreadRadius: 9,
                    ),
                  ],
                ),
          child: child,
        ),
      ],
    );
  }
}

/// Coloured line that says what the user has to do with the thing under it.
class NoticeBar extends StatelessWidget {
  final NoticeTone tone;
  final String text;
  final IconData icon;

  const NoticeBar({
    super.key,
    required this.tone,
    required this.text,
    this.icon = Icons.error_outline,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (background, foreground) = tone.colors(theme.colorScheme);
    return ColoredBox(
      color: background,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.radius,
          vertical: AppSpacing.gap,
        ),
        child: Row(
          children: [
            Icon(icon, color: foreground),
            const SizedBox(width: AppSpacing.gap),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style:
                      theme.textTheme.titleMedium?.copyWith(color: foreground),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card that groups what belongs together.
class AppPanel extends StatelessWidget {
  final List<Widget> children;

  /// Highlights the card and says in a coloured bar what the user has to do.
  final (NoticeTone, String)? notice;

  const AppPanel({super.key, required this.children, this.notice});

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.radius,
        vertical: AppSpacing.gap,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
    final notice = this.notice;
    if (notice == null) return Card(child: content);

    final (tone, message) = notice;
    final (background, _) = tone.colors(Theme.of(context).colorScheme);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        side: BorderSide(color: background, width: 3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoticeBar(tone: tone, text: message),
          content,
        ],
      ),
    );
  }
}

/// Name of one part of a card. Its button sits at the right edge, on the same
/// line as the name, and changes only this part.
class PartHeader extends StatelessWidget {
  final String title;
  final String? action;

  /// Full wording for screen readers, where "Değiştir" alone says too little.
  final String? semanticAction;
  final VoidCallback? onPressed;

  const PartHeader(
    this.title, {
    super.key,
    this.action,
    this.semanticAction,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          if (action != null && onPressed != null)
            TextButton(
              // No empty space at the right, so the text ends at the edge.
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(left: 16),
                minimumSize: const Size(48, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: Alignment.centerRight,
              ),
              onPressed: onPressed,
              child: Text(action!, semanticsLabel: semanticAction),
            ),
        ],
      ),
    );
  }
}

/// Whether a part of the complaint is ready. Something optional that is missing
/// is offered, never shown as an error.
enum PartState {
  done(Icons.check_circle_outline, 'Tamam'),
  attention(Icons.error_outline, 'Kontrol edin'),
  add(Icons.add_circle_outline, 'İsteğe bağlı'),
  busy(Icons.hourglass_empty, 'Bekleyin');

  final IconData icon;
  final String label;

  const PartState(this.icon, this.label);
}

/// One part of the complaint in a few lines. What needs the user is written in
/// a coloured bar, with its answers in [children].
class SummaryRow extends StatelessWidget {
  final PartState state;
  final String title;
  final String? value;
  final String? detail;
  final String? action;
  final String? semanticAction;
  final VoidCallback? onPressed;
  final (NoticeTone, String)? notice;
  final List<Widget> children;

  const SummaryRow({
    super.key,
    required this.state,
    required this.title,
    this.value,
    this.detail,
    this.action,
    this.semanticAction,
    this.onPressed,
    this.notice,
    this.children = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notice case (final tone, final message)?)
          NoticeBar(tone: tone, text: message),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.radius,
            vertical: 6,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: state == PartState.busy
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Icon(
                        state.icon,
                        size: 22,
                        semanticLabel: state.label,
                        color: switch (state) {
                          PartState.done => colors.primary,
                          PartState.attention => colors.tertiary,
                          _ => colors.onSurfaceVariant,
                        },
                      ),
              ),
              const SizedBox(width: AppSpacing.gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PartHeader(
                      title,
                      action: action,
                      semanticAction: semanticAction,
                      onPressed: onPressed,
                    ),
                    if (value != null)
                      Text(value!, style: theme.textTheme.titleMedium),
                    if (detail?.isNotEmpty ?? false)
                      Text(
                        detail!,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ...children,
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Rows of one card with a line between them.
class RowsCard extends StatelessWidget {
  final List<Widget> rows;

  const RowsCard({super.key, required this.rows});

  @override
  Widget build(BuildContext context) => Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) const Divider(height: 1),
              row,
            ],
          ],
        ),
      );
}

/// Opens and closes what is written under it or above it.
class MoreButton extends StatelessWidget {
  final bool isOpen;
  final String open;
  final String close;
  final VoidCallback onPressed;

  const MoreButton({
    super.key,
    required this.isOpen,
    required this.open,
    required this.close,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.only(right: 16),
          alignment: Alignment.centerLeft,
        ),
        onPressed: onPressed,
        icon: Icon(isOpen ? Icons.expand_less : Icons.expand_more),
        label: Text(isOpen ? close : open),
      );
}

/// One of several answers of equal weight; all look and behave the same.
class ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const ChoiceTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        minTileHeight: 68,
        leading: Icon(icon, color: theme.colorScheme.primary),
        title: Text(title, style: theme.textTheme.titleMedium),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

/// What a coloured message means; the same colours everywhere.
enum NoticeTone {
  info,
  success,
  attention,
  error;

  (Color background, Color foreground) colors(ColorScheme scheme) =>
      switch (this) {
        info => (scheme.secondaryContainer, scheme.onSecondaryContainer),
        success => (scheme.primaryContainer, scheme.onPrimaryContainer),
        attention => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
        error => (scheme.errorContainer, scheme.onErrorContainer),
      };
}

/// Message card, optionally with buttons that answer it.
class NoticeCard extends StatelessWidget {
  final NoticeTone tone;
  final String? title;
  final String? text;
  final List<Widget> actions;

  const NoticeCard({
    super.key,
    this.tone = NoticeTone.info,
    this.title,
    this.text,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (background, foreground) = tone.colors(theme.colorScheme);
    return Card(
      color: background,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.radius),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null)
                Text(
                  title!,
                  style:
                      theme.textTheme.titleMedium?.copyWith(color: foreground),
                ),
              if (text != null)
                Text(
                  text!,
                  style:
                      theme.textTheme.bodyMedium?.copyWith(color: foreground),
                ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.gap),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Official text in its own frame, ready to be read or selected.
class TextFrame extends StatelessWidget {
  final String text;

  const TextFrame(this.text, {super.key});

  @override
  Widget build(BuildContext context) => AppPanel(
        children: [SelectableText(text)],
      );
}

/// Long text shown by its first lines, with a button under it for the rest.
class ExpandableText extends StatefulWidget {
  static const int previewLines = 4;

  final String text;

  /// Shows the whole text from the start; the user can still close it.
  final bool startsOpen;

  const ExpandableText(this.text, {super.key, this.startsOpen = false});

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  late bool _open = widget.startsOpen;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context)
        .style
        .merge(Theme.of(context).textTheme.bodyMedium);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: ExpandableText.previewLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final isLong = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: _open ? null : ExpandableText.previewLines,
              overflow: _open ? null : TextOverflow.ellipsis,
            ),
            if (isLong)
              MoreButton(
                isOpen: _open,
                open: 'Tamamını oku',
                close: 'Kısalt',
                onPressed: () => setState(() => _open = !_open),
              ),
          ],
        );
      },
    );
  }
}

/// Small square picture of a complaint; [bytes] is null when it is gone.
class PhotoThumb extends StatelessWidget {
  static const double size = 80;

  final Uint8List? bytes;
  final String label;

  /// Stands in for a missing picture.
  final IconData missingIcon;

  const PhotoThumb({
    super.key,
    required this.bytes,
    required this.label,
    this.missingIcon = Icons.image_not_supported_outlined,
  });

  @override
  Widget build(BuildContext context) {
    final missing = SizedBox.square(
      dimension: size,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Icon(missingIcon, semanticLabel: label),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
      child: switch (bytes) {
        null => missing,
        final bytes => Image.memory(
            bytes,
            width: size,
            height: size,
            cacheHeight: 240,
            fit: BoxFit.cover,
            semanticLabel: label,
            errorBuilder: (_, _, _) => missing,
          ),
      },
    );
  }
}
