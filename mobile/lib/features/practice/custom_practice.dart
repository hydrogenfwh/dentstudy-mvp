import 'dart:math';
import 'package:flutter/material.dart';
import '../../app/shared.dart';
import '../../models.dart';
import '../library/catalog.dart';
import 'practice_request.dart';

Future<PracticeRequest?> choosePractice(BuildContext context) =>
    showModalBottomSheet<PracticeRequest>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const CustomPractice());

class CustomPractice extends StatefulWidget {
  const CustomPractice({super.key});
  @override
  State<CustomPractice> createState() => _CustomPracticeState();
}

class _CustomPracticeState extends State<CustomPractice> {
  static const allSubjects = '全部学科', allChapters = '全部章节';
  String? subject;
  String chapter = allChapters, mode = 'deep';
  int count = 10;
  bool random = false;
  @override
  Widget build(BuildContext context) {
    final catalog = store.catalog;
    final current = subject;
    final singleSubject = current != null && current != allSubjects;
    final List<Question> scope = switch (current) {
      null => const [],
      allSubjects => catalog.learnable,
      _ => catalog.material(current),
    };
    final chapters = singleSubject
        ? QuestionCatalog.sortedChapters(scope.map((q) => q.chapter).toSet())
        : const <String>[];
    final qs = chapter == allChapters
        ? scope
        : scope.where((q) => q.chapter == chapter);
    final state = store.learning;
    var newSlots = store.remainingNew;
    final eligible =
        qs.where((q) => (mode != 'speed' || q.answer != null)).where((q) {
      if (state.states[q.id]?.lastDay != null) return true;
      if (newSlots <= 0) return false;
      newSlots--;
      return true;
    }).length;
    final actual = min(count, min(eligible, store.remainingPractice));
    return SafeArea(
        child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                20, 10, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading('自定义练习', sub: catalog.countLabel),
                  _select(
                      '学科',
                      current,
                      [
                        ...catalog.subjects.where(catalog.available),
                        allSubjects
                      ],
                      (v) => setState(() {
                            subject = v;
                            chapter = allChapters;
                          }),
                      hint: '请选择学科'),
                  const SizedBox(height: 12),
                  _select(
                      '章节',
                      singleSubject ? chapter : null,
                      singleSubject ? [allChapters, ...chapters] : const [],
                      (v) => setState(() => chapter = v),
                      hint: current == null ? '请先选择学科' : allChapters),
                  const SizedBox(height: 16),
                  Wrap(spacing: 8, children: [
                    for (final n in [10, 20, 50, 100])
                      ChoiceChip(
                          label: Text('$n 题'),
                          selected: count == n,
                          onSelected: (_) => setState(() => count = n))
                  ]),
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('随机抽题'),
                      value: random,
                      onChanged: (v) => setState(() => random = v)),
                  for (final entry in {
                    'deep': '逐题深度 · 每题解析与评级',
                    'batch': '批量练习 · 完成后统一解析',
                    'speed': '速刷 · 答对自动下一题'
                  }.entries)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(mode == entry.key
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off),
                        title: Text(entry.value),
                        onTap: () => setState(() => mode = entry.key)),
                  if (current != null)
                    Text('本次可练 $actual 题 · 预计 ${(actual * 1.5).ceil()} 分钟',
                        style: const TextStyle(color: Colors.blueGrey)),
                  Text('复习与学习新题可自主安排；新题仍计入今日目标。',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 12),
                  SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                          onPressed: actual == 0
                              ? null
                              : () {
                                  final candidates = [
                                    ...qs.where((q) =>
                                        mode != 'speed' || q.answer != null)
                                  ];
                                  if (random) candidates.shuffle(Random());
                                  var slots = store.remainingNew;
                                  final selected = candidates
                                      .where((q) {
                                        if (state.states[q.id]?.lastDay != null)
                                          return true;
                                        if (slots == 0) return false;
                                        slots--;
                                        return true;
                                      })
                                      .take(actual)
                                      .toList();
                                  Navigator.pop(
                                      context,
                                      PracticeRequest(selected,
                                          mode: mode,
                                          kind: random ? 'random' : 'custom',
                                          label:
                                              '$subject · $chapter${random ? ' · 随机' : ''}'));
                                },
                          child: Text(
                              current == null ? tr('开始练习') : '开始 $actual 题'))),
                ])));
  }

  Widget _select(String label, String? value, List<String> values,
          ValueChanged<String> change, {required String hint}) =>
      DropdownButtonFormField<String>(
          key: ValueKey('$label:$subject'),
          initialValue: value,
          isExpanded: true,
          hint: Text(tr(hint)),
          decoration: InputDecoration(
              labelText: tr(label),
              floatingLabelBehavior: FloatingLabelBehavior.always),
          items: values
              .map((s) => DropdownMenuItem(
                  value: s,
                  child: Text(tr(s), overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: values.isEmpty
              ? null
              : (v) {
                  if (v != null && v != value) change(v);
                });
}
