part of 'profile_page.dart';

class _PersonalBankPage extends StatefulWidget {
  final StartPractice onStart;
  final Future<void> Function() onAccountChanged;
  const _PersonalBankPage(
      {required this.onStart, required this.onAccountChanged});

  @override
  State<_PersonalBankPage> createState() => _PersonalBankPageState();
}

class _PersonalBankPageState extends State<_PersonalBankPage> {
  int? dailyUploadRewardCount;
  bool importingBank = false;
  QuestionBankImportStage importStage = QuestionBankImportStage.idle;
  String importProgressDetail = '';

  @override
  void initState() {
    super.initState();
    refreshStoneBalance();
  }

  Future<void> refreshAccountData() async {
    await widget.onAccountChanged();
    if (mounted) await refreshStoneBalance();
  }

  Future<void> refreshStoneBalance() async {
    if (store.token.isEmpty) return;
    final owner = store.userId;
    try {
      final wallet = await store.stoneWallet();
      if (mounted && store.userId == owner) {
        setState(() => dailyUploadRewardCount = _uploadRewardCount(wallet));
      }
    } catch (_) {
      if (mounted && store.userId == owner) {
        setState(() => dailyUploadRewardCount = null);
      }
    }
  }

  /// New servers supply an authoritative total that is independent of wallet
  /// pagination.  Keep the ledger calculation only for an older server during
  /// a rolling release, so the import affordance remains useful either way.
  int _uploadRewardCount(Map<String, dynamic> wallet) {
    final reported = wallet['uploadRewardCountToday'];
    if (reported is num) {
      final count = reported.toInt();
      return count < 0 ? 0 : (count > 3 ? 3 : count);
    }
    return _uploadsRewardedToday(wallet);
  }

  /// A backward-compatible fallback for servers that predate
  /// ``uploadRewardCountToday``. A temporarily unavailable wallet deliberately
  /// renders an ellipsis rather than claiming a made-up "0/3".
  int _uploadsRewardedToday(Map<String, dynamic> wallet) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    final entries = wallet['items'];
    if (entries is! List) return 0;
    var count = 0;
    for (final raw in entries.whereType<Map>()) {
      final entry = Map<String, dynamic>.from(raw);
      if (entry['reason'] != '上传题库') continue;
      final createdAt = DateTime.tryParse(entry['createdAt'] as String? ?? '')
          ?.toUtc()
          .add(const Duration(hours: 8));
      if (createdAt != null &&
          createdAt.year == now.year &&
          createdAt.month == now.month &&
          createdAt.day == now.day) {
        count++;
      }
    }
    return count > 3 ? 3 : count;
  }

  void updateImportProgress(QuestionBankImportStage stage, String detail) {
    if (!mounted) return;
    setState(() {
      importStage = stage;
      importProgressDetail = detail;
    });
  }

  void clearImportProgress() =>
      updateImportProgress(QuestionBankImportStage.idle, '');

  String readableImportError(Object error) =>
      error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');

  Future<bool> ensureUploadAccount() async {
    if (!mounted) return false;
    if (store.token.isNotEmpty) return true;
    await showAccountDialog(context, onSuccess: refreshAccountData);
    return mounted && store.token.isNotEmpty;
  }

  Future<void> importAndSyncQuestionBank(
      {required String filename, required String content}) async {
    updateImportProgress(QuestionBankImportStage.validating, '正在核对题干、选项与答案…');
    // Yield to the event loop before the synchronous normalisation work. The
    // staged UI is therefore visible, while each transition still maps to real
    // work instead of a fabricated upload percentage.
    final prepared =
        await Future(() => store.prepareQuestionBankImport(content));
    final alreadyImported = store.hasImportedQuestionBank(prepared);
    updateImportProgress(
        QuestionBankImportStage.saving,
        alreadyImported
            ? '已发现相同题库，正在恢复本机练习…'
            : '正在保存 ${prepared.questions.length} 道题到本机练习…');
    final imported = alreadyImported
        ? prepared.questions.length
        : await store.importPreparedQuestionBank(prepared);
    updateImportProgress(QuestionBankImportStage.syncing, '正在完成导入保存…');
    try {
      final submitted = await store.submitQuestionBank(
          filename: filename, content: prepared.content);
      updateImportProgress(
          QuestionBankImportStage.complete,
          submitted['duplicate'] == true
              ? '已恢复 $imported 道题；这份题库此前已保存。'
              : '已导入 $imported 道题，现在可以开始练习。');
      if (mounted) {
        message(
            context,
            submitted['duplicate'] == true
                ? '已导入 $imported 道题；这份题库此前已保存。'
                : '已导入 $imported 道题，现在可以开始练习。');
      }
      if (mounted) await refreshAccountData();
    } catch (error) {
      updateImportProgress(
          QuestionBankImportStage.partial, '已导入 $imported 道题，但云端保存暂未完成。');
      if (mounted) {
        message(
            context, '已导入 $imported 道题；云端保存未完成：${readableImportError(error)}');
      }
    }
  }

  Future<void> pickQuestionBank() async {
    setState(() {
      importingBank = true;
      importStage = QuestionBankImportStage.reading;
      importProgressDetail = '请选择需要导入的 JSON 题库…';
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['json'],
          withData: true);
      if (picked == null) {
        clearImportProgress();
        return;
      }
      final file = picked.files.single;
      if (!file.name.toLowerCase().endsWith('.json') || file.bytes == null) {
        throw Exception('请选择可以读取的 .json 题库文件');
      }
      updateImportProgress(
          QuestionBankImportStage.reading, '正在读取 ${file.name}…');
      final content = utf8.decode(file.bytes!, allowMalformed: false);
      if (!await ensureUploadAccount()) {
        clearImportProgress();
        return;
      }
      await importAndSyncQuestionBank(filename: file.name, content: content);
    } on FormatException {
      updateImportProgress(
          QuestionBankImportStage.failed, '文件编码无法识别，请保存为 UTF-8 后重试。');
      if (mounted) message(context, '文件编码无法识别，请保存为 UTF-8 后重试。');
    } catch (error) {
      updateImportProgress(
          QuestionBankImportStage.failed, readableImportError(error));
      if (mounted) message(context, readableImportError(error));
    } finally {
      if (mounted) setState(() => importingBank = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(usesEnglish ? 'My question banks' : '个人题库')),
      body: ListenableBuilder(
          listenable: store,
          builder: (_, __) => PageBody(children: [
                if (store.importedQuestionIds.isNotEmpty &&
                    store.importedQuestions.isNotEmpty)
                  ImportedBankPractice(onStart: widget.onStart),
                const SizedBox(height: 18),
                const QuestionBankImportHelp(),
                heading('导入题库'),
                box(Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('上传一次即可导入本机练习，并同步到仅作者可见的私密审核箱。')),
                      const SizedBox(height: 8),
                      Text(tr('不会自动进入公开题库。请仅上传你有权分享的资料；不要上传含个人隐私、受限或来源不明的内容。'),
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                      const SizedBox(height: 14),
                      Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            FilledButton.icon(
                                onPressed:
                                    importingBank ? null : pickQuestionBank,
                                icon: const Icon(Icons.upload_file_outlined),
                                label: Text(tr(
                                    importingBank ? '正在处理…' : '上传 JSON 题库'))),
                            _UploadStoneRewardHint(
                                used: dailyUploadRewardCount),
                          ]),
                      const SizedBox(height: 8),
                      if (importStage != QuestionBankImportStage.idle)
                        QuestionBankImportProgress(
                            stage: importStage, detail: importProgressDetail),
                    ])),
              ])));
}

/// Keeps the question-bank reward rule beside the action that earns it.  The
/// count comes from the signed-in user's stone ledger and never exposes a
/// submission or reward record belonging to somebody else.
class _UploadStoneRewardHint extends StatelessWidget {
  final int? used;

  const _UploadStoneRewardHint({required this.used});

  @override
  Widget build(BuildContext context) {
    final count = used == null ? '…' : '$used';
    return Semantics(
        label: '每日上传题库成功获得一颗羟基磷灰石，今日已获得 $count 颗，上限 3 颗',
        child: Container(
            key: const ValueKey('question-bank-upload-stone-reward'),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
                color: const Color(0xfffff6d9),
                borderRadius: BorderRadius.circular(12),
                border:
                    Border.all(color: const Color(0xffd9a42a).withAlpha(110))),
            child: DefaultTextStyle.merge(
                style: const TextStyle(color: Color(0xff67480e)),
                child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      Text('每日上传成功',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 4),
                      const StoneCoinIcon(size: 18),
                      const SizedBox(width: 2),
                      Text('+1',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800)),
                      Text(' · 上限 ', style: TextStyle(fontSize: 12)),
                      Text('$count/3',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800)),
                    ]))));
  }
}
