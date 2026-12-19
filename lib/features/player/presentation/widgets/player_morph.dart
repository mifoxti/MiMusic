import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// During the morph the cover and transport move independently of the rest
/// of the panel. At rest the same elements live in the scrollable column.
class PlayerMorph extends StatefulWidget {
  const PlayerMorph({
    super.key,
    required this.expansion,
    required this.cover,
    this.coverSize = 260,
    required this.play,
    required this.panel,
  });
  final Animation<double> expansion;
  final Widget cover;
  final double coverSize;
  final Widget play;
  final Widget Function(Widget coverSlot, Widget playSlot) panel;

  @override
  State<PlayerMorph> createState() => _PlayerMorphState();
}

class _PlayerMorphState extends State<PlayerMorph> {
  final _flow = GlobalKey();
  final _coverSlot = GlobalKey();
  final _playSlot = GlobalKey();
  final _cover = GlobalKey();
  final _play = GlobalKey();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.expansion,
    builder: (context, _) {
      final progress = Curves.easeInOutCubic.transform(widget.expansion.value);
      final moving = progress < 1;
      final cover = KeyedSubtree(key: _cover, child: widget.cover);
      final play = KeyedSubtree(key: _play, child: widget.play);
      return Flow(
        key: _flow,
        delegate: _PlayerFlow(progress, _flow, _coverSlot, _playSlot, widget.coverSize),
        children: [
          widget.panel(
            SizedBox.square(
              key: _coverSlot,
              dimension: widget.coverSize,
              child: moving ? null : cover,
            ),
            SizedBox.square(
              key: _playSlot,
              dimension: 76,
              child: moving ? null : play,
            ),
          ),
          if (moving) cover,
          if (moving) play,
        ],
      );
    },
  );
}

class _PlayerFlow extends FlowDelegate {
  _PlayerFlow(this.progress, this.flow, this.cover, this.play, this.coverSize);
  final double coverSize;
  final double progress;
  final GlobalKey flow, cover, play;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      i == 0
      ? constraints
      : BoxConstraints.tight(Size.square(i == 1 ? coverSize : 76));

  @override
  void paintChildren(FlowPaintingContext context) {
    if (context.childCount == 1) {
      context.paintChild(0);
      return;
    }
    // Scale the labels and adjacent controls around the mini row's centre.
    // They now follow the same vertical path as the two shared elements.
    final opacity = Curves.easeInOut.transform(
      ((progress - 0.48) / 0.47).clamp(0.0, 1.0),
    );
    if (opacity > 0) {
      context.paintChild(
        0,
        opacity: opacity,
        transform: Matrix4.identity()
          ..translateByDouble(
            context.size.width * 0.5 * (1 - progress),
            32 * (1 - progress),
            0,
            1,
          )
          ..scaleByDouble(progress, progress, 1, 1),
      );
    }
    // Measure within the unscaled panel. The flow already transformed its
    // first child for painting, so measuring up to the flow would scale twice.
    final root = flow.currentContext!.findRenderObject()! as RenderFlow;
    final panel = root.firstChild!;
    // Read the laid-out targets, including the scroll offset, title wrapping
    // and system padding. No post-frame state or guessed vertical offsets.
    void move(int i, GlobalKey slot, Offset start, double diameter) {
      final target = slot.currentContext!.findRenderObject()! as RenderBox;
      final end = target.localToGlobal(
        target.size.center(Offset.zero),
        ancestor: panel,
      );
      // Settle horizontally before the neighbouring controls become visible.
      final xProgress = 1 - (1 - progress) * (1 - progress) * (1 - progress);
      final center = Offset(
        start.dx + (end.dx - start.dx) * xProgress,
        start.dy + (end.dy - start.dy) * progress,
      );
      final side = context.getChildSize(i)!.width;
      final scale = diameter / side * (1 - progress) + progress;
      final offset = center - Offset(side, side) * (scale / 2);
      context.paintChild(
        i,
        transform: Matrix4.identity()
          ..translateByDouble(offset.dx, offset.dy, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }

    // Mini layout: horizontal gutter 12, row padding 8 / 16 and height 64.
    move(1, cover, Offset(context.size.width - 12 - 16 - 24, 32), 48);
    move(2, play, const Offset(12 + 8 + 22, 32), 76 * 28 / 38);
  }

  @override
  bool shouldRelayout(_PlayerFlow oldDelegate) =>
      coverSize != oldDelegate.coverSize;

  @override
  bool shouldRepaint(_PlayerFlow oldDelegate) =>
      progress != oldDelegate.progress || coverSize != oldDelegate.coverSize;
}
