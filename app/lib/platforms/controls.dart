import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import 'apple/glass.dart';
import 'apple/icons.dart';
import 'apple/tokens.dart';
import 'ios/native_chrome.dart';
import 'linux/theme.dart';

bool applePhone(BuildContext c) => Theme.of(c).platform == TargetPlatform.iOS;
bool appleDesktop(BuildContext c) =>
    Theme.of(c).platform == TargetPlatform.macOS;
bool breeze(BuildContext c) => Theme.of(c).platform == TargetPlatform.linux;
bool adaptive(BuildContext c) => applePhone(c) || appleDesktop(c) || breeze(c);

class ScopePicker extends StatelessWidget {
  const ScopePicker(this.labels, this.index, this.select, {super.key});
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;
  @override
  Widget build(BuildContext c) {
    if (applePhone(c)) return IosSegments(labels, index, select);
    if (!breeze(c)) {
      final control = cu.CupertinoSlidingSegmentedControl<int>(
        groupValue: index,
        onValueChanged: (v) {
          if (v != null) select(v);
        },
        children: {
          for (int i = 0; i < labels.length; i++)
            i: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
              child: Text(
                labels[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamilyFallback: appleFontFallback,
                  fontSize: 12,
                  fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
        },
      );
      return Align(alignment: Alignment.centerLeft, child: control);
    }
    final pal = BreezePalette.of(c);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        decoration: BoxDecoration(
          color: pal.window,
          borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
          border: Border.all(color: pal.border, width: 1),
        ),
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < labels.length; i++)
              _BreezeSegment(
                label: labels[i],
                selected: index == i,
                onTap: () => select(i),
              ),
          ],
        ),
      ),
    );
  }
}

class _BreezeSegment extends StatefulWidget {
  const _BreezeSegment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_BreezeSegment> createState() => _BreezeSegmentState();
}

class _BreezeSegmentState extends State<_BreezeSegment> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    return Semantics(
      selected: widget.selected,
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          borderRadius: BorderRadius.circular(BreezePalette.controlRadius - 1),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: widget.selected
                  ? pal.selectionFill
                  : (_hovered ? pal.hoverFill : Colors.transparent),
              borderRadius: BorderRadius.circular(
                BreezePalette.controlRadius - 1,
              ),
              border: Border.all(
                color: widget.selected ? pal.focusBorder : Colors.transparent,
                width: 1,
              ),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 13,
                color: widget.selected ? pal.accentButton : pal.text,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SearchControls extends StatelessWidget {
  const SearchControls(this.m, {super.key, this.showKeyboardDismiss = false});
  final bool showKeyboardDismiss;
  final AppModel m;
  @override
  Widget build(BuildContext c) {
    final phone = applePhone(c);
    final isMac = appleDesktop(c);
    // VoiceOver and Dynamic Type users should get a complete prompt, not
    // the first few characters of a long placeholder in a compact window.
    final compactPrompt =
        phone &&
        MediaQuery.sizeOf(c).width < 500 &&
        MediaQuery.textScalerOf(c).scale(17) > 21;
    final hint = compactPrompt
        ? const ['关键词', '收藏集 ID', '装扮 ID', '名称或 ID'][m.mode]
        : hints[m.mode];
    final run = m.busy ? m.cancel : () => m.run(refresh: m.csv);
    final button = m.busy
        ? '取消'
        : m.csv
        ? '刷新'
        : '搜索';
    void submit(String _) => run();

    TextInputType iosKeyboard() {
      if (!m.byId) return TextInputType.text;
      // The iPad number pad can be a modal popover that swallows the first
      // tap on Search. Ask UIKit for the numbers/punctuation layout with a
      // Search key instead. Use the display so Split View keeps that layout.
      // This only affects the keyboard, not the digits-only ID validation.
      final display = View.of(c).display;
      return display.size.shortestSide / display.devicePixelRatio >= 600
          ? const TextInputType.numberWithOptions(signed: true)
          : TextInputType.number;
    }

    final field = phone
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: cu.CupertinoSearchTextField(
              controller: m.query,
              focusNode: m.focus,
              placeholder: hint,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              prefixInsets: const EdgeInsetsDirectional.fromSTEB(14, 10, 0, 10),
              suffixInsets: const EdgeInsetsDirectional.fromSTEB(0, 10, 12, 10),
              borderRadius: BorderRadius.circular(AppleRadii.capsule),
              onChanged: m.changed,
              onSubmitted: submit,
              keyboardType: iosKeyboard(),
            ),
          )
        : isMac
        ? mac.MacosTextField(
            controller: m.query,
            focusNode: m.focus,
            placeholder: hint,
            onChanged: m.changed,
            onSubmitted: submit,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            prefix: const Padding(
              padding: EdgeInsets.only(left: 5),
              child: Icon(AppleIcons.search, size: 15),
            ),
          )
        : Builder(
            builder: (ctx) {
              final pal = BreezePalette.of(ctx);
              return TextField(
                controller: m.query,
                focusNode: m.focus,
                onChanged: m.changed,
                onSubmitted: submit,
                style: TextStyle(fontSize: 13.5, color: pal.text),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(color: pal.secondaryText),
                  isDense: true,
                  filled: true,
                  fillColor: pal.view,
                  prefixIcon: Icon(
                    Icons.search,
                    size: 18,
                    color: pal.secondaryText,
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 32),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(
                      BreezePalette.controlRadius,
                    ),
                    borderSide: BorderSide(color: pal.border, width: 1),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(
                      BreezePalette.controlRadius,
                    ),
                    borderSide: BorderSide(color: pal.focusBorder, width: 1.5),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(
                      BreezePalette.controlRadius,
                    ),
                    borderSide: BorderSide(color: pal.border, width: 1),
                  ),
                ),
              );
            },
          );
    final picker = ScopePicker(
      const ['关键词', '收藏集 ID', '装扮 ID', 'CSV'],
      m.mode,
      (i) => m.changeMode(i, focusInput: !phone),
    );
    final input = Row(
      children: [
        Expanded(child: field),
        const SizedBox(width: 8),
        if (phone)
          Semantics(
            identifier: 'ios.search.submit',
            child: LiquidGlassCapsuleButton(
              label: button,
              height: 44,
              horizontalPadding: 18,
              fontSize: 16,
              tinted: !m.busy,
              desktop: false,
              onPressed: run,
            ),
          )
        else if (isMac)
          LiquidGlassCapsuleButton(
            label: button,
            height: 30,
            horizontalPadding: 14,
            fontSize: 12.5,
            tinted: !m.busy,
            standalone: m.busy,
            desktop: true,
            onPressed: run,
          )
        else
          FilledButton(onPressed: run, child: Text(button)),
        if (showKeyboardDismiss)
          LiquidGlassIconButton(
            icon: cu.CupertinoIcons.keyboard_chevron_compact_down,
            size: 44,
            iconSize: 20,
            tooltip: '收起键盘',
            desktop: false,
            onPressed: m.focus.unfocus,
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (phone &&
            box.maxWidth >= 610 &&
            MediaQuery.sizeOf(context).height < 500) {
          return Row(
            children: [
              Expanded(child: input),
              const SizedBox(width: 14),
              Expanded(child: picker),
            ],
          );
        }
        if (isMac && box.maxWidth > 740) {
          return Row(
            children: [
              SizedBox(width: 355, child: picker),
              const Spacer(),
              SizedBox(width: 330, child: input),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            input,
            SizedBox(height: phone ? 14 : 8),
            picker,
          ],
        );
      },
    );
  }
}

class SearchSuggestions extends StatelessWidget {
  const SearchSuggestions(this.m, {super.key});
  final AppModel m;
  @override
  Widget build(BuildContext c) {
    final options = m.recent.isNotEmpty
        ? m.recent
        : const [(0, 'BanG Dream!'), (1, '106726'), (2, '67861')];
    final title = m.recent.isEmpty ? '搜索示例' : '最近搜索';
    final phone = applePhone(c), isMac = appleDesktop(c);
    final s = Theme.of(c).colorScheme;
    void open((int, String) item) =>
        m.changeMode(item.$1, text: item.$2, submit: true);
    if (phone) {
      return ListView(
        children: [
          cu.CupertinoListSection.insetGrouped(
            margin: EdgeInsets.zero,
            header: Text(title),
            children: [
              for (final item in options)
                cu.CupertinoListTile(
                  leading: Icon(
                    m.recent.isEmpty
                        ? cu.CupertinoIcons.search
                        : cu.CupertinoIcons.clock,
                    size: 19,
                  ),
                  title: Text(item.$2),
                  additionalInfo: Text(modes[item.$1]),
                  trailing: const cu.CupertinoListTileChevron(),
                  onTap: () => open(item),
                ),
            ],
          ),
        ],
      );
    }
    return Align(
      alignment: isMac ? Alignment.center : Alignment.topLeft,
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isMac ? 440 : double.infinity),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isMac) ...[
                Icon(
                  cu.CupertinoIcons.square_stack_3d_up,
                  size: 48,
                  color: s.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                const Text(
                  '查找收藏集与装扮',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 22, 8, 7),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: s.onSurfaceVariant,
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: isMac
                      ? s.onSurface.withAlpha(10)
                      : BreezePalette.of(c).view,
                  borderRadius: BorderRadius.circular(
                    isMac ? 10 : BreezePalette.controlRadius,
                  ),
                  border: Border.all(
                    color: isMac
                        ? s.outlineVariant
                        : BreezePalette.of(c).border,
                    width: isMac ? .5 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    isMac ? 10 : BreezePalette.controlRadius,
                  ),
                  child: Column(
                    children: [
                      for (int i = 0; i < options.length; i++) ...[
                        if (i > 0 && !isMac)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: BreezePalette.of(c).border,
                          ),
                        _SuggestionRow(
                          icon: isMac ? cu.CupertinoIcons.search : Icons.search,
                          label: options[i].$2,
                          modeLabel: modes[options[i].$1],
                          showChevron: isMac,
                          onTap: () => open(options[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatefulWidget {
  const _SuggestionRow({
    required this.icon,
    required this.label,
    required this.modeLabel,
    required this.showChevron,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String modeLabel;
  final bool showChevron;
  final VoidCallback onTap;

  @override
  State<_SuggestionRow> createState() => _SuggestionRowState();
}

class _SuggestionRowState extends State<_SuggestionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final s = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ColoredBox(
          color: _hovered
              ? (widget.showChevron ? s.primary.withAlpha(18) : pal.hoverFill)
              : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(widget.icon, size: 16, color: s.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(widget.label, overflow: TextOverflow.ellipsis),
                ),
                Text(
                  widget.modeLabel,
                  style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
                ),
                if (widget.showChevron)
                  const Icon(cu.CupertinoIcons.chevron_right, size: 13),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
