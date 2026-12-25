import 'package:flutter/material.dart';
import '../../app/shared.dart';
import '../../models.dart';
import '../practice/practice_request.dart';
import '../library/question_preview.dart';
import '../library/question_search.dart';
import '../statistics/learning_metrics.dart';

class NotebooksPage extends StatefulWidget {
  static const subjectDetail = RouteSettings(name: 'notebook-subject-detail');

  final StartPractice onStart;
  final String initialKind;
  const NotebooksPage(
      {super.key, required this.onStart, this.initialKind = '错题'})
      : assert(initialKind == '错题' ||
            initialKind == '收藏' ||
            initialKind == '疑问题' ||
            initialKind == '笔记');
  @override
  State<NotebooksPage> createState() => _NotebooksPageState();
}

class _NotebooksPageState extends State<NotebooksPage> {
  late String kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    final state = store.learning;
    final groups = <String, List<Question>>{
      '错题': [],
      '收藏': [],
      '疑问题': [],
      '笔记': [],
    };
    // Keep bank order in the other tabs. Only group the user's marked items.
    if (state.states.isNotEmpty) {
      for (final q in store.questions) {
        final item = state.states[q.id];
        if (item == null) continue;
        if (item.wrong) groups['错题']!.add(q);
        if (item.favorite) groups['收藏']!.add(q);
        if (item.grade == 'guessed') groups['疑问题']!.add(q);
        if (item.note.trim().isNotEmpty) groups['笔记']!.add(q);
      }
    }
    final header = <Widget>[
      heading(tr('我的题本'),
          sub: kind == '疑问题' ? tr('疑问题为最近一次标记“蒙对／不稳”的题目') : null),
      Wrap(spacing: 8, children: [
        for (final e in groups.entries)
          ChoiceChip(
            label: Text('${tr(e.key)} ${e.value.length}'),
            selected: kind == e.key,
            onSelected: (_) => setState(() => kind = e.key),
          ),
      ]),
    ];
    if (kind != '错题') {
      return _NotebookList(
          key: ValueKey((store.userId, kind)),
          kind: kind,
          items: groups[kind]!,
          header: header,
          onStart: widget.onStart);
    }

    final counts = <String, int>{};
    for (final q in groups['错题']!) {
      counts[q.subject] = (counts[q.subject] ?? 0) + 1;
    }
    final subjects = counts.entries.toList()
      ..sort((a, b) {
        final order = b.value.compareTo(a.value);
        return order == 0 ? a.key.compareTo(b.key) : order;
      });
    return PageBody(children: [
      ...header,
      if (subjects.isEmpty) ...[
        heading(tr('还没有错题')),
        Text(tr('学习中的标记会保存在这里。')),
      ] else ...[
        heading(usesEnglish ? 'Mistakes by subject' : '按科目查看错题'),
        for (final entry in subjects)
          studyCard(
              child: ListTile(
                  key: ValueKey('wrong-subject:${entry.key}'),
                  title: Text(tr(entry.key),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    pill(usesEnglish ? '${entry.value}' : '${entry.value} 题'),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right),
                  ]),
                  onTap: () => _openSubject(entry.key))),
      ],
    ]);
  }

  void _openSubject(String name) {
    final start = widget.onStart;
    Navigator.push<void>(
        context,
        MaterialPageRoute(
          settings: NotebooksPage.subjectDetail,
          builder: (_) => Scaffold(
            appBar:
                AppBar(title: Text(tr(name), overflow: TextOverflow.ellipsis)),
            body: ListenableBuilder(
              listenable: store,
              builder: (_, __) {
                // Re-read the active account after returning from a question or practice.
                final state = store.learning;
                final wrong = store
                    .resolveQuestions(state.states.keys)
                    .where(
                        (q) => q.subject == name && state.states[q.id]!.wrong)
                    .toList();
                final metrics = LearningMetrics(state, wrong);
                final active = metrics.activeMistakes(wrong);
                final recovered = wrong
                    .where(metrics.isRecoveredMistake)
                    .toList()
                  ..sort((a, b) => (state.states[b.id]?.lastDay ?? '')
                      .compareTo(state.states[a.id]?.lastDay ?? ''));
                return _NotebookList(
                    key: ValueKey(store.userId),
                    kind: '错题',
                    onStart: start,
                    items: [...active, ...recovered],
                    metrics: metrics);
              },
            ),
          ),
        ));
  }
}

class _NotebookList extends StatefulWidget {
  final List<Widget> header;
  final List<Question> items;
  final String kind;
  final StartPractice onStart;
  final LearningMetrics? metrics;
  const _NotebookList(
      {super.key,
      this.header = const [],
      required this.kind,
      required this.items,
      required this.onStart,
      this.metrics});

  @override
  State<_NotebookList> createState() => _NotebookListState();
}

class _NotebookListState extends State<_NotebookList> {
  String get kind => widget.kind;
  String subject = '全部', chapter = '全部', keyword = '';
  String type = '全部', tag = '全部', school = '全部', year = '全部';
  bool filtering = false;
  int shown = 20;
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = store.learning;
    final source = widget.items;
    final matches = keyword.isEmpty
        ? null
        : QuestionSearchIndex(source).search(keyword).map((q) => q.id).toSet();
    final qs = source
        .where((q) =>
            (subject == '全部' || q.subject == subject) &&
            (chapter == '全部' || q.chapter == chapter) &&
            (type == '全部' || q.type == type) &&
            (tag == '全部' || q.tags.contains(tag)) &&
            (school == '全部' || q.data['school'] == school) &&
            (year == '全部' || q.data['year'].toString() == year) &&
            (matches == null || matches.contains(q.id)))
        .toList();
    var newSlots = store.remainingNew;
    late final learnable = store.catalog.learnable.map((q) => q.id).toSet();
    final practice = qs
        .where((q) {
          if (state.states[q.id]?.lastDay != null) return true;
          if (!learnable.contains(q.id) || newSlots == 0) return false;
          newSlots--;
          return true;
        })
        .take(store.remainingPractice)
        .toList();
    final count = practice.length;
    return PageBody(children: [
      ...widget.header,
      if (kind == '笔记') _noteTopics(source),
      const SizedBox(height: 12),
      OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        children: [
          Text(
              usesEnglish
                  ? '${qs.length} ${qs.length == 1 ? "question" : "questions"}'
                  : '$kind ${qs.length} 题',
              style: Theme.of(context).textTheme.titleMedium),
          TextButton.icon(
              key: const ValueKey('notebook-filter'),
              onPressed: () => setState(() => filtering = !filtering),
              icon: const Icon(Icons.filter_list),
              label: Text(tr(filtering ? '收起筛选' : '筛选'))),
        ],
      ),
      if (filtering) ...[
        TextField(
            controller: search,
            decoration: InputDecoration(labelText: tr('搜索题干、选项、解析或考点')),
            onChanged: (v) => setState(() {
                  keyword = v.trim();
                  shown = 20;
                })),
        if (kind != '错题')
          _select(tr('学科'), subject, source.map((q) => q.subject).toSet(), (v) {
            subject = v;
            chapter = '全部';
          }),
        _select(
            tr('章节'),
            chapter,
            source
                .where((q) => subject == '全部' || q.subject == subject)
                .map((q) => q.chapter)
                .toSet(),
            (v) => chapter = v),
        _select(
            tr('题型'), type, source.map((q) => q.type).toSet(), (v) => type = v),
        _select(tr('标签'), tag, source.expand((q) => q.tags).toSet(),
            (v) => tag = v),
        _select(
            tr('院校'),
            school,
            source.map((q) => q.data['school']).whereType<String>().toSet(),
            (v) => school = v),
        _select(
            tr('年份'),
            year,
            source
                .map((q) => q.data['year'])
                .where((y) => y != null)
                .map((y) => '$y')
                .toSet(),
            (v) => year = v),
      ],
      const SizedBox(height: 12),
      if (source.isNotEmpty)
        FilledButton(
            onPressed: count == 0
                ? null
                : () => widget.onStart(
                    PracticeRequest(practice, review: true, label: '$kind巩固')),
            child: Text(tr('练习 $count 题 · 预计 ${(count * 1.5).ceil()} 分钟'))),
      if (qs.isEmpty) ...[
        heading(tr(source.isEmpty ? '还没有$kind' : '没有匹配的题目')),
        if (source.isEmpty)
          Text(tr('学习中的标记会保存在这里。'))
        else
          TextButton(onPressed: _clear, child: Text(tr('清空筛选')))
      ] else
        for (final q in qs.take(shown))
          studyCard(
              child: ListTile(
                  title: Text(q.stem,
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_subtitle(q)),
                  trailing: kind == '错题'
                      ? IconButton(
                          tooltip: tr('移出错题本，保留复习排期'),
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => safely(context,
                              () => store.add(q.id, 'removeWrong', null)))
                      : null,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => QuestionPreviewPage(
                              questions: qs,
                              initialQuestionId: q.id,
                              title: '${tr(kind)}${tr('解析')}'))))),
      if (qs.length > shown)
        TextButton(
            onPressed: () => setState(() => shown += 20),
            child: Text(tr('再显示 20 题')))
    ]);
  }

  Widget _select(String label, String value, Set<String> values,
          void Function(String) change) =>
      Padding(
          padding: const EdgeInsets.only(top: 10),
          child: DropdownButtonFormField<String>(
              key: ValueKey('$label:$value'),
              initialValue: value,
              isExpanded: true,
              decoration: InputDecoration(labelText: label),
              items: {'全部', ...values, value}
                  .map((s) => DropdownMenuItem(
                      value: s,
                      child: Text(tr(s), overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) => setState(() {
                    change(v!);
                    shown = 20;
                  })));
  void _clear() => setState(() {
        subject = chapter = type = tag = school = year = '全部';
        keyword = '';
        search.clear();
        shown = 20;
      });

  String _mistakeLabel(Question question, LearningMetrics metrics) {
    if (metrics.isRecoveredMistake(question))
      return usesEnglish ? 'Mastered' : '已掌握，可归档';
    if (metrics.isWrongToday(question))
      return usesEnglish ? 'Missed today' : '今日刚错，优先订正';
    final times = metrics.wrongAttempts(question);
    if (usesEnglish)
      return times >= 2 ? 'Missed $times times' : 'Review needed';
    return times >= 2 ? '已错 $times 次，重点巩固' : '待巩固';
  }

  String _subtitle(Question question) {
    if (kind == '错题') {
      return '${question.chapter} · ${_mistakeLabel(question, widget.metrics!)}';
    }
    if (kind == '笔记') {
      final note = store.learning.states[question.id]?.note.trim() ?? '';
      return '${question.subject} · ${question.chapter}\n笔记：$note';
    }
    return '${question.subject} · ${question.chapter}';
  }

  Widget _noteTopics(List<Question> notes) {
    final counts = <String, int>{};
    for (final question in notes) {
      for (final topic in question.tags) {
        counts[topic] = (counts[topic] ?? 0) + 1;
      }
    }
    final topics = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Padding(
        padding: const EdgeInsets.only(top: 14),
        child:
            box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('知识点笔记'), style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 7),
          Text(tr('共 ${notes.length} 道题留下笔记；下方按题目自带考点聚合，便于考前回看。')),
          if (topics.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
                spacing: 6,
                runSpacing: 6,
                children: topics
                    .take(8)
                    .map((entry) =>
                        Chip(label: Text('${entry.key} ${entry.value}')))
                    .toList())
          ] else ...[
            const SizedBox(height: 7),
            Text(tr('这些题暂未配置考点标签，仍可逐题回看笔记。'),
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant))
          ]
        ])));
  }
}
