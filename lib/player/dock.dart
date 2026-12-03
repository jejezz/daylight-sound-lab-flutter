import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// 창 옆에 붙는 접을 수 있는 독. 펼치면 [width]만큼, 접으면 세로 띠([railWidth])만 남는다.
/// 띠에는 접기/펼치기 단추와 (있으면) [rail]의 단추들이 선다.
class CollapsibleDock extends StatelessWidget {
  const CollapsibleDock({
    super.key,
    required this.left,
    required this.expanded,
    required this.onToggle,
    required this.width,
    required this.title,
    required this.child,
    this.rail = const [],
    this.toggleTooltip,
  });

  static const railWidth = 44.0;

  /// 왼쪽에 붙는가 (아니면 오른쪽).
  final bool left;
  final bool expanded;
  final VoidCallback onToggle;
  final double width;
  final String title;
  final Widget child;

  /// 접혔을 때 띠에 세울 단추들 (섹션 아이콘 등).
  final List<Widget> rail;
  final String? toggleTooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final toggle = IconButton(
      key: ValueKey(left ? 'dockToggleLeft' : 'dockToggleRight'),
      tooltip: toggleTooltip,
      // 펼쳤을 때는 가장자리 쪽으로, 접었을 때는 안쪽으로 향한다.
      icon: AppIcon(expanded == left ? AppIcons.chevronLeft : AppIcons.chevronRight),
      onPressed: onToggle,
    );
    final border = BorderSide(color: scheme.outlineVariant);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: expanded ? width : railWidth,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(left: left ? BorderSide.none : border, right: left ? border : BorderSide.none),
      ),
      // 목록 칸(ListTile)의 선택 색·물결이 독 배경 위에 그려지도록 투명한 Material을 둔다.
      child: Material(
        type: MaterialType.transparency,
        child: ClipRect(
          child: expanded
              ? OverflowBox(
                  alignment: left ? Alignment.centerLeft : Alignment.centerRight,
                  minWidth: width,
                  maxWidth: width,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            if (!left) toggle,
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                                child: Text(title, style: Theme.of(context).textTheme.titleSmall, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                            if (left) toggle,
                          ],
                        ),
                      ),
                      Divider(height: 1, color: scheme.outlineVariant),
                      Expanded(child: child),
                    ],
                  ),
                )
              : Column(
                  children: [
                    SizedBox(height: 48, child: Center(child: toggle)),
                    Divider(height: 1, color: scheme.outlineVariant),
                    ...rail,
                  ],
                ),
        ),
      ),
    );
  }
}

/// 아코디언의 한 칸. 나중에 기능이 늘면 칸만 더하면 된다.
class AccordionItem {
  const AccordionItem({required this.id, required this.title, required this.icon, required this.builder, this.initiallyOpen = false});

  final String id;
  final String title;
  final AppIconData icon;
  final WidgetBuilder builder;
  final bool initiallyOpen;
}

/// 칸 여러 개를 세로로 쌓고, 칸마다 머리줄을 눌러 열고 닫는다 (여러 칸을 동시에 열 수 있다).
/// 열린 칸의 본문은 이 위젯 전체가 하나의 스크롤로 다룬다.
class Accordion extends StatefulWidget {
  const Accordion({super.key, required this.items, this.controller});

  final List<AccordionItem> items;

  /// 바깥에서 칸을 열고 싶을 때 (접힌 독의 띠 단추).
  final AccordionController? controller;

  @override
  State<Accordion> createState() => _AccordionState();
}

/// [Accordion]의 열린 칸을 바깥에서 다루는 손잡이.
class AccordionController extends ChangeNotifier {
  final Set<String> _open = {};

  bool isOpen(String id) => _open.contains(id);

  void open(String id) {
    if (_open.add(id)) notifyListeners();
  }

  void toggle(String id) {
    if (!_open.remove(id)) _open.add(id);
    notifyListeners();
  }
}

class _AccordionState extends State<Accordion> {
  late final AccordionController _own = AccordionController();
  AccordionController get _c => widget.controller ?? _own;

  @override
  void initState() {
    super.initState();
    for (final i in widget.items) {
      if (i.initiallyOpen) _c.open(i.id);
    }
    _c.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _c.removeListener(_changed);
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        for (final item in widget.items) ...[
          InkWell(
            key: ValueKey('accordion_${item.id}'),
            onTap: () => _c.toggle(item.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
              child: Row(
                children: [
                  AppIcon(item.icon, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(item.title, style: Theme.of(context).textTheme.titleSmall)),
                  AppIcon(_c.isOpen(item.id) ? AppIcons.chevronDown : AppIcons.chevronRight, size: 16, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.topCenter,
            child: _c.isOpen(item.id)
                ? Padding(
                    key: ValueKey('accordionBody_${item.id}'),
                    padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                    child: item.builder(context),
                  )
                : const SizedBox(width: double.infinity),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
        ],
      ],
    );
  }
}
