// Tab Favorit: grid WorkCard yang sama dengan Katalog.
import 'package:flutter/material.dart';

import '../app_deps.dart';
import 'detail_page.dart';
import 'theme.dart';
import 'widgets.dart';

class FavoritesTab extends StatelessWidget {
  const FavoritesTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        final works = deps.store.favoriteWorks;
        if (works.isEmpty) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
            children: const [
              SizedBox(height: 32),
              Center(
                child: Text(
                  'Belum ada favorit. Ketuk ikon hati pada work untuk '
                  'menyimpannya di sini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: WebColors.dim, fontSize: 14),
                ),
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 1200
                    ? 6
                    : constraints.maxWidth >= 900
                        ? 4
                        : constraints.maxWidth >= 600
                            ? 3
                            : 2;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 16,
                    childAspectRatio: 0.5,
                  ),
                  itemCount: works.length,
                  itemBuilder: (context, i) {
                    final work = works[i];
                    return WorkCard(
                      deps: deps,
                      work: work,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DetailPage(deps: deps, work: work),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }
}
