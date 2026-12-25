import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../app/shared.dart';
import '../../app/theme_surfaces.dart';
import 'background_image.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});
  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  bool choosingImage = false;
  String? imageError;

  Widget _swatch(String key, {double size = 20, bool pale = false}) =>
      Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: pale
                  ? Color.lerp(Colors.white, themeColors[key], .045)
                  : themeColors[key],
              border: Border.all(color: ink.withAlpha(30))));

  Widget _picker(BuildContext context, {required bool background}) {
    final value =
        background ? store.customBackgroundKey : store.customPrimaryKey;
    return InputDecorator(
        decoration: InputDecoration(labelText: tr(background ? '淡背景色' : '主色调')),
        child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
                key: ValueKey(background
                    ? 'custom-background-color'
                    : 'custom-primary-color'),
                value: value,
                isExpanded: true,
                isDense: true,
                items: themeColors.keys
                    .map((key) => DropdownMenuItem(
                        value: key,
                        child: Row(children: [
                          _swatch(key, pale: background),
                          const SizedBox(width: 10),
                          Flexible(
                              child: Text(tr(themeNames[key]!),
                                  overflow: TextOverflow.ellipsis))
                        ])))
                    .toList(),
                onChanged: (key) {
                  if (key != null) {
                    safely(
                        context,
                        () => store.setCustomTheme(
                            primary: background ? store.customPrimaryKey : key,
                            background:
                                background ? key : store.customBackgroundKey));
                  }
                })));
  }

  Future<void> _showImagePicker(BuildContext context) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              scrollable: true,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              title: Text(tr(store.hasCustomBackground ? '更换背景图片' : '选择背景图片')),
              content: Text(usesEnglish
                  ? 'Saved on this device only. The image is never uploaded or synced. Choose a JPG, PNG, or WebP up to 8 MB. The image will be compressed to save space.'
                  : '仅保存在本设备，不上传服务器、不参与账号同步。支持 JPG、PNG 和 WebP，原图不超过 8 MB。图片会压缩后保存。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(tr('取消'))),
                FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(usesEnglish ? 'Choose image' : '选择图片')),
              ],
            ));
    if (confirmed != true || !context.mounted) return;
    await pickBackground(context);
  }

  Future<void> pickBackground(BuildContext context) async {
    setState(() {
      choosingImage = true;
      imageError = null;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
          withData: true);
      if (picked == null) return;
      final file = picked.files.single;
      if (file.bytes == null ||
          !const ['jpg', 'jpeg', 'png', 'webp']
              .contains(file.extension?.toLowerCase())) {
        throw Exception(tr('请选择 JPG、PNG 或 WebP 格式的图片'));
      }
      final prepared = await prepareBackgroundImage(file.bytes!);
      await store.setCustomBackground(prepared);
      if (mounted) {
        message(context,
            tr('背景已保存，并按图片主色匹配为${themeNames[prepared.suggestedThemeKey]}主题'));
      }
    } catch (error) {
      if (mounted) {
        setState(() =>
            imageError = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => choosingImage = false);
    }
  }

  Widget backgroundPreview() {
    final bytes = store.customBackgroundImageBytes;
    final scheme = Theme.of(context).colorScheme;
    if (bytes == null) return const SizedBox.shrink();
    return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
            height: 170,
            child: Stack(children: [
              Positioned.fill(
                  child: ColoredBox(color: studyBackground(scheme.brightness))),
              Positioned.fill(
                  child: Opacity(
                      opacity: store.customBackgroundOpacity.clamp(
                          0, scheme.brightness == Brightness.dark ? .26 : 1),
                      child: ClipRect(
                          child: Transform.scale(
                              scale: store.customBackgroundScale,
                              child: Image.memory(bytes, fit: BoxFit.cover))))),
              Positioned.fill(
                  child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: StudySurface(
                          glass: true,
                          radius: 18,
                          tint: backgroundTint,
                          borderColor: Colors.transparent,
                          padding: const EdgeInsets.all(16),
                          child: Center(
                              child: Text(tr('玻璃预览'),
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700))))))
            ])));
  }

  Widget customBackground(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hint = TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
    return StudySurface(
        key: const ValueKey('custom-background-panel'),
        glass: store.glassEnabled,
        tint: backgroundTint,
        borderColor: colors.outlineVariant,
        color: studyBackground(colors.brightness),
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
              contentPadding: EdgeInsets.zero,
              minLeadingWidth: 24,
              horizontalTitleGap: 10,
              leading: Icon(
                  choosingImage
                      ? Icons.hourglass_top_outlined
                      : Icons.photo_library_outlined,
                  color: colors.primary),
              title: Text(tr(choosingImage
                  ? '正在处理图片…'
                  : store.hasCustomBackground
                      ? '更换背景图片'
                      : '选择背景图片')),
              trailing: const Icon(Icons.chevron_right),
              onTap: choosingImage ? null : () => _showImagePicker(context)),
          if (store.hasCustomBackground) ...[
            backgroundPreview(),
            const SizedBox(height: 12),
            Text(tr('图片主色已自动匹配为${themeNames[store.customPrimaryKey]}；可继续调整。'),
                style: TextStyle(fontSize: 12, color: colors.primary)),
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.zoom_out, size: 18),
              Expanded(
                  child: Slider(
                      key: const ValueKey('background-scale'),
                      value: store.customBackgroundScale,
                      min: .8,
                      max: 2.4,
                      divisions: 32,
                      label:
                          '${store.customBackgroundScale.toStringAsFixed(2)}×',
                      onChanged: (value) =>
                          store.previewCustomBackground(scale: value),
                      onChangeEnd: (_) => safely(
                          context, store.saveCustomBackgroundPresentation))),
              const Icon(Icons.zoom_in, size: 18)
            ]),
            Text(tr('缩放 ${store.customBackgroundScale.toStringAsFixed(2)}×'),
                style: hint),
            const SizedBox(height: 4),
            Slider(
                key: const ValueKey('background-opacity'),
                value: store.customBackgroundOpacity,
                min: 0,
                max: 1,
                divisions: 100,
                label: '${(store.customBackgroundOpacity * 100).round()}%',
                onChanged: (value) =>
                    store.previewCustomBackground(opacity: value),
                onChangeEnd: (_) =>
                    safely(context, store.saveCustomBackgroundPresentation)),
            Text(
                tr('背景图片透明度 ${(store.customBackgroundOpacity * 100).round()}%（0% 完全透明，100% 完整显示）'),
                style: hint),
            TextButton.icon(
                onPressed: choosingImage
                    ? null
                    : () => safely(context, store.clearCustomBackground),
                icon: const Icon(Icons.hide_image_outlined),
                label: Text(tr('移除图片背景'))),
          ],
          if (imageError != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(imageError!,
                    style: TextStyle(fontSize: 12, color: colors.error))),
        ]));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final colors = Theme.of(context).colorScheme;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('显示模式'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            for (final mode in const {
              ThemeMode.system: '跟随系统',
              ThemeMode.light: '浅色',
              ThemeMode.dark: '深色',
            }.entries)
              ChoiceChip(
                  label: Text(tr(mode.value)),
                  selected: store.themeMode == mode.key,
                  onSelected: (_) =>
                      safely(context, () => store.setThemeMode(mode.key))),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('玻璃质感')),
              subtitle: Text(tr('透出背景的清澈折射卡片与半透明导航')),
              secondary: const Icon(Icons.blur_on),
              value: store.glassEnabled,
              onChanged: (value) =>
                  safely(context, () => store.setGlassEnabled(value))),
          const Divider(height: 24),
          Text(tr('选择主题，或自由搭配主色与淡背景。')),
          const SizedBox(height: 16),
          Wrap(
              spacing: 12,
              runSpacing: 12,
              children: themeColors.entries.map((entry) {
                final selected = store.themeColorKey == entry.key;
                return Tooltip(
                    message: tr(themeNames[entry.key]!),
                    child: Semantics(
                        label: tr(themeNames[entry.key]!),
                        selected: selected,
                        button: true,
                        child: InkWell(
                            onTap: () => safely(
                                context, () => store.setThemeColor(entry.key)),
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: entry.value,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: selected
                                            ? colors.onSurface
                                            : Colors.transparent,
                                        width: 3)),
                                child: selected
                                    ? const Icon(Icons.check,
                                        color: Colors.white)
                                    : null))));
              }).toList()),
          const SizedBox(height: 14),
          Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                    onPressed: () =>
                        safely(context, () => store.setThemeColor('custom')),
                    icon: Icon(store.themeColorKey == 'custom'
                        ? Icons.check_circle_outline
                        : Icons.palette_outlined),
                    label: Text(tr('自定义'))),
                Text(
                    store.themeColorKey == 'custom'
                        ? tr('自定义配色已启用')
                        : tr('当前：${themeNames[store.themeColorKey] ?? '青绿'}'),
                    style: TextStyle(
                        fontSize: 12, color: colors.onSurfaceVariant)),
              ]),
          if (store.themeColorKey == 'custom') ...[
            const SizedBox(height: 16),
            LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth < 440
                    ? Column(children: [
                        _picker(context, background: false),
                        const SizedBox(height: 16),
                        _picker(context, background: true)
                      ])
                    : Row(children: [
                        Expanded(child: _picker(context, background: false)),
                        const SizedBox(width: 16),
                        Expanded(child: _picker(context, background: true))
                      ])),
            const SizedBox(height: 12),
            Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: studyBackground(colors.brightness),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.outlineVariant)),
                child: Row(children: [
                  Icon(Icons.auto_stories_outlined, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(
                          tr('主色：${themeNames[store.customPrimaryKey]} · 背景：淡${themeNames[store.customBackgroundKey]}'),
                          style: TextStyle(color: colors.onSurface)))
                ])),
          ],
          const SizedBox(height: 16),
          customBackground(context),
        ]);
      });
}
