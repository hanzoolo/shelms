import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../theme.dart';
import '../../widgets/glass.dart';

/// Icons a student can choose for a subject (D27). The key is what the
/// database stores, so keys must never be renamed; new icons can be added.
const subjectIcons = <String, IconData>{
  'book': Icons.menu_book_rounded,
  'calculate': Icons.calculate_rounded,
  'functions': Icons.functions_rounded,
  'science': Icons.science_rounded,
  'biotech': Icons.biotech_rounded,
  'code': Icons.code_rounded,
  'computer': Icons.computer_rounded,
  'storage': Icons.storage_rounded,
  'language': Icons.language_rounded,
  'translate': Icons.translate_rounded,
  'history': Icons.history_edu_rounded,
  'palette': Icons.palette_rounded,
  'music': Icons.music_note_rounded,
  'sports': Icons.sports_basketball_rounded,
  'psychology': Icons.psychology_rounded,
  'business': Icons.business_center_rounded,
  'law': Icons.gavel_rounded,
  'economics': Icons.trending_up_rounded,
  'globe': Icons.public_rounded,
  'nature': Icons.eco_rounded,
  'engineering': Icons.engineering_rounded,
  'architecture': Icons.architecture_rounded,
  'health': Icons.medical_services_rounded,
  'school': Icons.school_rounded,
};

/// The icon a subject shows; the book if none (or an unknown one) is set.
IconData subjectIcon(String? key) =>
    subjectIcons[key] ?? Icons.menu_book_rounded;

/// A saved subject's badge: its photo, or its icon on its colour.
class SubjectBadge extends StatelessWidget {
  const SubjectBadge({super.key, required this.subject, this.size = 34});
  final Subject subject;
  final double size;

  @override
  Widget build(BuildContext context) => SubjectLookBadge(
    icon: subject.icon,
    color: AppColors.subject(
      subject.id,
      Theme.of(context).brightness,
      subject.color,
    ),
    imageFilename: subject.imageFilename,
    size: size,
  );
}

/// The badge for any look, also one not saved yet (the editor's preview).
class SubjectLookBadge extends ConsumerWidget {
  const SubjectLookBadge({
    super.key,
    required this.icon,
    required this.color,
    required this.imageFilename,
    this.size = 34,
  });

  final String? icon;
  final Color color;
  final String? imageFilename;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final iconBadge = IconBadge(
      icon: subjectIcon(icon),
      color: color,
      size: size,
    );
    final photo = imageFilename;
    final dir = ref.watch(subjectImagesDirProvider).value;
    if (photo == null || dir == null) return iconBadge;

    final radius = BorderRadius.circular(size * 0.28);
    return Container(
      width: size,
      height: size,
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.file(
          File('${dir.path}/$photo'),
          width: size,
          height: size,
          // Stored photos are already small (short side 256 px), so they
          // are decoded as they are and cropped to a square here.
          fit: BoxFit.cover,
          gaplessPlayback: true,
          // Photo file gone (should not happen): show the icon instead.
          errorBuilder: (_, _, _) => iconBadge,
        ),
      ),
    );
  }
}
