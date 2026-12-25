import '../../models.dart';
import 'exam_year_catalog.dart';

/// A catalogue is a view of the loaded bank, never another copy of its content.
class QuestionCatalog {
  static const minimumQuestions = 50;
  static final _chapterNumber = RegExp(
      r'^\s*第?\s*([0-9]+|[一二三四五六七八九]?十[一二三四五六七八九]?|[一二三四五六七八九])\s*[、章]');
  static const _digits = '零一二三四五六七八九';
  final List<Question> all;
  final String mode;
  late final List<Question> _inMode = all
      .where((q) => q.modes.contains(mode))
      .map((q) => q.chapterFor(mode) == q.chapter
          ? q
          : Question({...q.data, 'chapter': q.chapterFor(mode)}))
      .toList();
  late final Map<String, List<Question>> _materials = _groupMaterials();
  Map<String, List<Question>> _groupMaterials() {
    final groups = <String, List<Question>>{};
    for (final q in _inMode) {
      if (q.data['isDemo'] == false)
        groups.putIfAbsent(q.subject, () => []).add(q);
    }
    return groups;
  }

  QuestionCatalog(List<Question> questions, this.mode)
      : all = {for (final q in questions) q.id: q}.values.toList();
  List<Question> get inMode => _inMode;
  late final List<String> subjects =
      List.unmodifiable(all.map((q) => q.subject).toSet());
  List<Question> material(String subject) => _materials[subject] ?? [];
  bool available(String subject) =>
      material(subject).length >= minimumQuestions;
  late final List<Question> learnable = List.unmodifiable(inMode
      .where((q) => q.data['isDemo'] == false && available(q.subject)));
  String get countLabel => '本机 ${all.length} 题 · $mode可练 ${learnable.length} 题';

  /// Also accept imported chapters such as 第18章 and 二十一、.
  static int chapterOrder(String chapter) {
    if (chapter.startsWith('总论')) return 0;
    final number = _chapterNumber.firstMatch(chapter)?.group(1);
    if (number == null) return 1 << 20;
    final numeric = int.tryParse(number);
    if (numeric != null) return numeric;
    final parts = number.split('十');
    if (parts.length == 1) return _digits.indexOf(number);
    final tens = parts.first.isEmpty ? 1 : _digits.indexOf(parts.first);
    final units = parts.last.isEmpty ? 0 : _digits.indexOf(parts.last);
    return tens * 10 + units;
  }

  static List<String> sortedChapters(Iterable<String> chapters) {
    final values = chapters.toList();
    values.sort((a, b) {
      final order = chapterOrder(a).compareTo(chapterOrder(b));
      return order != 0 ? order : a.compareTo(b);
    });
    return values;
  }

  static String sourceLabel(Question q) {
    if (q.data['isDemo'] == true) return '演示题';
    if (q.data['sourceType'] == 'past_paper')
      return ExamYearCatalog.verifiedPaper(q) ? '真题' : '真题来源待核验';
    if (q.data['sourceType'] == 'recalled_paper') return '考生回忆题';
    if (q.data['sourceType'] == 'open_dataset') return '开放数据练习题';
    if (q.data['sourceType'] == 'user_material') return '资料整理题';
    if (q.data['sourceType'] == 'mock') return '模拟练习题';
    return '来源待核验';
  }

  static String statusSummary(List<Question> questions) =>
      '${questions.map(sourceLabel).toSet().join(' / ')} · ${questions.map(reviewLabel).toSet().join(' / ')}';

  static String reviewLabel(Question q) =>
      q.data['reviewStatus'] == 'approved' &&
              q.data['citation']?['verified'] == true &&
              q.data['reviewer'] != null &&
              q.data['reviewedAt'] != null
          ? '已审核'
          : '待审核';
}
