import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/repositories/handout_repo.dart';
import '../../data/repositories/name_rules.dart';
import '../../theme.dart';
import '../../widgets/glass.dart';

/// Page to open at: the last page read (SPEC §3 Reader, "S" item), kept
/// inside the document. Falls back to page 1.
int initialPage({required int? lastPage, required int? pageCount}) {
  if (lastPage == null || lastPage < 1) return 1;
  if (pageCount != null && lastPage > pageCount) return pageCount;
  return lastPage;
}

/// Reads one handout with pdfrx (SPEC §7 screen 5). Zoom (pinch / double
/// tap) and scrolling come from PdfViewer; the right-hand thumb shows the
/// page and can be dragged to jump.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.handoutId});
  final int handoutId;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

enum _Status { loading, notFound, fileMissing, ready }

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  // Read once here: `dispose` still needs the repo to save the page.
  late final HandoutRepo _repo = ref.read(handoutRepoProvider);
  final _controller = PdfViewerController();

  _Status _status = _Status.loading;
  Handout? _handout;

  /// Full name for the title, e.g. "Math – Limits" (D30).
  String _name = '';
  File? _file;

  int? _currentPage;
  int? _savedPage;
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    // Load fresh from the DB rather than trusting the list's copy, so the
    // saved page is always the latest. getDetails also gives the subject's
    // name, which the title needs.
    final details = await _repo.getDetails(widget.handoutId);
    final handout = details?.handout;
    File? file;
    if (handout != null) {
      try {
        file = await ref
            .read(storageServiceProvider)
            .existingHandoutFile(handout.storedFilename);
      } catch (_) {
        file = null;
      }
    }
    if (!mounted) return;

    setState(() {
      _handout = handout;
      if (details != null) {
        _name = handoutName(details.subjectName, details.handout.ownName);
      }
      _file = file;
      _savedPage = handout?.lastPage;
      _status = handout == null
          ? _Status.notFound
          : file == null
          ? _Status.fileMissing
          : _Status.ready;
    });
    if (_status == _Status.ready) await _repo.markOpened(widget.handoutId);
  }

  void _onViewerReady(PdfDocument document, PdfViewerController controller) {
    final pages = document.pages.length;
    if (_handout!.pageCount != pages) {
      _repo.setPageCount(widget.handoutId, pages);
    }
  }

  void _onPageChanged(int? page) {
    if (page == null) return;
    _currentPage = page;
    // Save once the student stops on a page, not for every page flicked
    // past. At most the last half second is lost if the app is killed.
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _savePage);
  }

  void _savePage() {
    final page = _currentPage;
    if (page == null || page == _savedPage) return;
    _savedPage = page;
    _repo.saveLastPage(widget.handoutId, page);
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _savePage(); // leaving the reader: save right away
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Glass.of(context).background,
      appBar: AppBar(
        flexibleSpace: const GlassBar(blur: false, child: SizedBox.expand()),
        title: Text(_name),
      ),
      body: switch (_status) {
        _Status.loading => const Center(child: CupertinoActivityIndicator()),
        _Status.notFound => const ReaderMessage(
          icon: Icons.search_off_rounded,
          title: 'Handout not found',
          message: 'It may have been deleted.',
        ),
        // Normally the list catches this first and offers Replace / Remove;
        // this covers a file that vanished after the list checked it.
        _Status.fileMissing => const ReaderMessage(
          icon: Icons.broken_image_rounded,
          title: 'File missing',
          message:
              'The PDF for this handout is no longer in SHELMS’s storage, '
              'so it can’t be opened. Go back and tap it in the list to '
              'replace the file or remove the handout.',
        ),
        _Status.ready => PdfViewer.file(
          _file!.path,
          controller: _controller,
          initialPageNumber: initialPage(
            lastPage: _handout!.lastPage,
            pageCount: _handout!.pageCount,
          ),
          params: PdfViewerParams(
            // Theme background instead of pdfrx's plain grey; pages float on
            // it with a soft shadow.
            backgroundColor: dark
                ? const Color(0xFF15161C)
                : const Color(0xFFE6E7EE),
            margin: 12,
            pageDropShadow: BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.5 : 0.12),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
            onViewerReady: _onViewerReady,
            onPageChanged: _onPageChanged,
            // Corrupt or password-protected (SPEC §6): an error screen
            // with Back instead of pdfrx's default banner.
            errorBannerBuilder: (context, error, stackTrace, documentRef) =>
                const ReaderMessage(
                  icon: Icons.error_outline_rounded,
                  title: 'Can’t open this handout',
                  message:
                      'The PDF may be damaged or password-protected. '
                      'SHELMS can’t open password-protected PDFs yet.',
                ),
            viewerOverlayBuilder: (context, size, handleLinkTap) => [
              PdfViewerScrollThumb(
                controller: _controller,
                orientation: ScrollbarOrientation.right,
                thumbSize: const Size(84, 36),
                thumbBuilder: (context, thumbSize, pageNumber, controller) =>
                    _PageThumb(
                      page: pageNumber,
                      pageCount: controller.isReady
                          ? controller.pageCount
                          : null,
                    ),
              ),
            ],
          ),
        ),
      },
    );
  }
}

/// "3 / 12" on the draggable scroll thumb: the page indicator.
class _PageThumb extends StatelessWidget {
  const _PageThumb({required this.page, required this.pageCount});
  final int? page;
  final int? pageCount;

  @override
  Widget build(BuildContext context) {
    // Dark frosted pill with white text in both themes: it sits on a white
    // page, where a light glass pill had too little contrast.
    const shape = BorderRadius.all(Radius.circular(18));
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              color: Colors.black.withValues(alpha: 0.6),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.18),
                width: 0.8,
              ),
            ),
            // Shrinks to fit the fixed-size pill at large text sizes
            // (e.g. "120 / 120" at Extra large) instead of being cut off.
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  page == null ? '' : '$page / ${pageCount ?? '?'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen message with a Back button, for anything the reader can't
/// show (SPEC §6).
class ReaderMessage extends StatelessWidget {
  const ReaderMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Own background: inside PdfViewer the area behind it is the viewer's
    // colour, which made the text hard to read.
    return ColoredBox(
      color: Glass.of(context).background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassPanel(
                radius: 30,
                child: SizedBox(
                  width: 84,
                  height: 84,
                  child: Icon(icon, size: 40, color: theme.colorScheme.error),
                ),
              ),
              const SizedBox(height: 20),
              Text(title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 16),
                label: const Text('Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
