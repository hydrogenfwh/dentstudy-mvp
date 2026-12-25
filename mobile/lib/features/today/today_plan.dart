import 'dart:math';
import '../../store.dart';
import '../../models.dart';
import '../statistics/learning_metrics.dart';

class TodayPlan {
  static const _minutesPerQuestion = 1.5;
  static const quickBudget = 20;
  static int estimate(int count) => (count * _minutesPerQuestion).ceil();

  // Keep the original order and the full daily plan. The normal practice
  // entry point still applies its own eligibility and quota checks.
  List<Question> quickSet(List<Question> remaining) {
    if (remaining.isEmpty || store.mode != '考研') return const [];
    final limit = min(quickBudget ~/ _minutesPerQuestion,
        min(store.remainingPractice, store.remainingNew));
    return remaining
        .where((q) =>
            q.answer != null &&
            q.data['options'] is Map &&
            q.acceptsAnswer(q.answer))
        .take(limit)
        .toList();
  }

  static const _strategy = 'independent-new-v1';
  final StudyStore store;
  TodayPlan(this.store);

  TodayReview? _review;

  TodayReview get review {
    final current = _review;
    final learning = store.learning;
    final day = store.today;
    if (current != null &&
        identical(current.metrics.learning, learning) &&
        current.day == day) {
      return current;
    }
    return _review = TodayReview._(store, learning, day);
  }

  List<Map<String, dynamic>> get sortedDrafts =>
      store.drafts.values.toList()
        ..sort((a, b) => (b['savedAt'] as String? ?? '')
            .compareTo(a['savedAt'] as String? ?? ''));

  Map<String, dynamic>? get todayDraft =>
      sortedDrafts.where((d) => d['kind'] == 'today').firstOrNull;

  Map<String, dynamic>? get nextDraft {
    final drafts = sortedDrafts;
    return drafts.where((d) => d['kind'] == 'today').firstOrNull ??
        drafts.firstOrNull;
  }

  int remainingIn(Map<String, dynamic> d) {
    final ids = Set<String>.from(d['questionIds'] ?? []);
    ids.removeAll(List<String>.from(d['saved'] ?? []));
    return store.resolveQuestions(ids).length;
  }

  Future<void> ensure({bool next = false}) async {
    final current = store.dailyPlan;
    if (!next &&
        current?['day'] == store.today &&
        current?['mode'] == store.mode &&
        current?['bankSize'] == store.questions.length &&
        current?['settingsAt'] == store.settingsUpdatedAt &&
        current?['strategy'] == _strategy) return;
    final state = store.learning;
    // New study and review are deliberately independent: a due review is a
    // strong reminder, never a lock that prevents the learner from opening
    // today's fresh-question plan.
    final newCount = min(store.remainingNew, store.remainingPractice);
    final fresh = store.catalog.learnable
        .where((q) => state.states[q.id]?.lastDay == null)
        .take(newCount)
        .toList();
    await store.savePlan({
      'day': store.today,
      'mode': store.mode,
      'bankSize': store.questions.length,
      'settingsAt': store.settingsUpdatedAt,
      'strategy': _strategy,
      'reviewIds': const <String>[],
      'newIds': fresh.map((q) => q.id).toList()
    });
  }

  List<Question> _questions(String key) =>
      store.resolveQuestions(store.dailyPlan?[key] as List? ?? []);
  List<Question> get reviews => _questions('reviewIds');
  List<Question> get fresh => _questions('newIds');
  List<Question> get remainingReviews {
    final assigned = reviews;
    if (assigned.isEmpty) return assigned;
    final dueIds = store.due.map((q) => q.id).toSet();
    return assigned.where((q) => dueIds.contains(q.id)).toList();
  }

  List<Question> get remainingNew =>
      fresh.where((q) => store.learning.states[q.id]?.lastDay == null).toList();
  int get total => reviews.length + fresh.length;
  int get completed => total - remainingReviews.length - remainingNew.length;
  int get minutes =>
      estimate(remainingReviews.length + remainingNew.length);
}

// Only cache derived history. Goals, plan contents, unfinished sessions and
// eligibility still come from the current store on every build and tap.
class TodayReview {
  final String day;
  final LearningMetrics metrics;
  final List<Question> yesterday;
  final int dueCount;

  TodayReview._(StudyStore store, LearningState learning, this.day)
      : metrics = LearningMetrics(learning, store.questions),
        yesterday = store.yesterdayQuestions,
        dueCount = store.due.length;

  late final _active = metrics.activeMistakes(metrics.questions);
  late final recentWrong = [..._active]..sort((a, b) =>
      (metrics.learning.states[b.id]?.lastDay ?? '')
          .compareTo(metrics.learning.states[a.id]?.lastDay ?? ''));
  late final justWrong = _active.where(metrics.isWrongToday).toList();
  late final repeated = _active
      .where((q) => !metrics.isWrongToday(q) && metrics.isRepeatedMistake(q))
      .toList();
  late final yesterdayWrong = yesterday
      .where((q) => metrics.learning.states[q.id]?.wrong == true)
      .toList();
  late final weak = metrics.weakChapters;
  late final streak = metrics.streak;
}
