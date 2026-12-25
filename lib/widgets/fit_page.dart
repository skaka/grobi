import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// صفحة تملأ المساحة المتاحة **بلا تمرير** على أي مقاس شاشة.
///
/// يُختار أكبر مقياس يتّسع عنده المحتوى، ثم يُرصّ المحتوى على لوحة افتراضية بحجم
/// (المساحة ÷ المقياس) ويُرسم مكبَّراً/مصغَّراً ليملأها: فالجوال العريض يكبر فيه النص
/// والبطاقات، والقصير (أو خط النظام المكبَّر، أو ظهور شريط إضافي) تصغر فيه.
///
/// المحتوى يُقاس بارتفاعه الجوهري الأدنى (min intrinsic)، فلا يصلح داخله
/// `LayoutBuilder` ولا القوائم القابلة للتمرير. وما يتمدّد فيه يكون `Expanded` أو
/// [FlexibleSquare].
class FitPage extends SingleChildRenderObjectWidget {
  /// أقل عرض للوحة الافتراضية — يحدّ التكبير كي لا تضيق الصفوف عن نصوصها.
  final double minWidth;

  /// سقف التكبير (للأجهزة اللوحية).
  final double maxScale;

  const FitPage({
    super.key,
    this.minWidth = 340,
    this.maxScale = 1.6,
    required Widget super.child,
  });

  @override
  RenderFitPage createRenderObject(BuildContext context) =>
      RenderFitPage(minWidth: minWidth, maxScale: maxScale);

  @override
  void updateRenderObject(BuildContext context, RenderFitPage renderObject) {
    renderObject
      ..minWidth = minWidth
      ..maxScale = maxScale;
  }
}

class RenderFitPage extends RenderBox with RenderObjectWithChildMixin<RenderBox> {
  RenderFitPage({required this._minWidth, required this._maxScale});

  double _minWidth;
  set minWidth(double value) {
    if (value == _minWidth) return;
    _minWidth = value;
    markNeedsLayout();
  }

  double _maxScale;
  set maxScale(double value) {
    if (value == _maxScale) return;
    _maxScale = value;
    markNeedsLayout();
  }

  /// المقياس المختار في آخر رصّ.
  double get scale => _scale;
  double _scale = 1;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth && constraints.hasBoundedHeight,
        'FitPage يحتاج مساحة محدودة');
    size = constraints.biggest;
    final child = this.child;
    if (child == null) return;
    _scale = size.isEmpty ? 1 : _largestFittingScale(child);
    child.layout(BoxConstraints.tight(size / _scale));
  }

  double _largestFittingScale(RenderBox child) {
    bool fits(double s) =>
        child.getMinIntrinsicHeight(size.width / s) * s <= size.height;

    final upper = math.min(_maxScale, size.width / _minWidth);
    if (fits(upper)) return upper;
    var low = upper / 16;
    var high = upper;
    // كل خطوة تنصّف المجال: 12 خطوة ⇒ دقة أفضل من جزء من ألف.
    for (var i = 0; i < 12; i++) {
      final mid = (low + high) / 2;
      if (fits(mid)) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return low;
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_transform);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null || size.isEmpty) return false;
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || size.isEmpty) return;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as TransformLayer?,
    );
  }
}

/// مربّع مرن داخل `Column`: يأخذ المساحة الباقية بين [min] و[max] ويُحجّم [child]
/// ليملأها. ضعه داخل `Flexible` كي يُوزَّع ما يزيد عن [max] على الفراغات.
class FlexibleSquare extends StatelessWidget {
  final double min;
  final double max;
  final Widget child;

  const FlexibleSquare(
      {super.key, required this.min, required this.max, required this.child});

  @override
  Widget build(BuildContext context) {
    return CustomSingleChildLayout(
      delegate: _SquareDelegate(min, max),
      child: FittedBox(child: child),
    );
  }
}

class _SquareDelegate extends SingleChildLayoutDelegate {
  final double min;
  final double max;
  const _SquareDelegate(this.min, this.max);

  // ارتفاع غير محدود = قياس جوهري من [FitPage]: نُعلن الحدّ الأدنى.
  double _side(BoxConstraints c) => c.hasBoundedHeight
      ? math.min(max, math.min(c.maxWidth, c.maxHeight))
      : math.min(min, c.maxWidth);

  @override
  Size getSize(BoxConstraints constraints) => Size.square(_side(constraints));

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(_side(constraints)));

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset((size.width - childSize.width) / 2, 0);

  @override
  bool shouldRelayout(_SquareDelegate old) => old.min != min || old.max != max;
}
