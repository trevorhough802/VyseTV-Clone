import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';

enum SubtitleSize {
  small('Small', 30),
  medium('Medium', 40),
  large('Large', 54),
  extraLarge('Extra large', 72);

  const SubtitleSize(this.label, this.fontSize);
  final String label;

  /// Font size on a 1920x1080 picture; smaller windows scale it down.
  final double fontSize;
}

enum SubtitleColor {
  white('White', Color(0xFFFFFFFF)),
  yellow('Yellow', Color(0xFFFFE45C)),
  ice('Ice blue', AppColors.ice),
  green('Green', Color(0xFF7CF29C)),
  grey('Soft grey', Color(0xFFC9CCD6));

  const SubtitleColor(this.label, this.color);
  final String label;
  final Color color;
}

enum SubtitleBackground {
  none('None'),
  shadow('Shadow'),
  box('Translucent box');

  const SubtitleBackground(this.label);
  final String label;
}

enum SubtitlePosition {
  low('Low', 0.02),
  standard('Standard', 0.045),
  raised('Raised', 0.12),
  high('High', 0.2);

  const SubtitlePosition(this.label, this.inset);
  final String label;

  /// Gap below the text as a share of the player's height.
  final double inset;
}

/// How subtitles look. The player draws the text itself (mpv only supplies
/// the words and their timing), so this is applied by [SubtitleCaption]
/// rather than through mpv's `sub-*` options.
@immutable
class SubtitleStyle {
  const SubtitleStyle({
    this.size = SubtitleSize.medium,
    this.color = SubtitleColor.white,
    this.background = SubtitleBackground.box,
    this.position = SubtitlePosition.standard,
    this.bold = true,
  });

  final SubtitleSize size;
  final SubtitleColor color;
  final SubtitleBackground background;
  final SubtitlePosition position;
  final bool bold;

  SubtitleStyle copyWith({
    SubtitleSize? size,
    SubtitleColor? color,
    SubtitleBackground? background,
    SubtitlePosition? position,
    bool? bold,
  }) => SubtitleStyle(
    size: size ?? this.size,
    color: color ?? this.color,
    background: background ?? this.background,
    position: position ?? this.position,
    bold: bold ?? this.bold,
  );

  Map<String, dynamic> toJson() => {
    'size': size.name,
    'color': color.name,
    'background': background.name,
    'position': position.name,
    'bold': bold,
  };

  /// Unknown or missing values fall back to the defaults.
  factory SubtitleStyle.fromJson(Map<String, dynamic> j) {
    const d = SubtitleStyle();
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    return SubtitleStyle(
      size: pick(SubtitleSize.values, j['size'], d.size),
      color: pick(SubtitleColor.values, j['color'], d.color),
      background: pick(
        SubtitleBackground.values,
        j['background'],
        d.background,
      ),
      position: pick(SubtitlePosition.values, j['position'], d.position),
      bold: j['bold'] is bool ? j['bold'] as bool : d.bold,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyle &&
      other.size == size &&
      other.color == color &&
      other.background == background &&
      other.position == position &&
      other.bold == bold;

  @override
  int get hashCode => Object.hash(size, color, background, position, bold);
}

/// The current profile's subtitle style.
class SubtitleStyleNotifier extends Notifier<SubtitleStyle> {
  static const prefsKey = 'player.subStyle';

  @override
  SubtitleStyle build() {
    final raw = ref
        .watch(sharedPrefsProvider)
        .getString(
          profileScoped(prefsKey, ref.watch(currentProfileIdProvider)),
        );
    if (raw == null) return const SubtitleStyle();
    try {
      return SubtitleStyle.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return const SubtitleStyle();
    }
  }

  void set(SubtitleStyle style) {
    ref
        .read(sharedPrefsProvider)
        .setString(
          profileScoped(prefsKey, ref.read(currentProfileIdProvider)),
          jsonEncode(style.toJson()),
        );
    state = style;
  }
}

final subtitleStyleProvider =
    NotifierProvider<SubtitleStyleNotifier, SubtitleStyle>(
      SubtitleStyleNotifier.new,
    );

/// How much to scale text drawn for a 1080p picture into [size]. Follows
/// the picture's area, but never drops below half so subtitles stay
/// readable on phones.
double subtitleScale(Size size) =>
    sqrt(size.width * size.height / (1920 * 1080)).clamp(0.5, 1.5);

/// Subtitle text drawn in [style].
class SubtitleCaption extends StatelessWidget {
  const SubtitleCaption({
    super.key,
    required this.text,
    required this.style,
    this.scale = 1,
  });
  final String text;
  final SubtitleStyle style;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final fontSize = style.size.fontSize * scale;
    final caption = Text(
      text,
      textAlign: TextAlign.center,
      // Sized for the picture, not for the app's UI text.
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: fontSize,
        height: 1.3,
        color: style.color.color,
        fontWeight: style.bold ? FontWeight.w600 : FontWeight.w400,
        shadows: style.background == SubtitleBackground.shadow
            ? [
                // A tight dark edge plus a soft drop shadow.
                for (final o in const [
                  Offset(-1, -1),
                  Offset(1, -1),
                  Offset(-1, 1),
                  Offset(1, 1),
                ])
                  Shadow(
                    offset: o * (fontSize / 28),
                    blurRadius: fontSize / 20,
                    color: Colors.black,
                  ),
                Shadow(
                  offset: Offset(0, fontSize / 14),
                  blurRadius: fontSize / 4,
                  color: const Color(0xCC000000),
                ),
              ]
            : null,
      ),
    );
    if (style.background != SubtitleBackground.box) return caption;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x99000000),
        borderRadius: BorderRadius.circular(fontSize * 0.25),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: fontSize * 0.4,
          vertical: fontSize * 0.12,
        ),
        child: caption,
      ),
    );
  }
}

/// Draws the player's current subtitle [lines] over the video, lifted
/// clear of the controls by at least [minBottom].
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({
    super.key,
    required this.lines,
    required this.style,
    this.minBottom = 0,
  });
  final List<String> lines;
  final SubtitleStyle style;
  final double minBottom;

  @override
  Widget build(BuildContext context) {
    final text = [
      for (final l in lines)
        if (l.trim().isNotEmpty) l.trim(),
    ].join('\n');
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => AnimatedPadding(
          duration: Motion.base,
          curve: Motion.emphasized,
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            max(minBottom, box.maxHeight * style.position.inset),
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: text.isEmpty
                ? const SizedBox.shrink()
                : SubtitleCaption(
                    text: text,
                    style: style,
                    scale: subtitleScale(box.biggest),
                  ),
          ),
        ),
      ),
    );
  }
}
