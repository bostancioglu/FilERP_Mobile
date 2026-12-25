import 'package:FilERP/theme/home_motion.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'corporate_menu_icon.dart';
import 'erp_dialog_action.dart';

class HomeShortcut {
  final String id;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  final String subtitle;

  const HomeShortcut(this.id, this.label, this.icon, this.onTap,
      {this.subtitle = ''});
}

class _Selection {
  final String id;
  final bool large;

  const _Selection(this.id, {this.large = false});

  String get encoded => '${large ? 'large' : 'small'}:$id';

  static _Selection? decode(String value) {
    if (value.startsWith('large:')) {
      return _Selection(value.substring(6), large: true);
    }
    if (value.startsWith('small:')) return _Selection(value.substring(6));
    return null;
  }
}

class HomeShortcuts extends StatefulWidget {
  final String legacyKey;
  final List<String> defaults;
  final List<HomeShortcut> actions;
  final Key editKey;
  final Key gridKey;
  final bool largeOnly;

  final bool fieldLayout;

  const HomeShortcuts({
    super.key,
    required this.legacyKey,
    required this.defaults,
    required this.actions,
    required this.editKey,
    required this.gridKey,
    this.fieldLayout = false,
  }) : largeOnly = false;

  const HomeShortcuts.largeCards({
    super.key,
    required this.legacyKey,
    required this.defaults,
    required this.actions,
    required this.editKey,
    required this.gridKey,
  })  : largeOnly = true,
        fieldLayout = false;

  @override
  State<HomeShortcuts> createState() => _HomeShortcutsState();
}

class _HomeShortcutsState extends State<HomeShortcuts> {
  List<_Selection>? _saved;
  bool _loaded = false;

  String get _key => '${widget.legacyKey}_layout';

  Map<String, HomeShortcut> get _actions => {
        for (final action in widget.actions) action.id: action,
      };

  List<_Selection> get _selected {
    final actions = _actions;
    return (_saved ??
            widget.defaults.map((id) =>
                _Selection(id, large: widget.largeOnly || widget.fieldLayout)))
        .where((entry) => actions.containsKey(entry.id))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HomeShortcuts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.legacyKey != widget.legacyKey) {
      _saved = null;
      _loaded = false;
      _load();
    }
  }

  Future<void> _load() async {
    final key = _key;
    final legacyKey = widget.legacyKey;
    final prefs = await SharedPreferences.getInstance();
    final layout = prefs.getStringList(key);
    final legacy = widget.largeOnly ? null : prefs.getStringList(legacyKey);
    if (!mounted || key != _key) return;
    final seen = <String>{};
    final entries = layout == null
        ? legacy?.map(_Selection.new)
        : layout.map(_Selection.decode).whereType<_Selection>();
    setState(() {
      _saved = entries?.where((entry) => seen.add(entry.id)).toList();
      _loaded = true;
    });
  }

  Future<void> _edit() async {
    final key = _key;
    final result = await showDialog<List<_Selection>>(
      context: context,
      builder: (_) => _ShortcutEditor(
        actions: _actions,
        selected: _selected,
        largeOnly: widget.largeOnly || widget.fieldLayout,
      ),
    );
    if (result == null || !mounted || key != _key) return;
    final actions = _actions;
    final saved = [
      ...result.where((entry) => actions.containsKey(entry.id)),
      ...?_saved?.where((entry) => !actions.containsKey(entry.id)),
    ];
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || key != _key) return;
    await prefs.setStringList(
        key, saved.map((entry) => entry.encoded).toList());
    if (mounted && key == _key) setState(() => _saved = saved);
  }

  @override
  Widget build(BuildContext context) {
    final items = _selected;
    final theme = Theme.of(context);
    return HomeStage(widget.largeOnly ? .33 : .25, height: 16,
        child: LayoutBuilder(builder: (context, outer) {
      final smallColumns = outer.maxWidth < 340 ? 3 : 4;
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(widget.largeOnly ? 'Büyük Kartlar' : 'Hızlı Erişim',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
            TextButton.icon(
              key: widget.editKey,
              onPressed: _loaded ? _edit : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Ekle / Düzenle'),
            ),
          ]),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _loaded ? _edit : null,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Kart Ekle'),
              ),
            )
          else
            LayoutBuilder(
              key: widget.gridKey,
              builder: (context, constraints) => widget.largeOnly
                  ? _pairPanels(context, items, constraints.maxWidth)
                  : _rows(items, _actions, constraints.maxWidth,
                      smallColumns: smallColumns),
            ),
        ],
      );
      return widget.largeOnly || widget.fieldLayout
          ? content
          : Container(
              key: const ValueKey('home-quick-frame'),
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
              decoration: _frame(theme),
              child: content,
            );
    }));
  }

  BoxDecoration _frame(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    return BoxDecoration(
      color: Color.alphaBlend(accent.withValues(alpha: dark ? .14 : .07),
          theme.scaffoldBackgroundColor),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: accent.withValues(alpha: dark ? .42 : .26)),
    );
  }

  Widget _pairPanels(
      BuildContext context, List<_Selection> items, double width) {
    final theme = Theme.of(context);
    final actions = _actions;
    final panels = <Widget>[];
    for (var start = 0; start < items.length; start += 2) {
      final pair = items.skip(start).take(2).toList();
      panels.add(Container(
        key: ValueKey('home-card-pair-${start ~/ 2}'),
        width: width,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: _frame(theme),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pair.length == 2)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                child: Text(
                  pair.map((entry) => actions[entry.id]!.label).join(' ve '),
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            LayoutBuilder(
                builder: (_, constraints) =>
                    _rows(pair, actions, constraints.maxWidth, offset: start)),
          ],
        ),
      ));
    }
    return Column(children: panels);
  }

  Widget _rows(List<_Selection> items, Map<String, HomeShortcut> actions,
      double availableWidth,
      {int smallColumns = 3, int offset = 0}) {
    final rows = <Widget>[];
    for (var start = 0; start < items.length;) {
      final large =
          widget.largeOnly || widget.fieldLayout || items[start].large;
      final columns = large ? 2 : smallColumns;
      var end = start + 1;
      while (end < items.length &&
          end - start < columns &&
          (widget.largeOnly || items[end].large == large)) {
        end++;
      }
      final row = items.sublist(start, end);
      final single = row.length == 1;
      final showSubtitle =
          row.any((entry) => actions[entry.id]!.subtitle.isNotEmpty);
      final width = single
          ? availableWidth
          : (availableWidth - (columns - 1) * 8) / columns;
      rows.add(Row(children: [
        for (final entry in row) ...[
          if (entry != row.first) const SizedBox(width: 8),
          SizedBox(
            width: width,
            child: HomeStage(
                (widget.largeOnly ? .40 : .30) +
                    .042 * min(5, offset + start + row.indexOf(entry)),
                height: 28,
                scale: .92,
                spring: true,
                child: ErpPress(
                    child: _ShortcutTile(
                  key: ValueKey(widget.largeOnly
                      ? 'home-large-card-${entry.id}'
                      : 'home-shortcut-${entry.id}'),
                  fieldLayout: widget.fieldLayout,
                  action: actions[entry.id]!,
                  large: large,
                  horizontal: single,
                  showSubtitle: showSubtitle,
                ))),
          ),
        ],
      ]));
      start = end;
    }
    return Column(children: [
      for (var index = 0; index < rows.length; index++) ...[
        if (index > 0) const SizedBox(height: 8),
        rows[index],
      ],
      if (!widget.largeOnly) const SizedBox(height: 8),
    ]);
  }
}

class _ShortcutTile extends StatelessWidget {
  final HomeShortcut action;
  final bool large;
  final bool horizontal;
  final bool showSubtitle;
  final bool fieldLayout;

  const _ShortcutTile({
    super.key,
    required this.action,
    required this.large,
    required this.horizontal,
    required this.showSubtitle,
    required this.fieldLayout,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final size = large ? 36.0 : 26.0;
    final fontSize = large ? 16.0 : 12.0;
    final scaled = MediaQuery.textScalerOf(context).scale(fontSize);
    final label = Text(
      horizontal ? action.label.replaceAll('\n', ' ') : action.label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: horizontal ? TextAlign.start : TextAlign.center,
      style: TextStyle(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
        fontSize: fontSize,
        height: 1.1,
      ),
    );
    final subtitleHeight = showSubtitle
        ? MediaQuery.textScalerOf(context).scale(11) * 1.2 + 4
        : 0.0;
    final description = action.subtitle;
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          horizontal ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        label,
        if (description.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
        ],
      ],
    );
    if (fieldLayout && !horizontal) {
      return Material(
          color: scheme.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.outlineVariant)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
              onTap: action.onTap,
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(action.icon, size: 34, color: scheme.primary),
                        const SizedBox(height: 10),
                        SizedBox(
                            height: scaled * 1.4,
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(action.label,
                                    style: TextStyle(
                                        fontSize: fontSize,
                                        fontWeight: FontWeight.w700)))),
                      ]))));
    }
    final icon =
        CorporateMenuIcon(action.id, size: size, fallback: action.icon);
    return Material(
      color: large || horizontal
          ? scheme.surface
          : scheme.primaryContainer.withValues(alpha: .5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: action.onTap,
        child: SizedBox(
          height: horizontal
              ? max(62.0, 2.3 * scaled + 12 + subtitleHeight)
              : size + 2.3 * scaled + subtitleHeight + (large ? 31 : 25),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontal ? 14 : 4),
            child: horizontal
                ? Row(children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(child: text),
                    Icon(Icons.arrow_forward_rounded,
                        size: 18, color: scheme.primary),
                  ])
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [icon, const SizedBox(height: 6), text],
                  ),
          ),
        ),
      ),
    );
  }
}

class _ShortcutEditor extends StatefulWidget {
  final Map<String, HomeShortcut> actions;
  final List<_Selection> selected;
  final bool largeOnly;

  const _ShortcutEditor({
    required this.actions,
    required this.selected,
    required this.largeOnly,
  });

  @override
  State<_ShortcutEditor> createState() => _ShortcutEditorState();
}

class _ShortcutEditorState extends State<_ShortcutEditor> {
  late final _selected = List<_Selection>.of(widget.selected);

  void _move(int index, int offset) {
    setState(() {
      final entry = _selected.removeAt(index);
      _selected.insert(index + offset, entry);
    });
  }

  List<Widget> _orderButtons(int index) => [
        IconButton(
          tooltip: '${_selected[index].id} yukarı taşı',
          icon: const Icon(Icons.keyboard_arrow_up),
          onPressed: index > 0 ? () => _move(index, -1) : null,
        ),
        IconButton(
          tooltip: '${_selected[index].id} aşağı taşı',
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed:
              index + 1 < _selected.length ? () => _move(index, 1) : null,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final selected = _selected.map((entry) => entry.id).toSet();
    return AlertDialog(
      title: Text(widget.largeOnly ? 'Büyük Kartları Düzenle' : 'Hızlı Erişim'),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < _selected.length; index++) ...[
              if (widget.largeOnly)
                Row(children: [
                  Expanded(child: _option(_selected[index].id, selected: true)),
                  ..._orderButtons(index),
                ])
              else ...[
                _option(_selected[index].id, selected: true),
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Row(children: [
                    Expanded(
                      child: DropdownButton<bool>(
                        key: ValueKey('shortcut-size-${_selected[index].id}'),
                        isExpanded: true,
                        value: _selected[index].large,
                        items: const [
                          DropdownMenuItem(
                              value: false, child: Text('Küçük kart')),
                          DropdownMenuItem(
                              value: true, child: Text('Büyük kart')),
                        ],
                        onChanged: (large) {
                          if (large == null) return;
                          setState(() => _selected[index] =
                              _Selection(_selected[index].id, large: large));
                        },
                      ),
                    ),
                    ..._orderButtons(index),
                  ]),
                ),
              ],
            ],
            if (_selected.isNotEmpty && selected.length < widget.actions.length)
              const Divider(),
            for (final id in widget.actions.keys)
              if (!selected.contains(id)) _option(id, selected: false),
          ],
        ),
      ),
      actions: [
        ErpDialogAction(
          secondary: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('Kaydet'),
        ),
      ],
    );
  }

  Widget _option(String id, {required bool selected}) {
    final action = widget.actions[id]!;
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(id),
      secondary: CorporateMenuIcon(id, size: 25, fallback: action.icon),
      value: selected,
      onChanged: (value) => setState(() {
        if (value == true) {
          _selected.add(_Selection(id, large: widget.largeOnly));
        } else {
          _selected.removeWhere((entry) => entry.id == id);
        }
      }),
    );
  }
}
