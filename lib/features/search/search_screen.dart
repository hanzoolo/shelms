import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/handout_repo.dart';
import '../../data/repositories/name_rules.dart';
import '../../theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/feedback.dart';
import '../../widgets/glass.dart';
import '../handouts/handout_actions.dart';

/// Search across all handouts (SPEC §7 screen 6): by display name or the
/// original ELMS filename. Each result shows `Subject › Module`; tapping one
/// opens it (or offers Replace / Remove if its file is missing).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _field = TextEditingController();
  String _query = '';

  /// Results of the previous query, shown while the new one loads. Each
  /// query is a new provider that starts empty, so without this the list
  /// blinked blank for a frame on every key press.
  List<SearchHit> _lastHits = const [];

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim();
    return Stack(
      children: [
        const Positioned.fill(child: GlassBackground()),
        Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            flexibleSpace: const GlassBar(child: SizedBox.expand()),
            titleSpacing: 0,
            title: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: SizedBox(
                height: 44,
                child: TextField(
                  controller: _field,
                  // The keyboard opens right away: searching is the only
                  // thing to do here (DoD #4: find a handout in under 10 s).
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: 'Search handouts',
                    // Capsule-shaped field, as in iOS search bars.
                    contentPadding: EdgeInsets.zero,
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(22)),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(22)),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(22)),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.cancel_rounded, size: 18),
                            onPressed: () => setState(() {
                              _field.clear();
                              _query = '';
                            }),
                          ),
                  ),
                  onChanged: (text) => setState(() => _query = text),
                ),
              ),
            ),
          ),
          body: Builder(
            builder: (context) {
              final padding = EdgeInsets.fromLTRB(
                16,
                MediaQuery.paddingOf(context).top + 12,
                16,
                MediaQuery.paddingOf(context).bottom + 24,
              );
              if (query.isEmpty) {
                return const EmptyState(
                  icon: Icons.search_rounded,
                  title: 'Search all handouts',
                  message: 'By the name you gave it or its original filename.',
                );
              }
              return ref
                  .watch(searchResultsProvider(query))
                  .when(
                    // No old results: show nothing rather than a premature
                    // "no match".
                    loading: () => _lastHits.isEmpty
                        ? const SizedBox.shrink()
                        : _results(_lastHits, query, padding),
                    error: (e, _) => LoadError(what: 'results', error: e),
                    data: (hits) => _results(_lastHits = hits, query, padding),
                  );
            },
          ),
        ),
      ],
    );
  }

  Widget _results(List<SearchHit> hits, String query, EdgeInsets padding) =>
      hits.isEmpty
      ? EmptyState(
          icon: Icons.search_off_rounded,
          title: 'No handouts match “$query”',
        )
      : ListView.separated(
          padding: padding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: hits.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          // The screen's context and ref, not the row's:
          // deleting a missing-file result removes its row.
          itemBuilder: (_, i) => _ResultTile(
            hit: hits[i],
            query: query,
            onTap: () => openHandout(
              context,
              ref,
              hits[i].handout,
              handoutName(hits[i].subjectName, hits[i].handout.ownName),
            ),
          ),
        );
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.hit,
    required this.query,
    required this.onTap,
  });
  final SearchHit hit;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = hit.handout;
    // Full name, e.g. "Math – Limits" (D30).
    final name = handoutName(hit.subjectName, h.ownName);
    // If the name alone doesn't explain the match, the original filename
    // does: show it so the result makes sense.
    final words = query.toLowerCase().split(RegExp(r'\s+'));
    final matchedByFilename = !words.every(name.toLowerCase().contains);

    return GlassTile(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        leading: IconBadge(
          icon: Icons.description_rounded,
          color: AppColors.subject(
            hit.subjectId,
            Theme.of(context).brightness,
            hit.subjectColor,
          ),
        ),
        title: Text(name),
        subtitle: Text(
          [
            '${hit.subjectName} › ${hit.moduleName}',
            if (matchedByFilename) h.originalFilename,
          ].join('\n'),
        ),
        isThreeLine: matchedByFilename,
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onTap: onTap,
      ),
    );
  }
}
