import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../models.dart';
import '../../app/shared.dart';
import '../statistics/learning_metrics.dart';
import '../practice/practice_request.dart';
import 'question_preview.dart';
import 'catalog.dart';
import 'question_search_page.dart';
import 'exam_year_catalog.dart';
import 'exam_year_page.dart';
import 'material_collection_page.dart';
import 'school_library_page.dart';
import 'lecture_shelf.dart';
import 'lecture_link_stub.dart'
    if (dart.library.js_interop) 'lecture_link_web.dart';

class LibraryPage extends StatefulWidget {
  final StartPractice onStart;
  final ValueChanged<bool>? onSubpageChanged;
  const LibraryPage({super.key, required this.onStart, this.onSubpageChanged});
  @override
  State<LibraryPage> createState() => LibraryPageState();
}

class LibraryPageState extends State<LibraryPage> {
  String? subject, chapter;
  int shown = 20;
  String previousMode = '';
  bool choosingTrack = true;

  void returnToTracks() {
    setState(() {
      choosingTrack = true;
      subject = chapter = null;
      shown = 20;
    });
    widget.onSubpageChanged?.call(false);
  }

  bool back() {
    if (choosingTrack) return false;
    setState(() {
      if (chapter != null) {
        chapter = null;
      } else if (subject != null) {
        subject = null;
      } else {
        choosingTrack = true;
        widget.onSubpageChanged?.call(false);
      }
      shown = 20;
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (previousMode != store.mode) {
      subject = null;
      chapter = null;
      previousMode = store.mode;
    }
    if (choosingTrack) {
      return PageBody(children: [
        heading(tr('题库'), sub: tr('选择学习方向')),
        for (final mode in ['考研', '本科期末', '执医']) _trackCard(mode),
        if (kIsWeb) const LectureShelf(onOpen: openLecture),
      ]);
    }
    final catalog = store.catalog;
    final metrics = LearningMetrics(store.learning, store.questions);
    if (subject == null) {
      final available = catalog.subjects.where(catalog.available).toList();
      final building = catalog.subjects
          .where((s) => !catalog.available(s) && catalog.material(s).isNotEmpty)
          .toList();
      return PageBody(
          key: PageStorageKey('library:${store.mode}:subjects'),
          children: [
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: back,
                    icon: const Icon(Icons.arrow_back),
                    label: Text(tr('全部分类')))),
            heading('${store.mode}题库', sub: catalog.countLabel),
            if (store.mode == '考研')
              renweiCollectionEntry(context,
                  mode: store.mode, onStart: widget.onStart),
            if (store.mode == '考研')
              studyCard(
                  child: ListTile(
                      key: const ValueKey('library-school-entry'),
                      leading: Icon(Icons.school_outlined,
                          color: Theme.of(context).colorScheme.primary),
                      title: Text(tr('按学校分类')),
                      subtitle: Text(tr('查看各院校历年回忆题与资料包')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const SchoolLibraryPage())))),
            _searchEntry(),
            const SizedBox(height: 12),
            if (catalog.all.isEmpty)
              box(Row(children: [
                Icon(Icons.inventory_2_outlined),
                SizedBox(width: 12),
                Expanded(
                    child: Text(
                        tr('当前未收录内置题目。你仍可在“我的”导入自己的 JSON、Word 或 TXT 题库后练习。'))),
              ])),
            if (catalog.all.isEmpty) const SizedBox(height: 12),
            if (store.mode == '执医') ...[
              _yearsEntry(),
              heading(tr('按学科练习')),
            ],
            for (final name in available) ...[
              studyCard(
                  child: ListTile(
                      contentPadding: const EdgeInsets.all(18),
                      title: Text(tr(name),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(usesEnglish
                          ? '${catalog.material(name).length} questions · ${catalog.material(name).map((q) => q.chapter).toSet().length} chapters\n${tr(metrics.masteryLabel(catalog.material(name)))} · studied ${metrics.learned(catalog.material(name))} · accuracy ${tr(LearningMetrics.percent(metrics.accuracy(catalog.material(name))))} · due ${metrics.due(catalog.material(name))}'
                          : '${catalog.material(name).length} 题 · ${catalog.material(name).map((q) => q.chapter).toSet().length} 章\n'
                              '${metrics.masteryLabel(catalog.material(name))} · 已学 ${metrics.learned(catalog.material(name))} · 正确率 ${LearningMetrics.percent(metrics.accuracy(catalog.material(name)))} · 待复习 ${metrics.due(catalog.material(name))}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(() => subject = name))),
              const SizedBox(height: 8)
            ],
            if (building.isNotEmpty)
              heading(tr('题库建设中'), sub: tr('当前方向资料题不足 50 道，暂未开放常规练习')),
            for (final name in building)
              ListTile(
                  leading: const Icon(Icons.hourglass_empty),
                  title: Text(tr(name)),
                  subtitle:
                      Text('${catalog.material(name).length} 道资料题 · 题库建设中'),
                  trailing: catalog.material(name).isEmpty
                      ? null
                      : TextButton(
                          key: ValueKey('building-preview-$name'),
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => QuestionPreviewPage(
                                      questions: catalog.material(name),
                                      title: '$name · 已收录题目'))),
                          child: Text(tr('查看已收录')))),
            const SizedBox(height: 16),
            OutlinedButton.icon(
                onPressed: catalog.learnable.isEmpty ? null : _papers,
                icon: const Icon(Icons.timer_outlined),
                label: Text(tr('套卷练习')))
          ]);
    }
    final qs = catalog.material(subject!);
    final selectedQuestions =
        chapter == null ? qs : qs.where((q) => q.chapter == chapter).toList();
    final chapters =
        QuestionCatalog.sortedChapters(qs.map((q) => q.chapter).toSet());
    return PageBody(
        key: PageStorageKey('library:${store.mode}:$subject:$chapter'),
        children: [
          OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              children: [
                TextButton.icon(
                    onPressed: back,
                    icon: const Icon(Icons.arrow_back),
                    label: Text(tr(chapter == null ? '全部学科' : '章节目录'))),
                TextButton.icon(
                    onPressed: selectedQuestions.isEmpty
                        ? null
                        : () => _chooseMode(selectedQuestions),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(tr('开始练习')))
              ]),
          heading(chapter ?? tr(subject!),
              sub: chapter == null ? metrics.masteryDetail(qs) : tr(subject!)),
          _searchEntry(),
          const SizedBox(height: 12),
          if (selectedQuestions.isEmpty)
            Text(tr('当前目录暂无题目，请返回选择其他章节。'))
          else if (chapter == null)
            for (final name in chapters)
              _chapter(
                  name, qs.where((q) => q.chapter == name).toList(), metrics)
          else ...[
            _actions(selectedQuestions),
            const SizedBox(height: 14),
            for (final q in selectedQuestions.take(shown))
              studyCard(
                  child: ListTile(
                      title: Text(q.stem,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(q.type),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _preview(selectedQuestions,
                          initialQuestionId: q.id))),
            if (selectedQuestions.length > shown)
              TextButton(
                  onPressed: () => setState(() => shown += 20),
                  child: Text('再显示 20 题')),
          ]
        ]);
  }

  Widget _trackCard(String mode) {
    final catalog = store.catalogFor(mode);
    final count = catalog.learnable.length;
    final subjects = catalog.subjects.where(catalog.available).length;
    return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: studyCard(
            child: ListTile(
                key: ValueKey('library-track-$mode'),
                contentPadding: const EdgeInsets.all(20),
                leading: Icon(
                    switch (mode) {
                      '考研' => Icons.school_outlined,
                      '本科期末' => Icons.menu_book_outlined,
                      _ => Icons.medical_services_outlined,
                    },
                    color: Theme.of(context).colorScheme.primary),
                title: Text(tr(mode),
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.bold)),
                subtitle: Text(
                    tr(count == 0 ? '题库建设中' : '$count 道可练 · $subjects 个学科')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => safely(context, () async {
                      await store.setMode(mode);
                      if (mounted)
                        setState(() {
                          subject = chapter = null;
                          shown = 20;
                          choosingTrack = false;
                        });
                      if (mounted) widget.onSubpageChanged?.call(true);
                    }))));
  }

  Widget _yearsEntry() {
    final archive = ExamYearCatalog(store.questions, store.mode);
    return studyCard(
        child: ListTile(
            leading: const Icon(Icons.calendar_month_outlined),
            title: Text(tr('真题/模拟题')),
            subtitle: Text(tr(archive.years.isEmpty
                ? (archive.pendingCount > 0
                    ? '${archive.pendingCount} 题 · 按资料浏览'
                    : '整理中 · 按年份浏览')
                : '${archive.years.length} 个年份 · 按年份浏览')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => ExamYearPage(
                        mode: store.mode, onStart: widget.onStart)))));
  }

  Future<void> _chooseMode(List<Question> qs) async {
    final mode = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
                child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(padding: EdgeInsets.all(20), child: Text('选择练习模式')),
              for (final entry
                  in {'deep': '逐题深度', 'batch': '批量练习', 'speed': '速刷'}.entries)
                ListTile(
                    title: Text(entry.value),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(c, entry.key))
            ]))));
    if (mode != null && mounted)
      widget.onStart(PracticeRequest(qs,
          mode: mode,
          label: chapter == null ? subject! : '$subject · $chapter'));
  }

  Widget _chapter(String name, List<Question> qs, LearningMetrics metrics) =>
      studyCard(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(name),
                        subtitle: Text(
                            '${metrics.masteryLabel(qs)} · 已学 ${metrics.learned(qs)} / ${qs.length} · 错题 ${metrics.wrong(qs)} · 待复习 ${metrics.due(qs)}\n正确率 ${LearningMetrics.percent(metrics.accuracy(qs))} · 最近学习：${metrics.lastDay(qs)}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() {
                              chapter = name;
                              shown = 20;
                            })),
                    Semantics(
                        container: true,
                        child: LinearProgressIndicator(
                            value: qs.isEmpty
                                ? 0
                                : metrics.learned(qs) / qs.length)),
                    const SizedBox(height: 12),
                    _actions(qs)
                  ])));
  Widget _actions(List<Question> qs) {
    final due = store.learning.due(qs, DateTime.now());
    final saved = store.prefs.getString(
        'reading:${store.userId}:${store.mode}:${qs.first.subject}:${qs.first.chapter}');
    final readingIndex = qs.indexWhere((q) => q.id == saved);
    return Wrap(spacing: 8, children: [
      TextButton(
          onPressed: () => widget.onStart(
              PracticeRequest(qs, label: '${subject!} · ${qs.first.chapter}')),
          child: Text('顺序练习')),
      TextButton(
          onPressed: due.isEmpty
              ? null
              : () => widget.onStart(PracticeRequest(due,
                  review: true, label: '${subject!} · 章节复习')),
          child: Text('章节复习 ${due.length}')),
      TextButton(
          onPressed: () => _preview(qs),
          child: Text(
              readingIndex > 0 ? '继续解析 · 第 ${readingIndex + 1} 题' : '查看解析'))
    ]);
  }

  Widget _searchEntry() => OutlinedButton.icon(
      onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => QuestionSearchPage(
                  questions: store.catalog.learnable,
                  subject: subject,
                  chapter: chapter))),
      icon: const Icon(Icons.search),
      label: Text(tr(chapter != null
          ? '搜索本章题目'
          : subject != null
              ? '搜索本学科题目'
              : '搜索题目关键词')));

  Future<void> _preview(List<Question> qs, {String? initialQuestionId}) async {
    if (qs.isEmpty) return;
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => QuestionPreviewPage(
                questions: store.catalog.material(qs.first.subject),
                initialQuestionId: initialQuestionId,
                initialChapter: qs.first.chapter,
                chapterNavigation: true)));
    if (mounted) setState(() {});
  }

  Future<void> _papers() async {
    final groups = <String, List<Question>>{};
    for (final q in store.catalog.learnable) {
      groups.putIfAbsent(q.data['paperId'], () => []).add(q);
    }
    final qs = await showModalBottomSheet<List<Question>>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
            child: SizedBox(
                height: MediaQuery.sizeOf(c).height * .65,
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  heading('套卷练习', sub: '资料练习卷，不等于历年真题'),
                  for (final questions in groups.values)
                    ListTile(
                        title: Text(questions.first.data['paperName']),
                        subtitle: Text('${questions.length} 题'),
                        onTap: () => Navigator.pop(c, questions))
                ]))));
    if (qs != null) {
      qs.sort(
          (a, b) => (a.data['order'] as int).compareTo(b.data['order'] as int));
      await widget.onStart(PracticeRequest(qs, exam: true, label: '套卷练习'));
    }
  }
}
