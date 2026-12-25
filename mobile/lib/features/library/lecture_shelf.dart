import 'package:flutter/material.dart';
import '../../app/shared.dart';

/// The public navigation list contains no lecture content or account data.
class LectureShelf extends StatelessWidget {
  const LectureShelf({super.key, required this.onOpen});
  final ValueChanged<String> onOpen;

  static const _subjects = {
    'anatomy': '口腔解剖生理学',
    'pathology': '口腔组织病理学',
    'endo': '牙体牙髓病学',
    'perio': '牙周病学',
    'mucosa': '口腔黏膜病学',
    'surgery': '口腔颌面外科学',
    'prostho': '口腔修复学',
    'ortho': '口腔正畸学',
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: box(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(usesEnglish ? 'Course notes' : '八科讲义',
                      style: const TextStyle(
                          fontSize: 21, fontWeight: FontWeight.w700)),
                  TextButton(
                      key: const ValueKey('lectures-index'),
                      onPressed: () => onOpen('/lectures/'),
                      child: Text(usesEnglish ? 'All contents' : '查看总目录')),
                ]),
            Text(
                usesEnglish
                    ? 'Read online in HTML. The first 20 pages of each course are free. VIP includes full access at no extra charge.'
                    : 'HTML 在线阅读 · 每科前 20 页免费试读\nVIP 可阅读全文，无需额外付费。',
                style: TextStyle(
                    color: colors.onSurfaceVariant, fontSize: 13, height: 1.6)),
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, constraints) {
              final minWidth = (usesEnglish ? 244 : 134) * scale;
              final maxWidth = constraints.maxWidth;
              final count = maxWidth >= minWidth * 4 + 24
                  ? 4
                  : maxWidth >= minWidth * 2 + 8
                      ? 2
                      : 1;
              return Wrap(spacing: 8, runSpacing: 8, children: [
                for (final subject in _subjects.entries)
                  SizedBox(
                    width: (maxWidth - (count - 1) * 8) / count,
                    child: TextButton(
                        key: ValueKey('lecture-${subject.key}'),
                        style: TextButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            visualDensity: VisualDensity.standard,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                            backgroundColor: colors.primary.withAlpha(19)),
                        onPressed: () => onOpen('/lectures/#/${subject.key}'),
                        child: Text(tr(subject.value),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600))),
                  ),
              ]);
            })
          ],
        )));
  }
}
