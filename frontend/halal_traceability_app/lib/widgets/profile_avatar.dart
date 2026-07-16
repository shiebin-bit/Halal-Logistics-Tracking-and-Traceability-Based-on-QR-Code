import 'package:flutter/material.dart';

/// A profile image that always falls back to readable initials or a role icon.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.displayName,
    required this.accentColor,
    this.imageProvider,
    this.size = 40,
    this.fallbackIcon,
    this.borderColor,
  });

  final String displayName;
  final Color accentColor;
  final ImageProvider? imageProvider;
  final double size;
  final IconData? fallbackIcon;
  final Color? borderColor;

  String get _initials {
    final words = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);

    if (words.isEmpty) return '?';
    if (words.length == 1) {
      return words.first.substring(0, 1).toUpperCase();
    }
    return '${words.first[0]}${words.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: accentColor.withValues(alpha: 0.12),
      child: Center(
        child: fallbackIcon != null
            ? Icon(fallbackIcon, color: accentColor, size: size * 0.5)
            : Text(
                _initials,
                style: TextStyle(
                  color: accentColor,
                  fontSize: size * 0.34,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );

    return Semantics(
      image: true,
      label: 'Profile photo for $displayName',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: borderColor ?? accentColor.withValues(alpha: 0.28),
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: imageProvider == null
            ? fallback
            : Image(
                image: imageProvider!,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => fallback,
              ),
      ),
    );
  }
}
